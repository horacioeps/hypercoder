import AppKit
import CryptoKit
import SwiftUI

// A short name that is only of one session (SH-k7m2pq) or of one Faena task (TF-ab12cd), to say which one you mean.

/// The session's comes out of its own id, so nothing has to be written down and every machine and Faena get the same one.
/// The task's is the 🆔 that Obsidian's Tasks plugin uses.
enum ShortCode {
    enum Kind { case session, task }
    static let length = 6
    /// Without the characters that are easily mistaken: 0, 1, i, l, o.
    private static let letters = Array("23456789abcdefghjkmnpqrstuvwxyz")

    /// Twelve characters: the first six are the code; the rest, for when two sessions begin alike.
    static func full(_ session: String) -> String {
        var n = SHA256.hash(data: Data(session.lowercased().utf8)).prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        var out = ""
        for _ in 0..<12 { out.append(letters[Int(n % 31)]); n /= 31 }
        return out
    }
    static func session(_ id: String) -> String {
        let f = full(id)
        return "SH-" + f.prefix(SessionFinder.repeated.contains(String(f.prefix(length))) ? length + 2 : length)
    }

    /// What someone typed, if it is a code: «sh-k7m2pq», «TF ab12cd».
    static func parse(_ typed: String) -> (kind: Kind, code: String)? {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard t.hasPrefix("sh") || t.hasPrefix("tf"), let mark = t.dropFirst(2).first, "- –".contains(mark) else { return nil }
        let code = String(t.dropFirst(3))
        guard code.count >= 4, code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else { return nil }
        return (t.hasPrefix("sh") ? .session : .task, code)
    }

    static let scheme = "hypercoder"
    static func link(_ session: String) -> String { "\(scheme)://session/\(session)" }
    /// Only the id of a session: a link can show one that exists, never start one or write in it.
    static func session(in url: URL) -> String? {
        guard url.scheme?.lowercased() == scheme, url.host() == "session", url.query() == nil, url.fragment() == nil else { return nil }
        let id = String(url.path().dropFirst()).lowercased()
        return UUID(uuidString: id) == nil ? nil : id
    }
}

/// Finds any session of this Mac, also those of projects that aren't open.
enum SessionFinder {
    struct Found: Identifiable, Equatable, Sendable {
        let id: String
        let cwd: String
        var title: String?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var twice: Set<String> = []
    /// Codes that two sessions share: theirs are shown longer.
    static var repeated: Set<String> { lock.withLock { twice } }

    static func alike(_ ids: Set<String>) -> Set<String> {
        var seen = Set<String>(), out = Set<String>()
        for id in ids { let c = String(ShortCode.full(id).prefix(ShortCode.length)); if !seen.insert(c).inserted { out.insert(c) } }
        return out
    }

    /// Claude names each file after its session: no need to read them.
    private static func files() -> [(id: String, file: URL)] {
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(at: Paths.projects, includingPropertiesForKeys: nil)) ?? []).flatMap { dir in
            ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "jsonl" }
                .map { ($0.deletingPathExtension().lastPathComponent, $0) }
        }
    }
    private static func others() -> [ScannedSession] {
        FlowSessions.visible(CodexSessions.sessions(for: Paths.home.path) + CursorCLISessions.sessions(for: Paths.home.path))
    }

    /// Reads folders and files: not for the main thread.
    static func find(remotes: [Found], where matches: (String) -> Bool) -> [Found] {
        let files = files(), others = others()
        let same = alike(Set(files.map(\.id) + others.map(\.id) + remotes.map(\.id)))
        lock.withLock { twice = same }
        var seen = Set<String>()
        let claude = files.filter { matches($0.id) }.compactMap { id, f in
            (try? Data(contentsOf: f, options: .alwaysMapped)).flatMap { firstStringValue(key: "cwd", in: $0) }.map { Found(id: id, cwd: $0) }
        }
        let rest = others.filter { matches($0.id) }.map { Found(id: $0.id, cwd: $0.cwd, title: AppStore.title(of: $0, live: nil)) }
        return (remotes.filter { matches($0.id) } + claude + rest).filter { seen.insert($0.id).inserted }
    }
}

extension AppStore {
    /// The code of a session, once its id is the final one: Codex gives its own a moment after starting.
    func code(_ id: String) -> String? {
        terminals[id]?.unidentified == true || remotes[id]?.isCloud == true ? nil : ShortCode.session(id)
    }

    /// `ids`: exactly those; without them, the ones whose code begins like that.
    func find(code: String, ids: [String]? = nil) async -> [SessionFinder.Found] {
        let there = remotes.values.filter { !$0.isCloud }.map { SessionFinder.Found(id: $0.id, cwd: $0.project, title: $0.title ?? tr("New Session")) }
        let found = await Task.detached(priority: .userInitiated) {
            SessionFinder.find(remotes: there) { id in ids?.contains(id) ?? ShortCode.full(id).hasPrefix(code) }
        }.value
        var out = found.filter { !isHidden($0.cwd) }
        for i in out.indices where out[i].title == nil {
            let s = out[i], scanner = scanner
            let list = await withCheckedContinuation { c in scanner.queue.async { c.resume(returning: scanner.sessions(for: s.cwd)) } }
            out[i].title = list.first { $0.id == s.id }.map(title(of:))
        }
        return out
    }

    /// From a link in Obsidian, in Faena or anywhere: shows the session, without sending or starting anything.
    func openLink(_ url: URL) {
        guard let id = ShortCode.session(in: url) else { return }
        Task {
            if hidingPersonal { toggleHidingPersonal() } // asked for by name
            guard let s = await find(code: "", ids: [id]).first else {
                let a = NSAlert()
                a.messageText = tr("Session \(ShortCode.session(id)) is not on this Mac")
                a.informativeText = tr("It may have been deleted, or belong to another computer.")
                if DebugSnapshot.isOn { ActivityLog.write("link-missing", project: "", "id=\(id)") } else { a.runModal() }
                return
            }
            showPicker = false; showTasks = false; manualAt = nil
            FlowStore.shared.panel = nil
            jump(to: s.id, cwd: s.cwd)
        }
    }

    func copy(_ text: String) {
        if DebugSnapshot.isOn { return } // the clipboard is yours
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

extension FaenaTask {
    var code: String? { uid.map { "TF-" + $0 } }
    /// Shows it in Faena, if it is on this Mac; if not, its code is copied.
    @MainActor static func show(_ code: String) {
        let uid = String(code.dropFirst(3))
        if let u = URL(string: "faena://tf/" + uid), !DebugSnapshot.isOn, NSWorkspace.shared.urlForApplication(toOpen: u) != nil { NSWorkspace.shared.open(u) } else { AppStore.shared.copy(code) }
    }
}

/// The codes of a session and of its task, over it.
struct CodeTags: View {
    @Environment(AppStore.self) private var store
    let id: String
    @State private var copied = false

    var body: some View {
        if let code = store.code(id) {
            Button {
                store.copy(code); copied = true
                Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
            } label: { face(copied ? tr("Copied") : code, .secondary) }
                .buttonStyle(.plain).help("The code of this session: click to copy it").explains("codes")
                .contextMenu { Button("Copy the Link") { store.copy(ShortCode.link(id)) } }
        }
        if let task = FaenaStore.shared.code(of: id) {
            Button { FaenaTask.show(task) } label: { face(task, .green) }
                .buttonStyle(.plain).help("The task of this session: click to see it in Faena").explains("codes")
                .contextMenu { Button("Copy \(task)") { store.copy(task) } }
        }
    }

    private func face(_ t: String, _ color: Color) -> some View {
        Text(verbatim: t).font(.system(size: fs(11), weight: .medium, design: .monospaced)).foregroundStyle(.primary.opacity(0.8))
            .padding(.horizontal, sp(6)).padding(.vertical, sp(1))
            .background(Capsule().fill(color.opacity(0.16))).overlay(Capsule().strokeBorder(color.opacity(0.45), lineWidth: 1))
            .lineLimit(1).fixedSize().contentShape(Capsule())
    }
}

/// In the menu of a session, in either panel.
struct CodeItems: View {
    @Environment(AppStore.self) private var store
    let id: String
    var body: some View {
        if let code = store.code(id) { Button("Copy \(code)") { store.copy(code) } }
        if let task = FaenaStore.shared.code(of: id) { Button("See \(task) in Faena") { FaenaTask.show(task) } }
    }
}

/// In “Open project”: what a code stands for.
struct CodeResults: View {
    @Environment(AppStore.self) private var store
    let typed: String
    let found: [SessionFinder.Found]?
    let task: FaenaTask?

    var body: some View {
        VStack(alignment: .leading, spacing: sp(4)) {
            if let task {
                Button { if let c = task.code { store.showPicker = false; FaenaTask.show(c) } } label: {
                    line("checklist", task.title, [task.code, TaskMatch.noteName(task.path)].compactMap { $0 }.joined(separator: " · "))
                }
                .buttonStyle(.plain).help("See it in Faena")
            }
            ForEach(found ?? []) { s in
                Button { store.showPicker = false; store.jump(to: s.id, cwd: s.cwd) } label: {
                    line("terminal", s.title ?? tr("Session"), ShortCode.session(s.id) + " · " + ProjectNames.shown(s.cwd))
                }
                .buttonStyle(.plain).help("Go to this session")
            }
            if found == nil { ProgressView().controlSize(.small).padding(sp(10)) }
            if found?.isEmpty == true {
                Text(task == nil ? "Nothing has this code." : "No session is linked to this task.").font(.system(size: fs(12.5))).foregroundStyle(.secondary).padding(sp(10))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
            Image(systemName: icon).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: sp(1)) {
                Text(verbatim: title).font(.system(size: fs(13.5))).lineLimit(2)
                Text(verbatim: detail).font(.system(size: fs(12))).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, sp(10)).padding(.vertical, sp(6)).contentShape(Rectangle())
    }
}
