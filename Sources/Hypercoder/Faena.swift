import SwiftUI

// Faena, a task app on top of an Obsidian vault: a session can be linked to one of its tasks. The link lives in
// the task's own text («▶ SH-k7m2pq», the same one Obsidian shows), so there is a single place where it is written.

struct FaenaTask: Decodable, Equatable, Identifiable {
    let id: String
    let path: String
    let line: Int
    let raw: String
    let text: String
    var start: String?
    /// What is written under the task.
    var notes: String?
    var due: String?
    var scheduled: String?
    var parent: String?
    /// Its name for other tasks (🆔), and those it waits for (⛔).
    var uid: String?
    var depends_on: [String]?
    /// Project proposed for a loose task: the path of its note.
    var proj: String?

    /// The older ones say «▶ Claude» and open in Cursor.
    private static let link = try! NSRegularExpression(pattern: #"\s*\[▶ [^\]]*\]\((?:hypercoder://session/|(?:cursor|vscode)://anthropic\.claude-code/open\?session=)([0-9a-f-]+)\)"#)

    var sessions: [String] {
        Self.link.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } }
    }
    /// As read by a person: without the links to sessions.
    var title: String {
        Self.link.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
            .replacingOccurrences(of: #"\[\[(?:[^\]|]*\|)?([^\]]*)\]\]"#, with: "$1", options: .regularExpression)
    }
    func linked(to session: String, project: String) -> String {
        let label = project.filter { !"[]".contains($0) }
        return text + " [▶ \(ShortCode.session(session)): \(label)](\(ShortCode.link(session)))"
    }
    func unlinked(from session: String) -> String {
        var t = text
        for m in Self.link.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            if let r = Range(m.range, in: text), let id = Range(m.range(at: 1), in: text), text[id] == session { t.removeSubrange(r) }
        }
        return t
    }
}

enum FaenaRules {
    static func day(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    enum Change: Equatable { case none, snooze(until: Date), wake }

    /// What a new start date in Faena means for the session. The first time a task is seen, nothing.
    static func change(before: String??, now start: String?, today: Date, calendar: Calendar = .current) -> Change {
        guard let before, before != start else { return .none }
        guard let start, start > day(today, calendar: calendar) else { return .wake }
        let n = start.split(separator: "-").compactMap { Int($0) }
        guard n.count == 3, let d = calendar.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: 9)) else { return .none }
        return .snooze(until: d)
    }

    /// The tasks that best match what you type.
    static func search(_ query: String, in tasks: [FaenaTask], limit: Int = 6) -> [FaenaTask] {
        if let c = ShortCode.parse(query) { return Array(coded(c.kind, c.code, in: tasks).prefix(limit)) }
        func plain(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
        let words = plain(query).split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard !words.isEmpty else { return [] }
        return Array(tasks.lazy.filter { t in let p = plain(t.title); return words.allSatisfy { p.contains($0) } }.prefix(limit))
    }

    /// The task with that code, or those linked to that session.
    static func coded(_ kind: ShortCode.Kind, _ code: String, in tasks: [FaenaTask]) -> [FaenaTask] {
        tasks.filter { t in kind == .task ? t.uid?.lowercased() == code : t.sessions.contains { ShortCode.full($0).hasPrefix(code) } }
    }

    /// Codes of the tasks by session: those of open tasks, and the ones that were known and are no longer open.
    static func codes(_ known: [String: String], tasks: [FaenaTask]) -> [String: String] {
        let open = Set(tasks.compactMap(\.uid))
        var out = known.filter { !open.contains($0.value) }, own = Set<String>()
        for t in tasks { for s in t.sessions where own.insert(s).inserted { out[s] = t.uid } }
        return out
    }

    /// Only over https, or this Mac.
    static func server(_ s: String) -> URL? {
        guard let u = URL(string: s.trimmingCharacters(in: CharacterSet(charactersIn: " /"))), let host = u.host() else { return nil }
        return u.scheme == "https" || (u.scheme == "http" && ["127.0.0.1", "localhost"].contains(host)) ? u : nil
    }

    static func token(inEnvFile text: String) -> String? {
        for l in text.split(whereSeparator: \.isNewline) {
            var l = l.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("export ") { l = String(l.dropFirst(7)) }
            let kv = l.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if kv.count == 2, kv[0] == "FAENA_TOKEN" { return kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "'\"")) }
        }
        return nil
    }
}

@MainActor @Observable
final class FaenaStore {
    static let shared = FaenaStore()
    @ObservationIgnored private let defaults = UserDefaults.standard
    var server: String { didSet { defaults.set(server, forKey: "faenaServer"); loaded = false; tasks = []; refresh() } }
    /// Text file with a line FAENA_TOKEN=…; the token itself is never saved here.
    var tokenFile: String { didSet { defaults.set(tokenFile, forKey: "faenaTokenFile") } }
    private(set) var tasks: [FaenaTask] = [] { didSet { index() } }
    private(set) var loaded = false
    private(set) var problem: String?
    private(set) var bySession: [String: FaenaTask] = [:]
    /// 🆔 of each session's task. Kept, so a session still says its task when that is finished.
    private(set) var codes = UserDefaults.standard.dictionary(forKey: "faenaCodes") as? [String: String] ?? [:]
    func code(of session: String) -> String? { isOn ? codes[session].map { "TF-" + $0 } : nil }
    /// Start dates as last seen, by session, to notice what you change in Faena.
    @ObservationIgnored private var seen: [String: String]
    @ObservationIgnored private var busy = false

    var isOn: Bool { FaenaRules.server(server) != nil }

    private init() {
        server = defaults.string(forKey: "faenaServer") ?? ""
        tokenFile = defaults.string(forKey: "faenaTokenFile") ?? "~/.config/faena.env"
        seen = defaults.dictionary(forKey: "faenaSeen") as? [String: String] ?? [:]
    }

    private func index() {
        var d: [String: FaenaTask] = [:]
        for t in tasks { for s in t.sessions where d[s] == nil { d[s] = t } }
        bySession = d
        guard !tasks.isEmpty else { return }
        let c = FaenaRules.codes(codes, tasks: tasks)
        if c != codes { codes = c; defaults.set(c, forKey: "faenaCodes") }
    }

    private struct Failure: LocalizedError { let errorDescription: String? }

    private func call(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> Data {
        guard let base = FaenaRules.server(server), let url = URL(string: base.absoluteString + path) else { throw Failure(errorDescription: tr("The Faena address is not valid: it must start with https.")) }
        let env = URL(fileURLWithPath: (tokenFile as NSString).expandingTildeInPath)
        guard let token = ProcessInfo.processInfo.environment["FAENA_TOKEN"] ?? (try? String(contentsOf: env, encoding: .utf8)).flatMap(FaenaRules.token(inEnvFile:)) else {
            throw Failure(errorDescription: tr("FAENA_TOKEN is missing in \(tokenFile)."))
        }
        var r = URLRequest(url: url, timeoutInterval: 30)
        r.httpMethod = method
        r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if !AppLanguage.isSpanish { r.setValue("en", forHTTPHeaderField: "X-Faena-Language") }
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await URLSession.shared.data(for: r)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            if path == "/tasks/plan", code == 404 { throw Failure(errorDescription: tr("The Faena server is too old for this: update it.")) }
            if code == 400, let e = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let m = e["error"] as? String { throw Failure(errorDescription: m) }
            throw Failure(errorDescription: code == 409 ? tr("The task has changed in Obsidian. Try again.") : tr("Faena answers with error \(code)."))
        }
        return data
    }

    func refresh() {
        guard isOn, !busy else { return }
        busy = true
        Task { await load(); busy = false }
    }

    private func load() async {
        struct List: Decodable { let tasks: [FaenaTask] }
        do {
            let data = try await call("GET", "/tasks?status=open")
            let list = try await Task.detached { try JSONDecoder().decode(List.self, from: data).tasks }.value
            if list != tasks { tasks = list }
            loaded = true
            if problem != nil { problem = nil }
            follow()
        } catch { problem = error.localizedDescription }
    }

    /// Postponing the task in Faena snoozes its sessions, and bringing it back wakes them.
    private func follow() {
        var now: [String: String] = [:]
        for (id, t) in bySession {
            now[id] = t.start ?? ""
            let before: String?? = seen[id].map { $0.isEmpty ? nil : $0 }
            switch FaenaRules.change(before: before, now: t.start, today: Date()) {
            case .none: break
            case .wake: DayStore.shared.wake(id, tellFaena: false)
            case .snooze(let until):
                guard let s = AppStore.shared.scannedSession(id) else { break }
                DayStore.shared.snooze(id, until: until, title: AppStore.shared.title(forSession: id, liveName: nil), cwd: s.cwd, tellFaena: false)
            }
        }
        if now != seen { seen = now; defaults.set(seen, forKey: "faenaSeen") }
    }

    private func change(_ session: String, _ t: FaenaTask, _ changes: [String: Any], then: ((FaenaTask) -> Void)? = nil) {
        Task {
            do {
                let id = t.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? t.id
                let data = try await call("PATCH", "/tasks/" + id, ["path": t.path, "line": t.line, "raw": t.raw, "changes": changes])
                let new = try JSONDecoder().decode(FaenaTask.self, from: data)
                if let i = tasks.firstIndex(where: { $0.id == t.id }) { tasks[i] = new }
                for s in new.sessions { seen[s] = new.start ?? "" }
                defaults.set(seen, forKey: "faenaSeen")
                problem = nil
                then?(new)
            } catch { problem = error.localizedDescription; await load() }
        }
    }

    /// Links between tasks, and dates: all or nothing (PlanPane.swift).
    func plan(_ items: [[String: Any]]) async throws {
        _ = try await call("POST", "/tasks/plan", ["items": items])
        await load()
    }

    func link(_ session: String, to t: FaenaTask, project: String) {
        guard !t.sessions.contains(session) else { return }
        change(session, t, ["text": t.linked(to: session, project: project)])
    }
    /// A server that is too old answers without having given it.
    func giveCode(_ session: String) {
        guard let t = bySession[session], t.uid == nil else { return }
        change(session, t, ["uid": true]) { if $0.uid == nil { self.problem = tr("The Faena server is too old for this: update it.") } }
    }
    func unlink(_ session: String) {
        guard let t = bySession[session] else { return }
        seen[session] = nil
        codes[session] = nil
        change(session, t, ["text": t.unlinked(from: session)])
    }

    /// Faena counts in days: a snooze within today leaves the task as it is.
    func snoozed(_ session: String, until: Date) {
        let day = FaenaRules.day(until)
        guard let t = bySession[session], day > FaenaRules.day(Date()), t.start != day else { return }
        change(session, t, ["start": day])
    }
    func woken(_ session: String) {
        let today = FaenaRules.day(Date())
        guard let t = bySession[session], let s = t.start, s > today else { return }
        change(session, t, ["start": today])
    }
}

/// In the right panel: the task of the session on screen, or a search to link one.
struct FaenaContent: View {
    let session: String
    let project: Project
    @State private var query = ""
    var body: some View {
        let faena = FaenaStore.shared
        VStack(alignment: .leading, spacing: sp(6)) {
            if let t = faena.bySession[session] {
                Text(verbatim: t.title).font(.system(size: fs(12), weight: .medium)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                Text(verbatim: [t.start.map { tr("from \($0)") }, (t.path as NSString).lastPathComponent].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: fs(10.5))).foregroundStyle(.secondary)
                HStack(spacing: sp(6)) {
                    if let c = t.code {
                        Button { FaenaTask.show(c) } label: { Text(verbatim: c).monospaced() }.help("See it in Faena").explains("codes")
                    } else {
                        Button("Give It a Code") { faena.giveCode(session) }.help("Writes a short code, TF-…, in the task").explains("codes")
                    }
                    Button("Remove the link") { faena.unlink(session) }
                }
                .buttonStyle(.bordered).controlSize(.small)
            } else if faena.loaded {
                if let c = faena.code(of: session) { Text("Its task was \(c), which is no longer open.").font(.system(size: fs(11.5))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                TextField("Search for a task to link", text: $query).textFieldStyle(.roundedBorder).font(.system(size: fs(11.5)))
                ForEach(FaenaRules.search(query, in: faena.tasks)) { t in
                    Button { faena.link(session, to: t, project: project.name); query = "" } label: {
                        Label { Text(verbatim: t.title).lineLimit(2).multilineTextAlignment(.leading) } icon: { Image(systemName: "link") }
                            .font(.system(size: fs(11.5))).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Link this session to the task")
                }
                Text("Once linked, snoozing the session until another day postpones the task, and the other way round.")
                    .font(.system(size: fs(10.5))).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            } else if faena.problem == nil {
                ProgressView().controlSize(.small)
            }
            if let p = faena.problem { Text(verbatim: p).font(.system(size: fs(10.5))).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
