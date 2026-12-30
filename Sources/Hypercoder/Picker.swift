import SwiftUI
import AppKit
import SQLite3

/// Cursor's recent projects (the same list as its "Open Recent"), newest first.
enum CursorRecents {
    static func load() -> [String] {
        let fresh = readFromCursor()
        if !fresh.isEmpty {
            UserDefaults.standard.set(fresh, forKey: "cursorRecentsCache")
            return fresh
        }
        // If Cursor has the database busy, the last good list is used.
        return (UserDefaults.standard.array(forKey: "cursorRecentsCache") as? [String] ?? [])
            .filter { FileManager.default.fileExists(atPath: $0) }
    }

    private static func readFromCursor() -> [String] {
        guard let json = CursorDB.value(forKey: "history.recentlyOpenedPathsList"),
              let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let entries = obj["entries"] as? [[String: Any]] else { return [] }
        var out: [String] = []
        var seen = Set<String>()
        for e in entries {
            guard let uri = e["folderUri"] as? String, let url = URL(string: uri), url.isFileURL else { continue }
            let path = normPath(url.path)
            guard !seen.contains(path), FileManager.default.fileExists(atPath: path) else { continue }
            seen.insert(path)
            out.append(path)
        }
        return out
    }
}

/// Reads Cursor's settings database (read-only, tolerating Cursor using it).
enum CursorDB {
    static let path = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb").path

    static func value(forKey key: String) -> String? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        // Normal first (sees the latest changes); if locked, "immutable" mode.
        for uri in ["file:\(encoded)?mode=ro", "file:\(encoded)?mode=ro&immutable=1"] {
            var handle: OpaquePointer?
            guard sqlite3_open_v2(uri, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
                sqlite3_close(handle); continue
            }
            sqlite3_busy_timeout(handle, 800)
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt); sqlite3_close(handle) }
            guard sqlite3_prepare_v2(handle, "SELECT value FROM ItemTable WHERE key = ?", -1, &stmt, nil) == SQLITE_OK else { continue }
            sqlite3_bind_text(stmt, 1, key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if sqlite3_step(stmt) == SQLITE_ROW, let raw = sqlite3_column_text(stmt, 0) {
                return String(cString: raw)
            }
        }
        return nil
    }
}

/// Sessions you archived in Cursor's Claude Code panel.
enum CursorArchive {
    static func load() -> Set<String> {
        guard let json = CursorDB.value(forKey: "Anthropic.claude-code"),
              let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let ids = obj["hiddenSessionIds"] as? [String] else { return [] }
        return Set(ids)
    }
}

/// Puts the cursor in the text box of a panel that opens over the session, and gives it back to the session on closing.
/// `FocusState` alone isn't enough: asked for while the panel appears, it is ignored and the terminal keeps the keyboard.
private struct TakesKeyboard: ViewModifier {
    var focused: FocusState<Bool>.Binding
    func body(content: Content) -> some View {
        content
            .task {
                // The state can say it is focused while the terminal still has the keyboard, so the window is asked.
                for wait in [0, 50, 150, 300, 600] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    if Task.isCancelled { return }
                    let w = AppStore.shared.sessionWindow, terminal = w?.firstResponder is HCTerminalView
                    if focused.wrappedValue, !terminal { return }
                    if terminal { w?.makeFirstResponder(nil) }
                    if focused.wrappedValue { focused.wrappedValue = false; await Task.yield() }
                    focused.wrappedValue = true
                }
            }
            .onDisappear { AppStore.shared.keyboardToSession() }
    }
}

extension View {
    func takesKeyboard(_ focused: FocusState<Bool>.Binding) -> some View { modifier(TakesKeyboard(focused: focused)) }
}

extension AppStore {
    fileprivate var sessionWindow: NSWindow? { visibleSession.flatMap { terminals[$0]?.view.window } }

    /// Unless something else has taken it meanwhile (another panel, the chat's box).
    func keyboardToSession() {
        Task {
            // The closed panel's text box may keep the keyboard for a moment.
            for wait in [0, 100, 300] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !showPicker, !showTasks, snoozeTarget == nil, let id = visibleSession, let v = terminals[id]?.view, let w = v.window else { return }
                if !(w.firstResponder is NSText) { w.makeFirstResponder(v); return }
            }
        }
    }
}

/// Cursor-style project picker: type to filter, ↑↓ to move, Return to open. On its left, the projects
/// opened most times; on its right, the ones opened lately and the ones nobody opens any more.
struct ProjectPicker: View {
    /// Size of the window it opens in.
    let space: CGSize
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var recents: [String] = []
    @State private var index = 0
    @State private var history: ProjectHistory?
    @State private var tasks: [String: Int]?
    /// What the code typed stands for; nil: looking.
    @State private var coded: [SessionFinder.Found]?
    @FocusState private var focused: Bool

    private var filtered: [String] { recents.filter { !store.isHidden($0) && matches($0) } }

    private func matches(_ p: String) -> Bool {
        func plain(_ s: String) -> String { s.lowercased().folding(options: .diacriticInsensitive, locale: nil) }
        let words = plain(query).split(separator: " ")
        guard !words.isEmpty else { return true }
        let hay = plain(p + " " + ProjectNames.shown(p))
        return words.allSatisfy { hay.contains($0) }
    }

    var body: some View {
        let gap = sp(10), all = min(space.width - 40, 1560)
        // In a small window there is no room for three columns: the usual two.
        let left: CGFloat = all < 940 ? 0 : min(max(all * 0.23, 230), 340) + gap
        let width = min(all - left, 1200), side = min(max(width * 0.44, 300), 520)
        let height = min(space.height - 44 - 24, 680)
        HStack(alignment: .top, spacing: gap) {
            if left > 0 {
                MostOpened(opens: store.opens, tasks: tasks, height: height, matches: matches, choose: open)
                    .frame(width: left - gap)
            }
            search.frame(width: min(width - side - gap, 720), height: height).pickerCard()
            ProjectHistoryPanels(history: history, tasks: tasks, height: height, matches: matches, choose: open)
                .frame(width: side)
        }
        .task {
            let open = store.projects.map(\.path), use = store.lastUse, cursor = store.useCursorRecents
            history = await Task.detached(priority: .userInitiated) { ProjectHistory.load(open: open, lastUse: use, cursorRecents: cursor) }.value
            FaenaStore.shared.refresh()
            await countTasks()
        }
        .onChange(of: FaenaStore.shared.tasks) { Task { await countTasks() } }
    }

    private var codedTask: FaenaTask? {
        ShortCode.parse(query).flatMap { FaenaRules.coded($0.kind, $0.code, in: FaenaStore.shared.tasks).first }
    }
    private func lookForCode() async {
        guard let c = ShortCode.parse(query) else { coded = nil; return }
        coded = nil
        try? await Task.sleep(for: .milliseconds(150))
        if Task.isCancelled { return }
        let faena = FaenaStore.shared
        let ids = c.kind == .session ? nil : faena.codes.filter { $0.value.lowercased() == c.code }.map(\.key) + (codedTask?.sessions ?? [])
        let l = await store.find(code: c.code, ids: ids)
        if !Task.isCancelled { coded = l }
    }

    private func countTasks() async {
        guard let history else { return }
        let all = Set((history.recent + history.unused).map(\.path) + store.opens.times.keys)
        if let t = await ProjectTasks.load(all.sorted()) { tasks = t }
    }

    private func open(_ path: String) {
        store.showPicker = false
        store.addProject(path, via: "picker-history")
    }

    private var search: some View {
        let items = filtered
        return VStack(spacing: sp(0)) {
            TextField("Open project: type to search Cursor's recent projects", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: fs(14)))
                .padding(.horizontal, sp(14)).padding(.vertical, sp(11))
                .focused($focused)
                .onChange(of: query) { _, _ in index = 0 }
                .onKeyPress(.downArrow) { index = min(index + 1, min(items.count, 300)); return .handled }
                .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                .onKeyPress(.escape) { store.showPicker = false; return .handled }
                .onKeyPress(.return) { choose(items); return .handled }
            Divider()
            if ShortCode.parse(query) != nil {
                ScrollView { CodeResults(typed: query, found: coded, task: codedTask).padding(sp(6)) }
            } else { ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: sp(1)) {
                        let entries = Array(items.prefix(300)) + [""]
                        ForEach(0..<entries.count, id: \.self) { i in
                            Group {
                                if entries[i].isEmpty { chooseFolderRow(selected: i == index) }
                                else { row(entries[i], selected: i == index) }
                            }
                            .id(i)
                            .onTapGesture { index = i; choose(items) }
                        }
                    }
                    .padding(sp(6))
                }
                .onChange(of: index) { _, i in proxy.scrollTo(i) }
            } }
            Divider()
            Button { ProjectCreator.shared.open(name: query.trimmingCharacters(in: .whitespaces)) } label: {
                HStack(spacing: sp(8)) {
                    Image(systemName: "plus.square.on.square")
                    Text(query.isEmpty ? tr("New project from nothing…") : tr("New project “\(query)”…"))
                    Spacer()
                    Hint("⌥⌘N")
                }
                .font(.system(size: fs(13.5))).padding(.horizontal, sp(16)).padding(.vertical, sp(9)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).explains("new-project")
        }
        .onAppear {
            if store.useCursorRecents {
                recents = (UserDefaults.standard.array(forKey: "cursorRecentsCache") as? [String]) ?? []
                DispatchQueue.global(qos: .userInitiated).async {
                    let list = CursorRecents.load()
                    DispatchQueue.main.async { if !list.isEmpty { recents = list } }
                }
            }
        }
        .takesKeyboard($focused)
        .task(id: query) { await lookForCode() }
    }

    private func row(_ path: String, selected: Bool) -> some View {
        let name = ProjectNames.shown(path)
        let parent = ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        let open = store.projects.contains { normPath($0.path) == path }
        return HStack(spacing: sp(8)) {
            Text(name).font(.system(size: fs(13.5)))
            Text(parent).font(.system(size: fs(12))).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer()
            if open { Text("open").font(.system(size: fs(11))).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, sp(10)).padding(.vertical, sp(6))
        .background(RoundedRectangle(cornerRadius: rad(6)).fill(selected ? Color.accentColor.opacity(0.35) : .clear))
        .contentShape(Rectangle())
    }

    private func chooseFolderRow(selected: Bool) -> some View {
        HStack(spacing: sp(8)) {
            Image(systemName: "folder")
            Text("Choose another folder…").font(.system(size: fs(13.5)))
            Spacer()
        }
        .padding(.horizontal, sp(10)).padding(.vertical, sp(6))
        .background(RoundedRectangle(cornerRadius: rad(6)).fill(selected ? Color.accentColor.opacity(0.35) : .clear))
        .contentShape(Rectangle())
    }

    private func choose(_ items: [String]) {
        if ShortCode.parse(query) != nil {
            if let s = coded?.first { store.showPicker = false; store.jump(to: s.id, cwd: s.cwd) } else if coded != nil, let c = codedTask?.code { store.showPicker = false; FaenaTask.show(c) }
            return
        }
        store.showPicker = false
        if index < min(items.count, 300) { store.addProject(items[index], via: "picker") } else { store.chooseFolder() }
    }
}
