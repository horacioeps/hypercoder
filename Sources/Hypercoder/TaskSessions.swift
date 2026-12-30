import SwiftUI

// From a task (or a whole note) of Faena to a new Claude session in its project, with the text already written.

/// What a new session can start from.
enum TaskSource: Equatable, Identifiable {
    case task(FaenaTask)
    /// A note, with the tasks still open in it.
    case note(path: String, tasks: [FaenaTask])

    var id: String {
        switch self {
        case .task(let t): return t.id
        case .note(let path, _): return "note:" + path
        }
    }
    /// What gets written in the session. It never starts with a character that Claude's box takes as a command.
    var prompt: String {
        switch self {
        case .task(let t):
            return ([t.code.map { tr("Task \($0): \(t.title)") } ?? tr("Task: \(t.title)")] + TaskMatch.lines(t.notes) + [tr("Obsidian note: \(t.path)")]).joined(separator: "\n")
        case .note(let path, let tasks):
            return ([tr("Open tasks in the Obsidian note \(path):")] + tasks.map { "- " + $0.title }).joined(separator: "\n")
        }
    }
}

/// Rules, kept apart from the view so they can be tested.
enum TaskMatch {
    /// A project and its names, already in words: there are thousands of tasks to compare.
    struct Candidate {
        let path: String
        let names: [(words: [String], length: Int)]
        init(path: String, names: [String]) {
            self.path = path
            self.names = Set(names).map(TaskMatch.words).filter { !$0.isEmpty }.map { ($0, $0.joined().count) }
        }
    }

    /// What is worked out once per list of tasks: each one's project and the text to search in.
    struct Known: Sendable {
        var project: [String: String] = [:]
        var text: [String: String] = [:]
    }
    static func know(_ tasks: [FaenaTask], among projects: [Candidate]) -> Known {
        var k = Known(), notes: [String: [String]] = [:]
        for t in tasks {
            let title = plain(t.title), note = notes[t.path] ?? words(noteName(t.path))
            notes[t.path] = note
            k.text[t.id] = title + " " + plain(noteName(t.path))
            // Names are compared with the start of the text only.
            k.project[t.id] = project(note: note, title: words(String(title.prefix(120))), among: projects)
        }
        return k
    }

    static func plain(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
    static func words(_ s: String) -> [String] { plain(s).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    static func noteName(_ path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
    static func lines(_ notes: String?) -> [String] {
        (notes ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Typed in small pieces, with ⌥Return between lines: pasted, Claude folds it into «[Pasted text]», which can't be read or edited.
    static func keystrokes(_ text: String, piece: Int = 100) -> [String] {
        var out: [String] = []
        for (i, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if i > 0 { out.append("\u{1b}\r") }
            var rest = Substring(String(line.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 }.map(Character.init)))
            // A name with @ at the end would leave the list of files open.
            if rest.split(separator: " ").last?.hasPrefix("@") == true { rest += " " }
            while !rest.isEmpty { out.append(String(rest.prefix(piece))); rest = rest.dropFirst(piece) }
        }
        return out
    }

    /// The project a task belongs to: the one its note or the start of its text is named after, or named inside the note's name.
    /// nil: it can't be told.
    static func project(of t: FaenaTask, among projects: [Candidate]) -> String? {
        project(note: words(noteName(t.path)), title: words(t.title), among: projects)
    }
    private static func project(note: [String], title: [String], among projects: [Candidate]) -> String? {
        var best: (score: Int, length: Int, path: String)?
        for p in projects {
            for (w, length) in p.names {
                let score = note == w ? 3 : length >= 4 && title.starts(with: w) ? 2 : length >= 5 && contains(note, w) ? 1 : 0
                if score > 0, best == nil || (score, length) > (best!.score, best!.length) { best = (score, length, p.path) }
            }
        }
        return best?.path
    }

    private static func contains(_ list: [String], _ part: [String]) -> Bool {
        guard part.count <= list.count else { return false }
        return (0...(list.count - part.count)).contains { Array(list[$0..<($0 + part.count)]) == part }
    }

    /// Without a search, what belongs to the current project; with one, everything that matches, the current project's first.
    static func list(_ query: String, tasks: [FaenaTask], known: Known, current: String?, limit: Int = 60) -> [TaskSource] {
        if let c = ShortCode.parse(query) { return FaenaRules.coded(c.kind, c.code, in: tasks).prefix(limit).map(TaskSource.task) }
        let q = words(query)
        func mine(_ t: FaenaTask) -> Bool { current != nil && known.project[t.id] == current }
        func matches(_ p: String) -> Bool { q.allSatisfy { p.contains($0) } }
        var byNote: [String: [FaenaTask]] = [:], order: [String] = []
        for t in tasks { if byNote[t.path] == nil { order.append(t.path) }; byNote[t.path, default: []].append(t) }
        let notes = order.filter { path in
            let list = byNote[path]!
            return list.count > 1 && (q.isEmpty ? list.contains(where: mine) : matches(plain(noteName(path))))
        }.prefix(3).map { TaskSource.note(path: $0, tasks: byNote[$0]!) }
        let found = tasks.filter { q.isEmpty ? mine($0) : matches(known.text[$0.id] ?? "") }
        return Array(notes) + (found.filter(mine) + found.filter { !mine($0) }).prefix(limit).map(TaskSource.task)
    }
}

/// Text waiting for a new session to be ready, and the task to link once you send it.
struct TaskDraft {
    let text: String
    let task: FaenaTask?
    var written = false
}

extension AppStore {
    /// Opens a new Claude session on this Mac, in that project, with the text written but not sent.
    func start(from source: TaskSource, in path: String) {
        var task: FaenaTask?
        if case .task(let t) = source { task = t }
        start(text: source.prompt, task: task, in: path)
    }
    func start(text: String, task: FaenaTask?, in path: String) {
        showTasks = false
        addProject(path, via: "task")
        let project = normPath(path)
        guard currentPath.map(normPath) == project, let project = currentPath else { return }
        FlowStore.shared.panel = nil
        setChatMode(false) // the chat has its own text box and wouldn't show it
        let id = UUID().uuidString.lowercased()
        taskDrafts[id] = TaskDraft(text: text, task: task)
        launch(id: id, project: project, cwd: project, resume: false)
    }

    /// Writes each text when its session is ready (after any opening question), and links the task when you send it:
    /// a session closed without messages leaves the task as it was.
    func deliverTaskDrafts() {
        for (id, d) in taskDrafts {
            guard let t = terminals[id], t.running else { taskDrafts[id] = nil; continue }
            guard let l = live.first(where: { $0.pid == t.pid }) else { continue }
            if !d.written {
                guard l.status == "idle", t.view.getTerminal().bracketedPasteMode else { continue }
                taskDrafts[id]?.written = true
                Task {
                    for k in TaskMatch.keystrokes(d.text) where t.running {
                        t.view.send(txt: k)
                        try? await Task.sleep(for: .milliseconds(30))
                    }
                }
            } else if l.promptedAt > 0 {
                taskDrafts[id] = nil
                if let task = d.task { FaenaStore.shared.link(l.sessionId, to: task, project: ProjectNames.shown(t.project)) }
            }
        }
    }
}

/// Like the project picker: type to filter, ↑↓ to move, Return to start the session.
struct TaskPicker: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var index = 0
    @State private var chosen: String?
    @State private var known: TaskMatch.Known?
    @FocusState private var focused: Bool

    /// Open projects first, then Cursor's recent ones.
    private var projects: [String] {
        let open = store.projects.map(\.path)
        let recent = store.useCursorRecents ? UserDefaults.standard.stringArray(forKey: "cursorRecentsCache") ?? [] : []
        var seen = Set<String>()
        return (open + recent).filter { !store.isHidden($0) && seen.insert(normPath($0)).inserted }
    }

    private func guess() {
        // Hidden projects count too, so that their tasks can be left out.
        let all = Set(store.projects.map(\.path) + (UserDefaults.standard.stringArray(forKey: "cursorRecentsCache") ?? [])).sorted()
        nonisolated(unsafe) let c = all.map { TaskMatch.Candidate(path: $0, names: [ProjectNames.shown($0), ($0 as NSString).lastPathComponent]) }
        let tasks = FaenaStore.shared.tasks
        guard FaenaStore.shared.loaded else { return }
        Task {
            known = await Task.detached { TaskMatch.know(tasks, among: c) }.value
        }
    }

    /// With the personal projects hidden, only tasks known to be of one in sight.
    private var tasks: [FaenaTask] {
        let all = FaenaStore.shared.tasks
        return store.hidingPersonal ? all.filter { t in known?.project[t.id].map { !store.isHidden($0) } ?? false } : all
    }

    private func destination(_ s: TaskSource) -> String? {
        if let chosen { return chosen }
        switch s {
        case .task(let t): return known?.project[t.id] ?? store.currentPath
        case .note(_, let tasks): return tasks.lazy.compactMap { known?.project[$0.id] }.first ?? store.currentPath
        }
    }

    var body: some View {
        let faena = FaenaStore.shared
        let items = TaskMatch.list(query, tasks: tasks, known: known ?? .init(), current: store.currentPath)
        VStack(spacing: 0) {
            HStack(spacing: sp(10)) {
                TextField("New session from a task: type to find it", text: $query)
                    .textFieldStyle(.plain).font(.system(size: fs(14))).focused($focused)
                    .onChange(of: query) { _, _ in index = 0 }
                    .onKeyPress(.downArrow) { index = min(index + 1, max(items.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                    .onKeyPress(.escape) { store.showTasks = false; return .handled }
                    .onKeyPress(.return) { if items.indices.contains(index) { choose(items[index]) }; return .handled }
                Menu {
                    Button("Each task's own") { chosen = nil }
                    Divider()
                    ForEach(projects.prefix(60), id: \.self) { p in Button { chosen = p } label: { Text(verbatim: ProjectNames.shown(p)) } }
                } label: { Text(verbatim: chosen.map(ProjectNames.shown) ?? tr("Each task's own")) }
                    .fixedSize().help("Project the session opens in")
            }
            .padding(.horizontal, sp(14)).padding(.vertical, sp(11))
            Divider()
            if let p = faena.problem { message(p).foregroundStyle(.orange) }
            if faena.problem == nil, !faena.loaded || known == nil {
                ProgressView().controlSize(.small).padding(sp(20))
            } else if items.isEmpty {
                message(query.isEmpty ? tr("No tasks found for this project. Type to search them all.") : tr("No task matches."))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: sp(1)) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { i, s in
                                row(s, selected: i == index).id(i).onTapGesture { choose(s) }
                            }
                        }
                        .padding(sp(6))
                    }
                    .frame(maxHeight: 420)
                    .onChange(of: index) { _, i in proxy.scrollTo(i) }
                }
            }
            Divider()
            Text("Opens in Claude, on this Mac, with the text written but not sent. The task is linked when you send it; a whole note isn't linked.")
                .font(.system(size: fs(11))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, sp(14)).padding(.vertical, sp(8))
        }
        .frame(width: 720)
        .background(RoundedRectangle(cornerRadius: rad(12)).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: rad(12)).stroke(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        .takesKeyboard($focused)
        .onAppear { FaenaStore.shared.refresh(); guess() }
        .onChange(of: faena.tasks) { guess() }
        .onChange(of: faena.loaded) { guess() }
    }

    private func message(_ t: String) -> some View {
        Text(verbatim: t).font(.system(size: fs(12.5))).frame(maxWidth: .infinity, alignment: .leading).padding(sp(14))
    }

    private func choose(_ s: TaskSource) {
        guard let p = destination(s) else { return }
        store.start(from: s, in: p)
    }

    private func row(_ s: TaskSource, selected: Bool) -> some View {
        let (icon, title, detail): (String, String, String) = switch s {
        case .task(let t): ("circle", t.title, (t.code.map { $0 + " · " } ?? "") + TaskMatch.noteName(t.path) + (t.sessions.isEmpty ? "" : " · " + tr("already has a session")))
        case .note(let path, let tasks): ("doc.text", TaskMatch.noteName(path), tr("Whole note · \(tasks.count) tasks"))
        }
        return HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
            Image(systemName: icon).font(.system(size: fs(11))).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: sp(1)) {
                Text(verbatim: title).font(.system(size: fs(13))).lineLimit(2)
                Text(verbatim: detail).font(.system(size: fs(11))).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: sp(8))
            if let p = destination(s) {
                Text(verbatim: "→ " + ProjectNames.shown(p)).font(.system(size: fs(11.5))).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 200, alignment: .trailing)
            }
        }
        .padding(.horizontal, sp(10)).padding(.vertical, sp(6))
        .background(RoundedRectangle(cornerRadius: rad(6)).fill(selected ? Color.accentColor.opacity(0.35) : .clear))
        .contentShape(Rectangle())
    }
}
