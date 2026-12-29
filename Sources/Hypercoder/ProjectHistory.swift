import SwiftUI
import AppKit

/// A folder you have worked in, with what is known about when.
struct KnownProject: Identifiable, Equatable {
    let path: String
    /// Last time it was open, itself (not a project inside it). Nil: no record of it.
    var opened: Date?
    var created: Date?
    /// Last time something changed directly in the folder.
    var changed: Date?
    /// Other projects of the list that live inside it.
    var inside = 0
    /// The project in use that this one is part of.
    var partOf: String?
    var id: String { path }
}

/// The projects opened lately and the ones left alone, for the ⌘O window.
struct ProjectHistory: Equatable {
    static let quietDays = 30

    var recent: [KnownProject] = []
    /// Not opened in 30 days, nor any project inside them; oldest folder first.
    var unused: [KnownProject] = []

    /// `candidates` in Cursor's order (it breaks ties); `uses`: folders that were in use and when, subfolders included.
    static func build(candidates: [String], uses: [(folder: String, at: Date)], open: [String], now: Date = Date(),
                      dates: (String) -> (created: Date?, changed: Date?)) -> ProjectHistory {
        var paths: [String] = [], seen = Set<String>()
        for c in candidates.map(normPath) where seen.insert(c).inserted { paths.append(c) }
        var opened: [String: Date] = [:]   // by the innermost project
        var used: [String: Date] = [:]     // by every project that contains the folder
        for (folder, at) in uses {
            let around = paths.filter { isInside(folder, $0) }
            for p in around { used[p] = max(used[p] ?? .distantPast, at) }
            if let p = around.max(by: { $0.count < $1.count }) { opened[p] = max(opened[p] ?? .distantPast, at) }
        }
        let limit = now.addingTimeInterval(-Double(quietDays) * 86_400)
        func known(_ p: String) -> KnownProject {
            let d = dates(p)
            return KnownProject(path: p, opened: opened[p], created: d.created, changed: d.changed)
        }
        // Cursor closes all its windows at once, so those share the minute: its own order decides.
        func minute(_ p: String) -> Int { Int((opened[p] ?? .distantPast).timeIntervalSince1970 / 60) }
        let recent = paths.enumerated().filter { (opened[$0.element] ?? .distantPast) >= limit }
            .sorted { (minute($0.element), $1.offset) > (minute($1.element), $0.offset) }.map { known($0.element) }
        let quiet = paths.filter { p in (used[p] ?? .distantPast) < limit && !open.contains { isInside($0, p) } }
        var unused: [KnownProject] = quiet.map(known)
        for i in unused.indices {
            let p = unused[i].path
            unused[i].inside = quiet.filter { $0 != p && isInside($0, p) }.count
            unused[i].partOf = paths.filter { $0 != p && isInside(p, $0) && (used[$0] ?? .distantPast) >= limit }.max { $0.count < $1.count }
        }
        unused.sort { a, b in
            let x = a.created ?? .distantFuture, y = b.created ?? .distantFuture
            return x == y ? a.path < b.path : x < y
        }
        return ProjectHistory(recent: recent, unused: unused)
    }

    /// Whether a folder can be a project: yours, and not the system's, a tool's or one of the big ones of your home folder.
    static func isProjectFolder(_ path: String, home: String = Paths.home.path) -> Bool {
        let p = normPath(path), h = normPath(home)
        guard p != h, isInside(p, h) else { return false }
        let parts = p.dropFirst(h.count + 1).split(separator: "/")
        guard !parts.contains(where: { $0.hasPrefix(".") }), parts.first != "Library" else { return false }
        return parts.count > 1 || !["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public", "Applications"].contains(String(parts[0]))
    }

    /// Reads everything from disk; takes a moment, so off the main thread.
    static func load(open: [String], lastUse: [String: Double], cursorRecents: Bool) -> ProjectHistory {
        let fm = FileManager.default
        let cursor = CursorWorkspaces.uses()
        let sessions = Scanner(cacheFile: URL(fileURLWithPath: "/dev/null")).folderUses()
            + (CodexSessions.sessions(for: Paths.home.path) + CursorCLISessions.sessions(for: Paths.home.path)).map { (folder: $0.cwd, at: $0.modified) }
        // `lastUse` includes projects that were closed here long ago.
        let here = lastUse.map { (folder: $0.key, at: Date(timeIntervalSince1970: $0.value)) }
        var candidates = open + (cursorRecents ? CursorRecents.load() + cursor.map(\.folder) : []) + here.map(\.folder)
        // A folder where only a terminal was opened counts unless it is part of a project.
        let main = candidates.map(normPath).filter { isProjectFolder($0) }
        for f in sessions.map({ repoFolder($0.folder) }) + ClaudeFolders.known() where !main.contains(where: { isInside(f, $0) }) { candidates.append(f) }
        candidates = candidates.filter { p in
            var dir: ObjCBool = false
            return isProjectFolder(p) && fm.fileExists(atPath: p, isDirectory: &dir) && dir.boolValue
        }
        return build(candidates: candidates, uses: cursor + sessions + here, open: open) { p in
            let v = try? URL(fileURLWithPath: p).resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
            return (v?.creationDate, v?.contentModificationDate)
        }
    }
}

/// Folders opened in Cursor and when each was last in use: Cursor writes a small database per folder.
enum CursorWorkspaces {
    static func uses() -> [(folder: String, at: Date)] {
        let root = Paths.home.appendingPathComponent("Library/Application Support/Cursor/User/workspaceStorage")
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { d in
            guard let data = try? Data(contentsOf: d.appendingPathComponent("workspace.json")),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let uri = o["folder"] as? String, let url = URL(string: uri), url.isFileURL,
                  let at = try? d.appendingPathComponent("state.vscdb").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { return nil }
            return (normPath(url.path), at)
        }
    }
}

/// Every folder Claude has been opened in, also those whose conversations it has already deleted.
enum ClaudeFolders {
    static func known() -> [String] {
        guard let d = try? Data(contentsOf: Paths.home.appendingPathComponent(".claude.json")),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let p = o["projects"] as? [String: Any] else { return [] }
        return p.keys.sorted()
    }
}

/// A project moved to the Trash from the ⌘O window, and where it is now, to bring it back.
struct TrashedProject: Equatable {
    var place: URL?
    var error: String?
}

extension AppStore {
    /// Why a project can't be thrown away right now; nil if it can.
    func reasonToKeep(_ path: String) -> String? {
        if projects.contains(where: { isInside($0.path, path) }) { return tr("It's open in Hypercoder: close it first.") }
        if live.contains(where: { isInside($0.cwd, path) }) { return tr("It has an open session: close it first.") }
        return nil
    }
}

/// A list of the ⌘O window, with its title and how many it has.
@MainActor private struct HistoryCard<Rows: View>: View {
    let title: LocalizedStringKey
    var note: String?
    /// Nil while it is being read.
    let count: Int?
    let height: CGFloat
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary)
                if let count { Text(verbatim: "\(count)").font(.system(size: fs(12))).foregroundStyle(.tertiary) } else { ProgressView().controlSize(.mini) }
                Spacer(minLength: 0)
                if let note { Text(verbatim: note).font(.system(size: fs(11.5))).foregroundStyle(.tertiary).lineLimit(1) }
            }
            .padding(.horizontal, sp(14)).padding(.vertical, sp(9)).explains("project-lists")
            Divider()
            ScrollView {
                LazyVStack(spacing: sp(1)) { rows }.padding(sp(6))
            }
        }
        .frame(height: height)
        .pickerCard()
    }
}

@MainActor private func historyTitle(_ p: KnownProject, struck: Bool = false, parent shown: Bool = true) -> some View {
    let parent = ((p.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
    return HStack(spacing: sp(8)) {
        Text(ProjectNames.shown(p.path)).font(.system(size: fs(13))).strikethrough(struck).lineLimit(1).layoutPriority(1)
        if shown { Text(parent).font(.system(size: fs(11.5))).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle) }
    }
}

/// How many open tasks each project has: those of its note and the ones Faena has for it.
enum ProjectTasks {
    /// `notes`: the note of each project, as Faena writes its path. `inNotes`: tasks counted in those notes.
    static func count(_ paths: [String], tasks: [FaenaTask], known: [String: String], notes: [String: String], inNotes: [String: Int]) -> [String: Int] {
        let projectOf = Dictionary(notes.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
        var n: [String: Int] = [:]
        // The note you chose decides over what a name suggests.
        for t in tasks { if let p = projectOf[t.path] ?? known[t.id].map(normPath) { n[p, default: 0] += 1 } }
        return Dictionary(paths.map { p in (p, max(n[normPath(p)] ?? 0, inNotes[normPath(p)] ?? 0)) }, uniquingKeysWith: { a, _ in a })
    }

    static func label(_ n: Int?) -> String? { n.map { $0 == 0 ? tr("no tasks") : $0 == 1 ? tr("1 task") : tr("\($0) tasks") } }

    /// Reads the notes and compares thousands of tasks, so off the main thread. Nil without Faena or Obsidian.
    @MainActor static func load(_ paths: [String]) async -> [String: Int]? {
        let faena = FaenaStore.shared, notes = ProjectNotes.shared
        guard faena.loaded || notes.isOn else { return nil }
        let tasks = faena.tasks, given = notes.given, vault = notes.vault
        let names = paths.map { (path: $0, names: [ProjectNames.shown($0), ($0 as NSString).lastPathComponent]) }
        return await Task.detached(priority: .userInitiated) {
            let known = TaskMatch.know(tasks, among: names.map { TaskMatch.Candidate(path: $0.path, names: $0.names) }).project
            let inNotes = given.compactMapValues { n in vault.flatMap { try? String(contentsOfFile: $0 + "/" + n, encoding: .utf8) }.map(NoteRules.openTasks) }
            return count(paths, tasks: tasks, known: known, notes: given, inNotes: inNotes)
        }.value
    }
}

/// A project that opens with a click, with something about it on the right.
private struct HistoryRow: View {
    let project: KnownProject
    let note: String?
    /// Its open tasks; nil: not known.
    var tasks: Int?
    /// The folder it is in, after the name.
    var parent = true
    let choose: (String) -> Void

    var body: some View {
        Button { choose(project.path) } label: {
            HStack(spacing: sp(8)) {
                historyTitle(project, parent: parent)
                Spacer(minLength: 0)
                if let t = ProjectTasks.label(tasks) { Text(verbatim: t).font(.system(size: fs(11.5))).foregroundStyle(tasks == 0 ? .tertiary : .secondary).fixedSize() }
                // In a column of its own, so the tasks line up.
                if let note { Text(verbatim: note).font(.system(size: fs(11.5)).monospacedDigit()).foregroundStyle(.secondary).fixedSize().frame(minWidth: 30 * CGFloat(AppStore.shared.panelScale), alignment: .trailing) }
            }
            .padding(.horizontal, sp(8)).padding(.vertical, sp(5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: project.path))
    }
}

/// How many times each project has been opened here. The activity log says it too, but it drops its oldest part.
struct ProjectOpens: Codable, Equatable {
    var since: Date
    var times: [String: Int] = [:]

    /// Going through the projects one by one isn't opening them, nor is what is left on screen when another is closed.
    static func counts(via: String) -> Bool { !["next-project", "closed", "hidden"].contains(via) }

    /// Most opened first; the same times, by name.
    var ranking: [(path: String, times: Int)] {
        times.map { (path: $0.key, times: $0.value) }.sorted { $0.times == $1.times ? $0.path < $1.path : $0.times > $1.times }
    }

    /// What the activity log remembers from before there was a count.
    static func fromLog(_ text: String, now: Date = Date()) -> ProjectOpens {
        let time = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        var out = ProjectOpens(since: now)
        for l in text.split(separator: "\n") {
            let c = l.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard c.count > 3, let at = try? time.parse(c[0]) else { continue }
            out.since = min(out.since, at)
            if c[1] == "project", c[2].hasPrefix("/"), c[3].hasPrefix("via="), counts(via: String(c[3].dropFirst(4))) { out.times[normPath(c[2]), default: 0] += 1 }
        }
        return out
    }
}

/// The projects opened most times, to the left of the picker.
struct MostOpened: View {
    let opens: ProjectOpens
    let tasks: [String: Int]?
    let height: CGFloat
    let matches: (String) -> Bool
    let choose: (String) -> Void
    @Environment(AppStore.self) private var store
    /// Without the folders that are no longer there.
    @State private var all: [(path: String, times: Int)] = []

    var body: some View {
        let shown = all.filter { !store.isHidden($0.path) && matches($0.path) }
        HistoryCard(title: "Most opened", note: tr("since \(opens.since.formatted(.dateTime.day().month(.abbreviated)))"), count: shown.count, height: height) {
            ForEach(shown, id: \.path) { p in HistoryRow(project: KnownProject(path: p.path), note: "\(p.times)×", tasks: tasks?[p.path], parent: false, choose: choose) }
        }
        .onAppear { all = opens.ranking.filter { FileManager.default.fileExists(atPath: $0.path) } }
        .help("How many times you have opened each one in Hypercoder")
    }
}

/// The two lists beside the picker. `matches` applies what you type there.
struct ProjectHistoryPanels: View {
    @Environment(AppStore.self) private var store
    let history: ProjectHistory?
    let tasks: [String: Int]?
    let height: CGFloat
    let matches: (String) -> Bool
    let choose: (String) -> Void
    /// Rows stay in their place once in the Trash, so the next click can't fall on another project.
    @State private var trashed: [String: TrashedProject] = [:]

    var body: some View {
        VStack(spacing: sp(10)) {
            HistoryCard(title: "Recently opened", count: history.map { shown($0.recent).count }, height: height * 0.42 - sp(5)) {
                ForEach(shown(history?.recent)) { p in HistoryRow(project: p, note: p.opened.map { compactAge($0) }, tasks: tasks?[p.path], choose: choose) }
            }
            HistoryCard(title: "Not opened in the last 30 days", count: history.map { shown($0.unused).filter { trashed[$0.path]?.place == nil }.count }, height: height * 0.58 - sp(5)) {
                ForEach(shown(history?.unused)) { p in unusedRow(p) }
            }
        }
    }

    private func shown(_ list: [KnownProject]?) -> [KnownProject] { (list ?? []).filter { !store.isHidden($0.path) && matches($0.path) } }

    private func unusedRow(_ p: KnownProject) -> some View {
        let gone = trashed[p.path]
        let inTrash = gone?.place != nil
        return HStack(spacing: sp(8)) {
            Button { choose(p.path) } label: {
                VStack(alignment: .leading, spacing: sp(1)) {
                    historyTitle(p, struck: inTrash)
                    if let e = gone?.error { Text(verbatim: e).font(.system(size: fs(11.5))).foregroundStyle(.orange) }
                    else { Text(verbatim: inTrash ? tr("In the Trash") : detail(p)).font(.system(size: fs(11.5))).foregroundStyle(.secondary).lineLimit(2) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(inTrash)
            .help(Text(verbatim: p.path))
            if inTrash {
                Button("Undo") { restore(p) }.controlSize(.small)
            } else {
                Button { discard(p) } label: { Image(systemName: "trash").frame(width: 24, height: 22).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("Move the folder to the Trash").explains("project-lists")
                    .accessibilityLabel("Move the folder to the Trash")
            }
        }
        .padding(.horizontal, sp(8)).padding(.vertical, sp(5))
        .opacity(inTrash ? 0.6 : 1)
    }

    private func detail(_ p: KnownProject) -> String {
        func day(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).year()) }
        var parts: [String] = []
        if let c = p.created { parts.append(tr("Created \(day(c))")) }
        parts.append(p.opened.map { tr("last opened \(day($0))") } ?? tr("no record of being opened"))
        if let t = tasks?[p.path], t > 0, let l = ProjectTasks.label(t) { parts.append(l) }
        // Not opened, yet something writes there: worth knowing before throwing it away.
        if let c = p.changed, c > Date().addingTimeInterval(-Double(ProjectHistory.quietDays) * 86_400) { parts.append(tr("changed \(day(c))")) }
        if let w = p.partOf { parts.append(tr("inside “\(ProjectNames.shown(w))”, which you do use")) }
        if p.inside > 0 { parts.append(p.inside == 1 ? tr("contains another project from the list") : tr("contains \(p.inside) other projects from the list")) }
        return parts.joined(separator: " · ")
    }

    private func discard(_ p: KnownProject) {
        if let why = store.reasonToKeep(p.path) { trashed[p.path] = TrashedProject(error: why); return }
        Task {
            let r = await Task.detached { () -> TrashedProject in
                var place: NSURL?
                do {
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: p.path), resultingItemURL: &place)
                    return TrashedProject(place: place as URL?)
                } catch { return TrashedProject(error: error.localizedDescription) }
            }.value
            trashed[p.path] = r
            ActivityLog.write("project-trash", project: p.path, r.place.map { "to=\($0.path)" } ?? "error=\(r.error ?? "-")")
        }
    }

    private func restore(_ p: KnownProject) {
        guard let place = trashed[p.path]?.place else { return }
        do {
            try FileManager.default.moveItem(at: place, to: URL(fileURLWithPath: p.path))
            trashed[p.path] = nil
            ActivityLog.write("project-restored", project: p.path)
        } catch {
            // Still in the Trash: said in an alert, so the row keeps its Undo.
            let a = NSAlert()
            a.messageText = tr("Couldn't bring it back")
            a.informativeText = error.localizedDescription
            a.runModal()
        }
    }
}

extension View {
    /// Background, border and shadow of the ⌘O window.
    func pickerCard() -> some View {
        background(RoundedRectangle(cornerRadius: rad(12)).fill(Color(nsColor: .windowBackgroundColor)))
            .clipShape(RoundedRectangle(cornerRadius: rad(12)))
            .overlay(RoundedRectangle(cornerRadius: rad(12)).stroke(Color.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
    }
}
