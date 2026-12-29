import Foundation

// What you did each day: how long in each project and session, how you moved between them, and what each agent and
// model used. The time is counted here, only while you are at it; the tokens are read from the agents' own files.

/// Time at the front with the keyboard or the mouse in use, as stretches in one project. One file per day.
struct DayRecord: Codable, Equatable {
    struct Stretch: Codable, Equatable { var project: String, from: Date, to: Date }
    var stretches: [Stretch] = []
    /// Seconds with each session on screen.
    var sessions: [String: Double] = [:]
    /// Project of each of them.
    var places: [String: String] = [:]

    /// A pause longer than this, or another project, starts a new stretch.
    static let pause: TimeInterval = 180

    mutating func add(_ seconds: TimeInterval, project: String, session: String?, now: Date) {
        guard seconds > 0 else { return }
        if let session { sessions[session, default: 0] += seconds; places[session] = project }
        if let l = stretches.last, l.project == project, now.timeIntervalSince(l.to) < Self.pause { stretches[stretches.count - 1].to = now } else {
            stretches.append(Stretch(project: project, from: now.addingTimeInterval(-seconds), to: now))
        }
    }

    var time: [String: Double] { stretches.reduce(into: [:]) { $0[$1.project, default: 0] += $1.to.timeIntervalSince($1.from) } }
}

/// Tokens of one model.
struct ModelUse: Codable, Equatable {
    var total = 0, written = 0, replies = 0
    /// What it read for the first time, neither written nor kept from before.
    var fresh = 0
    static func += (a: inout ModelUse, b: ModelUse) { a.total += b.total; a.written += b.written; a.replies += b.replies; a.fresh += b.fresh }
}

/// What a session's file says, by day and model. It goes on from where it left off, so each part is read once.
struct FileUse: Codable {
    var session = "", cwd = "", kind = AgentKind.claude
    var offset = 0
    var days: [String: [String: ModelUse]] = [:]
    /// Codex names its model apart from its counts, and repeats a count when only the limits changed.
    var model = "", lastTotal = -1
    /// Claude's answers counted here, as short numbers.
    var answers: [UInt64] = []
}

enum UsageScan {
    static func day(_ d: Date) -> String { FaenaRules.day(d) }

    /// The same number for the same text in every run (FNV-1a).
    static func number(_ s: String) -> UInt64 { s.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 } }

    /// Reads what is new in a file. `seen` has the answers counted already, in any file: Claude writes a line per part
    /// of an answer, all with the same count, and a fork starts with a copy of its parent's.
    static func read(_ url: URL, _ old: FileUse?, kind: AgentKind, seen: inout Set<UInt64>, iso: ISO8601DateFormatter) -> FileUse {
        var f = old ?? FileUse(kind: kind)
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped), let end = data.lastIndex(of: 10) else { return f }
        if data.count < f.offset { seen.subtract(f.answers); f = FileUse(kind: kind) }
        guard end >= f.offset else { return f }
        if f.session.isEmpty {
            // The work of its subagents counts as its own: `<session>/subagents/….jsonl`.
            let parts = url.pathComponents
            f.session = parts.lastIndex(of: "subagents").map { parts[$0 - 1] } ?? url.deletingPathExtension().lastPathComponent
        }
        let markers = kind == .codex ? [Data("\"token_count\"".utf8), Data("\"turn_context\"".utf8), Data("\"session_meta\"".utf8)] : [Data("\"usage\":{".utf8)]
        let chunk = data[f.offset...end]
        func object(_ line: Data) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] }
        func n(_ d: [String: Any], _ k: String) -> Int { (d[k] as? NSNumber)?.intValue ?? 0 }
        if kind == .claude, f.cwd.isEmpty, let r = fastFirst(Data("\"cwd\":\"".utf8), in: chunk, from: chunk.startIndex) {
            let s = chunk[..<r.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? chunk.startIndex, e = chunk[r.upperBound...].firstIndex(of: 10) ?? chunk.endIndex
            f.cwd = object(Data(chunk[s..<e]))?["cwd"] as? String ?? ""
        }
        // The next place of each marker, to take the lines in order.
        var next = markers.map { fastFirst($0, in: chunk, from: chunk.startIndex) }
        while let r = next.compactMap({ $0 }).min(by: { $0.lowerBound < $1.lowerBound }) {
            let s = chunk[..<r.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? chunk.startIndex, e = chunk[r.upperBound...].firstIndex(of: 10) ?? chunk.endIndex
            for i in markers.indices { if let x = next[i], x.lowerBound < e { next[i] = fastFirst(markers[i], in: chunk, from: e) } }
            guard e - s < 2_000_000 else { continue }
            autoreleasepool {
                guard let o = object(Data(chunk[s..<e])) else { return }
                func add(_ model: String, _ u: ModelUse) {
                    guard let at = (o["timestamp"] as? String).flatMap(iso.date(from:)) else { return }
                    f.days[day(at), default: [:]][model, default: ModelUse()] += u
                }
                if kind == .claude {
                    guard o["type"] as? String == "assistant", let m = o["message"] as? [String: Any], let u = m["usage"] as? [String: Any],
                          let id = (m["id"] as? String).map(number), let model = m["model"] as? String, model != "<synthetic>", seen.insert(id).inserted else { return }
                    f.answers.append(id)
                    let out = n(u, "output_tokens")
                    add(model, ModelUse(total: n(u, "input_tokens") + n(u, "cache_read_input_tokens") + n(u, "cache_creation_input_tokens") + out, written: out, replies: 1,
                                        fresh: n(u, "input_tokens") + n(u, "cache_creation_input_tokens")))
                } else {
                    guard let p = o["payload"] as? [String: Any] else { return }
                    if o["type"] as? String == "session_meta" { f.session = p["id"] as? String ?? f.session; f.cwd = p["cwd"] as? String ?? f.cwd; return }
                    if o["type"] as? String == "turn_context" { f.model = p["model"] as? String ?? f.model; return }
                    guard p["type"] as? String == "token_count", let info = p["info"] as? [String: Any], let t = info["total_token_usage"] as? [String: Any],
                          let l = info["last_token_usage"] as? [String: Any], n(t, "total_tokens") != f.lastTotal else { return }
                    f.lastTotal = n(t, "total_tokens")
                    add(f.model.isEmpty ? "Codex" : f.model, ModelUse(total: n(l, "total_tokens"), written: n(l, "output_tokens"), replies: 1,
                                                                              fresh: max(0, n(l, "input_tokens") - n(l, "cached_input_tokens"))))
                }
            }
        }
        f.offset = end + 1
        return f
    }
}

/// One day, ready to show.
struct DaySummary: Equatable {
    struct Session: Equatable, Identifiable {
        let id: String, project: String, kind: AgentKind
        var seconds = 0.0, models: [String: ModelUse] = [:]
        var use: ModelUse { models.values.reduce(into: ModelUse()) { $0 += $1 } }
    }
    struct Project: Equatable, Identifiable { let id: String; var seconds = 0.0, sessions = 0, use = ModelUse() }
    let day: String
    let sessions: [Session]
    let projects: [Project]
    let models: [String: ModelUse]
    let stretches: [DayRecord.Stretch]
    /// The projects you went to, in order. Only from the log, for the days before the time was counted.
    let went: [String]
    let use: ModelUse
    /// The time was being counted that day.
    var hasTime: Bool { !stretches.isEmpty }
    var seconds: Double { projects.map(\.seconds).reduce(0, +) }
    var isEmpty: Bool { sessions.isEmpty && projects.isEmpty }

    /// Times you went from one project to another; passing through for less than 5 seconds isn't going.
    var switches: Int {
        let p = hasTime ? stretches.filter { $0.to.timeIntervalSince($0.from) >= 5 }.map(\.project) : went
        return zip(p, p.dropFirst()).filter { $0 != $1 }.count
    }

    init(day: String, sessions: [Session], stretches: [DayRecord.Stretch] = [], went: [String] = []) {
        var p: [String: Project] = [:], m: [String: ModelUse] = [:]
        for s in sessions {
            p[s.project, default: Project(id: s.project)].sessions += 1
            p[s.project]!.use += s.use
            for (k, u) in s.models { m[k, default: ModelUse()] += u }
        }
        for s in stretches { p[s.project, default: Project(id: s.project)].seconds += s.to.timeIntervalSince(s.from) }
        self.day = day
        self.sessions = sessions.sorted { ($0.seconds, $0.use.total, $0.id) > ($1.seconds, $1.use.total, $1.id) }
        projects = p.values.sorted { ($0.seconds, $0.use.total, $0.id) > ($1.seconds, $1.use.total, $1.id) }
        models = m
        use = m.values.reduce(into: ModelUse()) { $0 += $1 }
        self.stretches = stretches
        self.went = went
    }

    /// Without the projects that can't be seen now.
    func only(_ seen: (String) -> Bool) -> DaySummary {
        DaySummary(day: day, sessions: sessions.filter { seen($0.project) }, stretches: stretches.filter { seen($0.project) }, went: went.filter(seen))
    }

    static func make(_ day: String, files: [FileUse], record: DayRecord?, went: [String], projectOf: (String) -> String?) -> DaySummary {
        var s: [String: Session] = [:]
        for f in files {
            guard let models = f.days[day], let project = projectOf(f.cwd) else { continue }
            for (m, u) in models { s[f.session, default: Session(id: f.session, project: project, kind: f.kind)].models[m, default: ModelUse()] += u }
        }
        // Those without tokens to count (Cursor's, or on another machine) are known by the time you gave them.
        for (id, sec) in record?.sessions ?? [:] where sec >= 5 {
            if s[id] != nil { s[id]!.seconds = sec } else if let p = record?.places[id].flatMap(projectOf) { s[id] = Session(id: id, project: p, kind: .cursor, seconds: sec) }
        }
        return DaySummary(day: day, sessions: Array(s.values), went: went.compactMap(projectOf)).with((record?.stretches ?? []).compactMap { x in
            projectOf(x.project).map { DayRecord.Stretch(project: $0, from: x.from, to: x.to) }
        })
    }
    private func with(_ s: [DayRecord.Stretch]) -> DaySummary { DaySummary(day: day, sessions: sessions, stretches: s, went: went) }

    /// Projects gone to each day, from the activity log.
    static func went(_ log: String) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for l in log.split(separator: "\n") {
            let c = l.split(separator: "\t", maxSplits: 3).map(String.init)
            if c.count > 2, c[1] == "project", c[2].hasPrefix("/") { out[String(c[0].prefix(10)), default: []].append(normPath(c[2])) }
        }
        return out
    }

    /// What stands out, in a few sentences. `before`: the previous days, to compare.
    func remarks(before: [DaySummary], name: (String) -> String) -> [String] {
        var out: [String] = []
        let long = stretches.max { $0.to.timeIntervalSince($0.from) < $1.to.timeIntervalSince($1.from) }
        if hasTime, switches > 0 {
            let mean = Int((seconds / Double(switches + 1) / 60).rounded())
            out.append(tr("You changed project \(switches) times: \(max(1, mean)) minutes in a row on average."))
            if let long, long.to.timeIntervalSince(long.from) >= 600 { out.append(tr("Your longest stretch was in \(name(long.project)): \(spell(long.to.timeIntervalSince(long.from))).")) }
        } else if switches > 0 { out.append(tr("You changed project \(switches) times.")) }
        let total = use.total
        if total > 0 {
            let top = sessions.sorted { $0.use.total > $1.use.total }
            if top.count >= 5 {
                let three = top.prefix(3).map(\.use.total).reduce(0, +) * 100 / total
                if three >= 50 { out.append(tr("3 of your \(top.count) sessions used \(three) % of the tokens. Compacting a long session, or starting a new one, spends less.")) }
            }
            if let m = models.max(by: { $0.value.total < $1.value.total }), models.count > 1 { out.append(tr("\(m.key) used \(m.value.total * 100 / total) % of the tokens.")) }
            let others = before.map(\.use.total).filter { $0 > 0 }
            if others.count >= 3 {
                let mean = others.reduce(0, +) / others.count, change = (total - mean) * 100 / max(1, mean)
                if abs(change) >= 25 { out.append(change > 0 ? tr("\(change) % more tokens than the average of the days before.") : tr("\(-change) % fewer tokens than the average of the days before.")) }
            }
        }
        let short = sessions.filter { $0.use.replies <= 2 }.count
        if short >= 3 { out.append(tr("\(short) sessions had one or two answers: maybe they fitted in one you already had.")) }
        return out
    }
}

/// «1 h 20 min», «35 min».
func spell(_ seconds: Double) -> String {
    let m = Int((seconds / 60).rounded())
    return m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
}

@MainActor @Observable
final class Journal {
    static let shared = Journal()
    /// How many days it goes back.
    nonisolated static let span = 14
    /// In «Usage»: the days instead of the tokens.
    var showsDays = UserDefaults.standard.bool(forKey: "usageShowsDays") { didSet { UserDefaults.standard.set(showsDays, forKey: "usageShowsDays") } }
    var chosen = ""
    private(set) var days: [DaySummary] = []
    /// Part already read, the first time; nil when it is up to date.
    private(set) var progress: Double?
    private(set) var titles: [String: String] = [:]

    @ObservationIgnored private var today: (day: String, record: DayRecord)?
    @ObservationIgnored private var written = Date.distantPast
    @ObservationIgnored private var waiting: [@MainActor () -> Void] = []

    nonisolated static var folder: URL {
        // A copy under test must not write in your days.
        if DebugSnapshot.isOn { return FileManager.default.temporaryDirectory.appendingPathComponent("hypercoder-days") }
        return Paths.home.appendingPathComponent("Library/Application Support/Hypercoder/days")
    }
    nonisolated private static func file(_ day: String) -> URL { folder.appendingPathComponent(day + ".json") }
    nonisolated private static func record(_ day: String) -> DayRecord? { (try? Data(contentsOf: file(day))).flatMap { try? JSONDecoder().decode(DayRecord.self, from: $0) } }

    // MARK: Counting

    func add(_ seconds: TimeInterval, project: String, session: String?, now: Date = Date()) {
        let day = UsageScan.day(now)
        if today?.day != day { save(); today = (day, Self.record(day) ?? DayRecord()) }
        today!.record.add(seconds, project: normPath(project), session: session, now: now)
        if now.timeIntervalSince(written) > 60 { save(); written = now }
    }

    /// A session got its final id.
    func move(_ old: String, to new: String) {
        if let v = today?.record.sessions.removeValue(forKey: old) { today!.record.sessions[new, default: 0] += v }
        if let v = today?.record.places.removeValue(forKey: old) { today!.record.places[new] = v }
    }

    func save() {
        guard let today, !today.record.stretches.isEmpty else { return }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let d = try? JSONEncoder().encode(today.record) { try? d.write(to: Self.file(today.day), options: .atomic) }
    }

    // MARK: Reading

    func open() {
        AppStore.shared.hideCards()
        chosen = UsageScan.day(Date())
        showsDays = true
        FlowStore.shared.panel = .usage
        load()
    }

    /// `then`: once it is up to date; if it was being read already, when that ends.
    func load(then: (@MainActor () -> Void)? = nil) {
        if let then { waiting.append(then) }
        guard progress == nil else { return }
        progress = 0
        save()
        let projects = AppStore.shared.projects.map(\.path)
        Task {
            var last = Date.distantPast
            let result = await Task.detached(priority: .userInitiated) { () -> [DaySummary] in
                Self.read(projects: projects) { p in
                    guard Date().timeIntervalSince(last) > 0.3 else { return }
                    last = Date()
                    DispatchQueue.main.async { MainActor.assumeIsolated { if Journal.shared.progress != nil { Journal.shared.progress = p } } }
                }
            }.value
            days = result
            progress = nil
            let w = waiting; waiting = []
            w.forEach { $0() }
            name()
        }
    }

    /// Titles of the sessions shown, project by project.
    private func name() {
        let scanner = AppStore.shared.scanner, folders = Set(days.flatMap { $0.projects.map(\.id) })
        Task {
            for f in folders {
                let list = await withCheckedContinuation { c in scanner.queue.async { c.resume(returning: scanner.sessions(for: f)) } }
                for s in list { titles[s.id] = AppStore.shared.title(of: s) }
            }
        }
    }

    private struct Cache: Codable { static let current = 2; var version = Cache.current; var files: [String: FileUse] = [:] }

    /// Project of a folder; nil for the work of scripts and of other apps, not yours.
    nonisolated static func place(_ cwd: String, in projects: [String]) -> String? {
        let c = normPath(cwd)
        return c.isEmpty || c.hasPrefix("/private/tmp/") || c.hasPrefix("/tmp/") || c.contains("/var/folders/") || c.contains("/Library/Caches/") || c.contains("/.claude/jobs/") ? nil
            : projects.map(normPath).filter { isInside(c, $0) }.max { $0.count < $1.count } ?? repoFolder(c)
    }

    nonisolated private static func read(projects: [String], progress: (Double) -> Void) -> [DaySummary] {
        let fm = FileManager.default, now = Date(), cal = Calendar.current
        let start = cal.startOfDay(for: cal.date(byAdding: .day, value: 1 - span, to: now)!)
        let cacheFile = Paths.home.appendingPathComponent("Library/Caches/Hypercoder/usage.json")
        var cache = (try? Data(contentsOf: cacheFile)).flatMap { try? JSONDecoder().decode(Cache.self, from: $0) } ?? Cache()
        if cache.version != Cache.current { cache = Cache() }
        var found: [(url: URL, size: Int, kind: AgentKind, born: Date)] = []
        for (root, kind) in [(Paths.projects, AgentKind.claude), (CodexSessions.root, .codex)] {
            guard let e = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .creationDateKey]) else { continue }
            for case let f as URL in e where f.pathExtension == "jsonl" {
                guard let v = try? f.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .creationDateKey]), let m = v.contentModificationDate, m >= start else { continue }
                found.append((f, v.fileSize ?? 0, kind, v.creationDate ?? m))
            }
        }
        found.sort { $0.born < $1.born } // a parent before its forks, so that the answers are its own
        var seen = Set(cache.files.values.flatMap(\.answers))
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let all = Double(max(1, found.map { max(0, $0.size - (cache.files[$0.url.path]?.offset ?? 0)) }.reduce(0, +)))
        var done = 0.0, files: [String: FileUse] = [:]
        for f in found {
            let old = cache.files[f.url.path]
            if let old, old.offset == f.size { files[f.url.path] = old; continue }
            done += Double(max(0, f.size - (old?.offset ?? 0)))
            files[f.url.path] = autoreleasepool { UsageScan.read(f.url, old, kind: f.kind, seen: &seen, iso: iso) }
            progress(done / all)
        }
        cache.files = files
        try? fm.createDirectory(at: cacheFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(cache) { try? d.write(to: cacheFile, options: .atomic) }

        var known: [String: String?] = [:]
        func projectOf(_ cwd: String) -> String? {
            if let k = known[cwd] { return k }
            let p = place(cwd, in: projects)
            known[cwd] = p
            return p
        }
        let went = DaySummary.went(ActivityLog.text()), list = Array(files.values)
        return (0..<span).compactMap { n in
            let day = UsageScan.day(cal.date(byAdding: .day, value: -n, to: now)!)
            let d = DaySummary.make(day, files: list, record: record(day), went: went[day] ?? [], projectOf: projectOf)
            return d.isEmpty ? nil : d
        }
    }
}
