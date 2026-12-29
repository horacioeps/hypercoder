import SwiftUI

// Each project has a note in your Obsidian vault, with its tasks. You confirm which one it is; a project without
// a note, or whose note has hardly any open task, is marked in red.

/// Rules, kept apart from the view so they can be tested.
enum NoteRules {
    /// Fewer open tasks than this and the project is marked.
    static let enoughTasks = 2

    /// The vault open in Obsidian or, failing that, the one used last. Those in folders macOS protects are left out:
    /// reading them asks for permission, and you may not want this at all. They can still be written in Settings.
    static func vault(inSettings json: Data, home: String) -> String? {
        guard let o = try? JSONSerialization.jsonObject(with: json) as? [String: Any], let all = o["vaults"] as? [String: [String: Any]] else { return nil }
        let guarded = ["Documents", "Desktop", "Downloads", "Library/Mobile Documents", "Library/CloudStorage"].map { home + "/" + $0 }
        return all.values.compactMap { v -> (open: Bool, at: Double, path: String)? in
            guard let p = v["path"] as? String, !guarded.contains(where: { isInside(p, $0) }) else { return nil }
            return (v["open"] as? Bool ?? false, (v["ts"] as? NSNumber)?.doubleValue ?? 0, p)
        }.max { ($0.open ? 1 : 0, $0.at) < ($1.open ? 1 : 0, $1.at) }?.path
    }

    /// Tasks still to do: «- [ ]», at any depth.
    static func openTasks(in text: String) -> Int { openTaskLines(in: text).count }
    static func openTaskLines(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { l in
            let t = l.drop { $0 == " " || $0 == "\t" || $0 == ">" }
            guard let mark = t.first, "-*+".contains(mark) else { return nil }
            let rest = t.dropFirst().drop { $0 == " " }
            return rest.hasPrefix("[ ] ") ? String(rest.dropFirst(4)) : nil
        }
    }

    /// Names of the notes a text links to, once each, as they appear.
    static func links(in text: String) -> [String] {
        var seen = Set<String>()
        return text.matches(of: #/\[\[([^\]\|#^]+)/#).map { $0.1.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !isDaily($0) && seen.insert($0.lowercased()).inserted }
    }

    static func isDaily(_ name: String) -> Bool { name.contains(#/^(.*\/)?\d{4}-\d{2}-\d{2}/#) }

    /// How much a note's name looks like the project's; 0: nothing.
    static func likeness(_ note: String, _ project: String) -> Int {
        let n = TaskMatch.words(note), p = TaskMatch.words(project)
        guard !n.isEmpty, !p.isEmpty else { return 0 }
        if n == p { return 100 }
        if n.joined() == p.joined() { return 95 }
        // «Garden MASTER» is the main note about the garden.
        func bare(_ w: [String]) -> [String] { w.filter { !["master", "index", "main"].contains($0) } }
        if bare(n) == bare(p), !bare(n).isEmpty { return 90 }
        func inside(_ a: [String], _ b: [String]) -> Bool { a.joined().count >= 4 && a.count <= b.count && (0...(b.count - a.count)).contains { Array(b[$0..<$0 + a.count]) == a } }
        // One name inside the other says more the closer they are in length.
        if inside(p, n) || inside(n, p) {
            let a = Double(n.joined().count), b = Double(p.joined().count)
            return 40 + Int(40 * min(a, b) / max(a, b))
        }
        let common = Set(n).intersection(p).filter { $0.count >= 4 }.count
        return common * 2 >= min(n.count, p.count) && common > 0 ? 20 + common : 0
    }

    /// Likeness from which a note is proposed; the rest only appear in the list to choose from.
    static let enoughLikeness = 55
    static func guess(_ notes: [String], names: [String]) -> String? {
        candidates(notes, names: names).first.flatMap { n in names.contains { likeness(TaskMatch.noteName(n), $0) >= enoughLikeness } ? n : nil }
    }

    /// The notes most like the project, best first; `notes` are paths within the vault. The same likeness: the one less deep.
    static func candidates(_ notes: [String], names: [String]) -> [String] {
        notes.compactMap { n -> (score: Int, depth: Int, path: String)? in
            let s = names.map { likeness(TaskMatch.noteName(n), $0) }.max() ?? 0
            return s > 0 ? (s, n.split(separator: "/").count, n) : nil
        }.sorted { ($1.score, $0.depth, $0.path) < ($0.score, $1.depth, $1.path) }.map(\.path)
    }
}

/// How a project stands with its note.
enum NoteState: Equatable {
    /// `guess`: the one that looks most like it.
    case none(guess: String?)
    /// It was moved, renamed or deleted.
    case lost(String)
    case note(String, tasks: Int, links: [String])

    var isPoor: Bool { if case .note(_, let n, _) = self { return n < NoteRules.enoughTasks }; return true }
}

@MainActor @Observable
final class ProjectNotes {
    static let shared = ProjectNotes()
    @ObservationIgnored private let defaults = UserDefaults.standard
    /// Empty: the one Obsidian has open.
    var folder: String { didSet { defaults.set(folder, forKey: "obsidianVault"); find(); refresh(all: true) } }
    /// Marks in red the projects that need a note or tasks.
    var marks: Bool { didSet { defaults.set(marks, forKey: "noteMarks") } }
    private(set) var vault: String?
    /// Note of each project, by normalized path, as a path within the vault.
    private(set) var given: [String: String] { didSet { defaults.set(given, forKey: "projectNotes") } }
    private(set) var states: [String: NoteState] = [:]
    /// Every note of the vault, as paths within it.
    private(set) var notes: [String] = []
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var again = false

    var isOn: Bool { vault != nil }

    private init() {
        folder = defaults.string(forKey: "obsidianVault") ?? ""
        marks = defaults.object(forKey: "noteMarks") as? Bool ?? true
        given = defaults.dictionary(forKey: "projectNotes") as? [String: String] ?? [:]
        find()
    }

    private func find() {
        let own = (folder.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        var found: String? = own.isEmpty ? nil : own
        if own.isEmpty, let d = try? Data(contentsOf: Paths.home.appendingPathComponent("Library/Application Support/obsidian/obsidian.json")) {
            found = NoteRules.vault(inSettings: d, home: Paths.home.path)
        }
        var dir: ObjCBool = false
        vault = found.flatMap { FileManager.default.fileExists(atPath: $0, isDirectory: &dir) && dir.boolValue ? normPath($0) : nil }
    }

    func state(_ project: String) -> NoteState? { isOn ? states[normPath(project)] : nil }
    func needsNote(_ project: String) -> Bool { marks && !AppStore.shared.isQuickChat(project) && state(project)?.isPoor == true }

    func set(_ note: String?, for project: String) {
        given[normPath(project)] = note
        refresh()
    }

    /// Counts the tasks again; `all` also reads the list of notes, which takes longer.
    func refresh(all: Bool = false) {
        guard let vault else { return }
        if busy { again = again || all; return }
        busy = true
        let projects = AppStore.shared.projects.map { (normPath($0.path), [ProjectNames.shown($0.path), ($0.path as NSString).lastPathComponent]) }
        let given = given, known = all || notes.isEmpty ? nil : notes
        Task {
            let (list, states) = await Task.detached(priority: .utility) { () -> ([String], [String: NoteState]) in
                let list = known ?? Self.list(vault)
                var out: [String: NoteState] = [:]
                for (path, names) in projects {
                    if let n = given[path] {
                        if let text = try? String(contentsOfFile: vault + "/" + n, encoding: .utf8) {
                            out[path] = .note(n, tasks: NoteRules.openTasks(in: text), links: NoteRules.links(in: text))
                        } else { out[path] = .lost(n) }
                    } else { out[path] = NoteState.none(guess: NoteRules.guess(list, names: names)) }
                }
                return (list, out)
            }.value
            if list != notes { notes = list }
            if states != self.states { self.states = states }
            busy = false
            if again || given != self.given { let all = again; again = false; refresh(all: all) }
        }
    }

    nonisolated private static func list(_ vault: String) -> [String] {
        let root = URL(fileURLWithPath: vault)
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var out: [String] = []
        for case let f as URL in e where f.pathExtension == "md" {
            let p = normPath(f.path)
            guard isInside(p, vault), !NoteRules.isDaily(TaskMatch.noteName(p)) else { continue }
            out.append(String(p.dropFirst(vault.count + 1)))
        }
        return out.sorted()
    }

    // MARK: Opening it

    func open(_ note: String) {
        guard let vault else { return }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let path = (vault + "/" + note).addingPercentEncoding(withAllowedCharacters: allowed), let url = URL(string: "obsidian://open?path=" + path) else { return }
        if let i = LinkTarget.intercept { i(.file(vault + "/" + note)); return } // testing
        if !NSWorkspace.shared.open(url) { NSWorkspace.shared.open(URL(fileURLWithPath: vault + "/" + note)) }
    }

    /// The note a link names: by its path or, as Obsidian does, by its name alone.
    func resolve(_ link: String) -> String? {
        let l = normPath(link) + (link.hasSuffix(".md") ? "" : ".md")
        return notes.first { $0 == l } ?? notes.first { $0.hasSuffix("/" + l) }
    }

    /// A new note with a place for its tasks, where you say.
    func create(for project: String) {
        guard let vault else { return }
        let p = NSSavePanel()
        p.message = tr("New note for \(ProjectNames.shown(project)), inside your vault")
        // With the notes of the other projects.
        let folders = Dictionary(grouping: given.values.map { ($0 as NSString).deletingLastPathComponent }, by: { $0 }).max { $0.value.count < $1.value.count }?.key ?? ""
        p.directoryURL = URL(fileURLWithPath: vault + "/" + folders)
        p.nameFieldStringValue = ProjectNames.shown(project) + ".md"
        guard p.runModal() == .OK, let url = p.url else { return }
        let path = normPath(url.path)
        guard isInside(path, vault), !FileManager.default.fileExists(atPath: path) else {
            let a = NSAlert()
            a.messageText = tr("The note has to be a new one inside your vault")
            a.informativeText = vault
            a.runModal()
            return
        }
        do { try ("# " + tr("Tasks") + "\n\n- [ ] \n").write(toFile: path, atomically: true, encoding: .utf8) } catch { NSAlert(error: error).runModal(); return }
        let note = String(path.dropFirst(vault.count + 1))
        set(note, for: project)
        refresh(all: true)
        open(note)
    }
}

/// The note of a project, over its sessions: opens it, or asks which one it is.
struct ProjectNoteRow: View {
    let project: Project
    /// Only the icon, for the tabs' layout.
    var compact = false
    @State private var picking = false

    private var notes: ProjectNotes { .shared }

    var body: some View {
        if let state = notes.state(project.path) {
            let poor = notes.needsNote(project.path)
            HStack(spacing: sp(6)) {
                switch state {
                case .note(let n, let tasks, _):
                    Button { notes.open(n) } label: {
                        label(TaskMatch.noteName(n), detail: tasks == 1 ? tr("1 task") : tr("\(tasks) tasks"), poor: poor)
                    }
                    .buttonStyle(.plain)
                    .help(poor ? tr("Opens the project's note in Obsidian. In red because it has fewer than 2 open tasks.") : tr("Opens the project's note in Obsidian"))
                case .lost(let n):
                    label(tr("“\(TaskMatch.noteName(n))” is no longer there"), poor: poor)
                    if !compact { Button("Choose…") { picking = true }.controlSize(.small) }
                case .none(let guess):
                    if let guess, !compact {
                        label(tr("Is “\(TaskMatch.noteName(guess))” its note?"), poor: poor).help(Text(verbatim: guess))
                        Button("Yes") { notes.set(guess, for: project.path) }.controlSize(.small)
                        Button("Other…") { picking = true }.controlSize(.small)
                    } else {
                        Button { picking = true } label: { label(tr("Choose its Obsidian note…"), poor: poor) }.buttonStyle(.plain)
                            .help("This project has no Obsidian note yet")
                    }
                }
            }
            .padding(.horizontal, sp(compact ? 4 : 8)).padding(.vertical, sp(4))
            .background(RoundedRectangle(cornerRadius: rad(6)).fill(poor ? Color.red.opacity(0.13) : Color.primary.opacity(0.04)))
            .overlay { if poor { RoundedRectangle(cornerRadius: rad(6)).strokeBorder(Color.red.opacity(0.45), lineWidth: 1) } }
            .contextMenu { NoteItems(project: project) { picking = true } }
            .popover(isPresented: $picking, arrowEdge: .trailing) { NotePicker(project: project) { picking = false } }
            .explains("project-note")
        }
    }

    private func label(_ text: String, detail: String? = nil, poor: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: sp(5)) {
            Image(systemName: "doc.text").font(.system(size: fs(11))).foregroundStyle(poor ? Color.red : .secondary)
            if !compact {
                Text(verbatim: text).font(.system(size: fs(12))).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if let detail { Text(verbatim: detail).font(.system(size: fs(11)).monospacedDigit()).foregroundStyle(poor ? Color.red : .secondary).fixedSize() }
        }
        .contentShape(Rectangle())
    }
}

/// Right-click menu of the note.
struct NoteItems: View {
    let project: Project
    let pick: () -> Void
    var body: some View {
        let notes = ProjectNotes.shared
        if case .note(let n, _, let links) = notes.state(project.path) {
            Button("Open in Obsidian") { notes.open(n) }
            let linked = links.compactMap { notes.resolve($0) }.filter { $0 != n }.prefix(15)
            if !linked.isEmpty {
                Menu("Notes it links to") {
                    ForEach(Array(linked), id: \.self) { l in Button { notes.open(l) } label: { Text(verbatim: TaskMatch.noteName(l)) } }
                }
            }
            Divider()
        }
        Button("Choose Another Note…") { pick() }
        Button("Create a Note…") { notes.create(for: project.path) }
        if notes.given[normPath(project.path)] != nil { Button("Unlink the Note") { notes.set(nil, for: project.path) } }
    }
}

/// Every note of the vault, the ones most like the project first.
struct NotePicker: View {
    let project: Project
    let close: () -> Void
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    var body: some View {
        let notes = ProjectNotes.shared
        let words = TaskMatch.plain(query).split(separator: " ")
        let list = Array((query.isEmpty ? NoteRules.candidates(notes.notes, names: [project.name, (project.path as NSString).lastPathComponent])
                          : notes.notes.filter { n in let p = TaskMatch.plain(n); return words.allSatisfy { p.contains($0) } }
                              .sorted { (TaskMatch.noteName($0).count, $0) < (TaskMatch.noteName($1).count, $1) }).prefix(60))
        VStack(alignment: .leading, spacing: 0) {
            TextField("Type to search your notes", text: $query).textFieldStyle(.plain).font(.system(size: fs(13))).focused($focused)
                .padding(sp(10))
                .onChange(of: query) { index = 0 }
                .onKeyPress(.downArrow) { index = min(index + 1, max(0, list.count - 1)); return .handled }
                .onKeyPress(.upArrow) { index = max(0, index - 1); return .handled }
                .onKeyPress(.return) { if list.indices.contains(index) { choose(list[index]) }; return .handled }
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: sp(1)) {
                    if list.isEmpty {
                        Text(query.isEmpty ? "No note looks like this project. Type to search them all, or create one." : "No note matches.")
                            .font(.system(size: fs(12))).foregroundStyle(.secondary).padding(sp(8))
                    }
                    ForEach(Array(list.enumerated()), id: \.element) { i, n in
                        Button { choose(n) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(verbatim: TaskMatch.noteName(n)).font(.system(size: fs(12.5))).lineLimit(2)
                                Text(verbatim: (n as NSString).deletingLastPathComponent).font(.system(size: fs(10.5))).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, sp(8)).padding(.vertical, sp(4))
                            .background(RoundedRectangle(cornerRadius: rad(6)).fill(i == index ? Color.accentColor.opacity(0.3) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(sp(6))
            }
            .frame(height: 280)
            Divider()
            Button("Create a Note…") { close(); notes.create(for: project.path) }.controlSize(.small).padding(sp(10))
        }
        .frame(width: 380)
        .takesKeyboard($focused)
        .onAppear { notes.refresh(all: true) }
    }

    private func choose(_ n: String) { ProjectNotes.shared.set(n, for: project.path); close() }
}
