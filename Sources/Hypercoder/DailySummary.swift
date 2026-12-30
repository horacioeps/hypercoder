import Foundation

// The summary of a day: what was done in each project, all together, as text. Which sessions were used each day comes
// from «Your days» (Journal.swift); what was asked and answered, from their own files. Claude writes it when you ask,
// or by itself once the day is over, if you turn that on. What a session's own summary already tells isn't asked again.

/// One request of the day, with the session it was made in.
struct DailyTurn: Equatable {
    let session: String
    let kind: AgentKind
    let turn: SessionTurn
    /// Only Claude gives its messages a name that no other session has.
    var key: String { kind == .claude ? turn.key : session + "/" + turn.key }
}

/// What there is to tell of a project that day.
struct DailyWork: Equatable, Identifiable {
    struct Session: Equatable, Identifiable {
        let id: String, title: String
        /// The server, or «Cloud».
        var place: String?
        /// The session it is in the list, when its conversation has another name.
        var owner: String?
        var turns: [DailyTurn]
    }
    let project: String
    var seconds = 0.0
    var sessions: [Session] = []
    /// Titles of those used that day whose messages have no date, or aren't on this Mac.
    var unread: [String] = []
    var id: String { project }
    var turns: [DailyTurn] { sessions.flatMap(\.turns) }
}

struct DailyNote: Codable, Equatable {
    struct Project: Codable, Equatable, Identifiable {
        var path: String, name: String, seconds: Double, text: String, done: [String], left: [String]
        var id: String { path }
    }
    var day: String
    var updated = Date()
    var line = ""
    var projects: [Project] = []
    var requests: [String: SessionNote.Request] = [:]
    var isWhole: Bool { !line.isEmpty }

    func missing(_ work: [DailyWork]) -> [DailyTurn] { work.flatMap(\.turns).filter { requests[$0.key]?.size != $0.turn.size } }
}

enum DailyWriter {
    static let whole = NoteWriter.common + """

    You get what was asked and done in one day, by project and session, already summed up. The person wants to see the day in perspective. Return:
    - "line": the whole day in 2 to 4 sentences: what it went into, the main results and what is still open. Name the projects.
    - "projects": one for each project, with its number "n":
      - "text": 1 to 3 sentences with what was done there and where it got to.
      - "done": its results, the most important first, one short sentence each, at most 8. Put together the requests about the same thing; leave out the ones that say nothing, such as "go on". Empty if "text" already says it all.
      - "left": what was still pending at the end of the day, at most 5 short items. A later request may have finished what an earlier one left. Empty if nothing is.
    Answer only with JSON: {"line":"","projects":[{"n":1,"text":"","done":[""],"left":[""]}]}
    """

    static func question(_ note: DailyNote, _ work: [DailyWork], name: (String) -> String) -> String {
        "Day: \(note.day)\n\n" + work.enumerated().map { i, w in
            "# Project \(i + 1): \(name(w.project))\n" + w.sessions.map { s in
                "Session: \(s.title)\n" + s.turns.compactMap { note.requests[$0.key] }.map { "- [\($0.state.rawValue)] \($0.asked) → \($0.done)" }.joined(separator: "\n")
            }.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    static func read(_ text: String, into note: DailyNote, _ work: [DailyWork], name: (String) -> String) -> DailyNote? {
        guard let o = NoteWriter.object(text), case let line = NoteWriter.line(o["line"]), !line.isEmpty else { return nil }
        func list(_ v: Any?) -> [String] { (v as? [Any] ?? []).map { NoteWriter.line($0) }.filter { !$0.isEmpty } }
        var told: [Int: DailyNote.Project] = [:]
        for p in o["projects"] as? [[String: Any]] ?? [] {
            guard let n = (p["n"] as? NSNumber)?.intValue, work.indices.contains(n - 1), case let t = NoteWriter.line(p["text"]), !t.isEmpty else { continue }
            told[n] = .init(path: work[n - 1].project, name: name(work[n - 1].project), seconds: work[n - 1].seconds, text: t, done: list(p["done"]), left: list(p["left"]))
        }
        // A project left out would look like one with no work.
        guard told.count == work.count else { return nil }
        var out = note
        out.line = line
        out.projects = told.sorted { $0.key < $1.key }.map(\.value)
        return out
    }

    /// `turns` of a session that belong to a day. Without dates, only if it began and ended that day; nil if it can't be known.
    static func only(_ day: String, _ turns: [SessionTurn], born: Date?, modified: Date) -> [SessionTurn]? {
        guard turns.contains(where: { $0.date != nil }) else {
            let first = born.map(UsageScan.day), last = UsageScan.day(modified)
            if turns.isEmpty || last < day || first.map({ $0 > day }) == true { return [] }
            // The first message is from when it began.
            return first == day && (last == day || turns.count == 1) ? turns.map { t in var t = t; t.date = born; return t } : first != nil && turns.count == 1 ? [] : nil
        }
        return turns.filter { $0.date.map(UsageScan.day) == day }
    }

    static func markdown(_ n: DailyNote, title: String, hidden: (String) -> Bool = { _ in false }) -> String {
        let seen = n.projects.filter { !hidden($0.path) }
        var out = ["# \(title)"]
        if seen.count == n.projects.count { out.append(n.line) }
        for p in seen {
            out += ["## \(p.name)", p.text]
            if !p.done.isEmpty { out.append(p.done.map { "- " + $0 }.joined(separator: "\n")) }
            if !p.left.isEmpty { out += ["**" + tr("Left to do") + "**", p.left.map { "- [ ] " + $0 }.joined(separator: "\n")] }
        }
        return out.joined(separator: "\n\n") + "\n"
    }
}

@MainActor @Observable
final class DailyNotes {
    static let shared = DailyNotes()
    struct Work: Equatable { let day: String; let since: Date; var done = 0; var total = 0 }

    private(set) var notes: [String: DailyNote] = [:]
    /// What was asked each day, already read.
    private(set) var found: [String: [DailyWork]] = [:]
    /// Those being looked at now.
    private(set) var reading: [String: Int] = [:]
    /// Places that didn't answer.
    private(set) var silent: [String: [String]] = [:]
    private(set) var work: Work?
    private(set) var problems: [String: String] = [:]
    var chosen = ""
    /// Writes each day once it is over.
    var byItself = UserDefaults.standard.bool(forKey: "dailyByItself") { didSet { UserDefaults.standard.set(byItself, forKey: "dailyByItself"); tried = "" } }
    @ObservationIgnored private var processes: [Int: Process] = [:]
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var asked = 0
    /// The day it was last tried by itself.
    @ObservationIgnored private(set) var tried = ""

    nonisolated private static var folder: URL {
        if DebugSnapshot.isOn { return FileManager.default.temporaryDirectory.appendingPathComponent("hypercoder-daily") }
        return Paths.home.appendingPathComponent("Library/Application Support/Hypercoder/daily")
    }

    private init() {
        for f in (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "json" {
            if let d = try? Data(contentsOf: f), let n = try? JSONDecoder().decode(DailyNote.self, from: d) { notes[n.day] = n }
        }
    }

    /// The days with work, the last one first; the written ones stay however old.
    var days: [String] {
        let hidden = AppStore.shared.isHidden
        let worked = Journal.shared.days.filter { !$0.only { !hidden($0) }.sessions.isEmpty }.map(\.day)
        return Set(worked + notes.values.filter { $0.isWhole && $0.projects.contains { !hidden($0.path) } }.map(\.day)).sorted(by: >)
    }

    // MARK: Reading

    /// Looks for what was asked that day, in every project: first on this Mac, then on your servers and in the cloud.
    func look(_ day: String, then: (@MainActor ([DailyWork]) -> Void)? = nil) {
        let store = AppStore.shared, scanner = store.scanner, remotes = Array(store.remotes.values)
        let d = Journal.shared.days.first { $0.day == day }, projects = store.projects.map(\.path), use = store.lastUse, recents = store.useCursorRecents
        reading[day, default: 0] += 1
        Task {
            var pieces = await Task.detached(priority: .userInitiated) { DailySources.cursor(day, projects: projects) }.value
            let skip = Set(pieces.map(\.id) + remotes.map(\.id))
            for p in d?.projects ?? [] {
                let used = d!.sessions.filter { $0.project == p.id && !skip.contains($0.id) }
                guard !used.isEmpty else { continue }
                let list = await withCheckedContinuation { c in scanner.queue.async { c.resume(returning: scanner.sessions(for: p.id)) } }
                let known = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                for s in used {
                    let scanned = known[s.id], title = scanned.map { store.title(of: $0) } ?? Journal.shared.titles[s.id] ?? store.scannedTitle(s.id)
                    let turns = await Task.detached(priority: .userInitiated) { Self.turns(s, scanned, day) }.value
                    pieces.append(DailyPiece(project: p.id, id: s.id, kind: scanned?.kind ?? s.kind, title: title, turns: turns))
                }
            }
            let bounds = DailySources.bounds(day), today = day == UsageScan.day(Date())
            // Something to show while the others answer. With nothing new, what was there stays.
            if self.found[day] == nil { self.found[day] = Self.join(pieces, d) }

            let mine = pieces
            let hosts = Dictionary(grouping: remotes.filter { !$0.isCloud && $0.kind != .local }, by: \.host) // what a local model is told doesn't go to Claude
            async let cloud = Task.detached(priority: .userInitiated) { () -> [DailyPiece]? in
                DailySources.cloud(day, mine: remotes.filter { $0.isCloud && $0.kind == .cursor },
                                   folders: projects + mine.map(\.project) + ProjectHistory.load(open: projects, lastUse: use, cursorRecents: recents).recent.map(\.path))
            }.value
            let servers = await withTaskGroup(of: (String, (pieces: [DailyPiece], isOld: Bool)?).self) { g in
                for (h, list) in hosts { g.addTask { (h, DailySources.server(h, day, list)) } }
                return await g.reduce(into: [:]) { $0[$1.0] = $1.1 }
            }
            var silent: [String] = []
            for (h, list) in hosts.sorted(by: { $0.key < $1.key }) {
                pieces += servers[h]?.pieces ?? []
                // Without a session used since then, there is nothing to miss.
                if servers[h]?.isOld != false, let b = bounds, today || list.contains(where: { $0.modified >= b.from }) { silent.append(h) }
            }
            if let c = await cloud { pieces += c } else { silent.append(tr("Cursor’s cloud")) }
            // Claude's cloud can only be read on its page.
            pieces += remotes.filter { $0.isCloud && $0.kind == .claude && UsageScan.day($0.modified) == day }.map { .init(project: $0.project, id: $0.id, kind: .claude, title: $0.title, place: tr("Cloud"), turns: nil) }
            let out = Self.join(pieces, d)
            self.found[day] = out
            self.silent[day] = silent
            self.reading[day] = self.reading[day].flatMap { $0 > 1 ? $0 - 1 : nil }
            then?(out)
        }
    }

    /// By project: first those with more time that day, then the rest.
    static func join(_ pieces: [DailyPiece], _ d: DaySummary?) -> [DailyWork] {
        var out = (d?.projects ?? []).map { DailyWork(project: $0.id, seconds: $0.seconds) }, had = Set<String>()
        for p in pieces {
            // A conversation taken to another place, or a fork, starts with a copy of the messages.
            let new = p.turns?.map { DailyTurn(session: p.id, kind: p.kind, turn: $0) }.filter { t in had.insert(t.turn.date.map { "\($0.timeIntervalSince1970) " + t.turn.asked.prefix(200) } ?? t.key).inserted }
            if new?.isEmpty == true || new == nil && p.title == nil { continue }
            let i = out.firstIndex { normPath($0.project) == normPath(p.project) } ?? out.endIndex
            if i == out.endIndex { out.append(DailyWork(project: p.project)) }
            if let new { out[i].sessions.append(.init(id: p.id, title: p.title ?? shortTitle(new[0].turn.asked), place: p.place, owner: p.owner, turns: new)) }
            else { out[i].unread.append([p.title!, p.place].compactMap { $0 }.joined(separator: " · ")) }
        }
        for i in out.indices { out[i].sessions.sort { ($0.turns[0].turn.date ?? .distantFuture) < ($1.turns[0].turn.date ?? .distantFuture) } }
        return out.filter { !$0.sessions.isEmpty || !$0.unread.isEmpty }
    }

    /// nil: it can't be known what was said that day.
    nonisolated private static func turns(_ s: DaySummary.Session, _ scanned: ScannedSession?, _ day: String) -> [SessionTurn]? {
        let fm = FileManager.default
        var file = scanned?.file
        if file == nil, s.kind == .claude {
            // In a folder inside the project.
            file = (try? fm.contentsOfDirectory(at: Paths.projects, includingPropertiesForKeys: nil))?.map { $0.appendingPathComponent(s.id + ".jsonl") }.first { fm.fileExists(atPath: $0.path) }
        }
        guard let file else { return nil }
        let a = try? fm.attributesOfItem(atPath: file.path)
        return autoreleasepool {
            DailyWriter.only(day, TurnReader.read(scanned?.kind ?? s.kind, file), born: a?[.creationDate] as? Date, modified: scanned?.modified ?? a?[.modificationDate] as? Date ?? .distantPast)?
                .map { t in var t = t; t.said = t.said.suffix(1); return t }
        }
    }

    /// Those in sight, with something to sum up.
    func shown(_ day: String) -> [DailyWork]? { found[day]?.filter { !AppStore.shared.isHidden($0.project) } }

    /// Requests that the summary doesn't tell yet.
    func new(_ day: String) -> Int {
        guard let w = shown(day) else { return 0 }
        return notes[day]?.missing(w).count ?? w.flatMap(\.turns).count
    }

    // MARK: Writing

    func write(_ day: String) {
        guard work == nil else { return }
        turn += 1
        let turn = turn, store = AppStore.shared
        problems[day] = nil
        work = Work(day: day, since: Date())
        look(day) { all in
            guard self.turn == turn else { return }
            // What is being answered now is for the next time.
            let list = all.filter { !store.isHidden($0.project) }.compactMap { w -> DailyWork? in
                var w = w
                w.sessions = w.sessions.compactMap { s in
                    var s = s
                    let busy: Bool = { switch store.state(of: s.owner ?? s.id) { case .working, .elsewhere(_, busy: true): true; default: false } }()
                    if busy, day == UsageScan.day(Date()) { s.turns.removeLast() }
                    return s.turns.isEmpty ? nil : s
                }
                return w.sessions.isEmpty ? nil : w
            }
            let turns = list.flatMap(\.turns)
            guard !turns.isEmpty else { self.end(day, tr("There are no finished answers that day yet.")); return }
            var note = self.notes[day] ?? DailyNote(day: day)
            // What the sessions' own summaries tell already.
            for t in note.missing(list) {
                SessionNotes.shared.look(t.session)
                if let r = SessionNotes.shared.notes[t.session]?.request(t.turn.key), r.size == t.turn.size { note.requests[t.key] = r }
            }
            self.notes[day] = note
            let missing = Set(note.missing(list).map(\.key))
            var left = list.flatMap { w in Self.batches(w.turns.filter { missing.contains($0.key) }) }
            self.work?.total = left.count + 1
            let language = "\n\nWrite everything in " + NoteWriter.language(turns.map(\.turn)) + "."
            var running = 0
            @MainActor func more() {
                guard self.turn == turn else { return }
                if left.isEmpty, running == 0 { self.finish(day, list, language, turn); return }
                while running < 5, !left.isEmpty {
                    let some = left.removeFirst()
                    running += 1
                    self.ask(NoteWriter.requests, NoteWriter.question(some.map(\.turn)) + language, turn) { text, error in
                        running -= 1
                        guard error == nil, let read = NoteWriter.read(text, for: some.map(\.turn)) else { self.fail(day, error); return }
                        var n = self.notes[day] ?? note
                        let by = Dictionary(read.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
                        for t in some { if let r = by[t.turn.key] { n.requests[t.key] = r } }
                        self.keep(n) // stopped halfway, this isn't asked again
                        self.work?.done += 1
                        more()
                    }
                }
            }
            more()
        }
    }

    /// One session after another, in groups that fit in one question.
    private static func batches(_ turns: [DailyTurn]) -> [[DailyTurn]] {
        var rest = turns[...]
        return NoteWriter.batches(turns.map(\.turn)).map { b in defer { rest = rest.dropFirst(b.count) }; return Array(rest.prefix(b.count)) }
    }

    private func finish(_ day: String, _ list: [DailyWork], _ language: String, _ turn: Int, again: Bool = false) {
        guard let note = notes[day] else { end(day, nil); return }
        ask(DailyWriter.whole, DailyWriter.question(note, list, name: ProjectNames.shown) + language, turn) { text, error in
            guard error == nil, var n = DailyWriter.read(text, into: note, list, name: ProjectNames.shown) else {
                if error == nil, !again { self.finish(day, list, language, turn, again: true) } else { self.fail(day, error) }
                return
            }
            // Those hidden now keep what was written of them.
            n.projects += note.projects.filter { AppStore.shared.isHidden($0.path) }
            n.updated = Date()
            self.keep(n); self.end(day, nil)
        }
    }

    func stop() {
        turn += 1
        processes.values.forEach { $0.terminate() }
        processes = [:]; work = nil
    }
    private func fail(_ day: String, _ error: String?) { stop(); problems[day] = error ?? tr("The answer could not be read. Try again.") }
    private func end(_ day: String, _ problem: String?) { problems[day] = problem; turn += 1; work = nil }

    private func keep(_ n: DailyNote) {
        notes[n.day] = n
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let d = try? JSONEncoder().encode(n) { try? d.write(to: Self.folder.appendingPathComponent(n.day + ".json"), options: .atomic) }
    }

    /// If you want it so: the last day with work before today. It looks again every few hours, for the answers that ended later
    /// and the servers that didn't answer, until nothing is missing.
    func tick(now: Date = Date()) {
        let today = UsageScan.day(now), part = "\(today) \(Calendar.current.component(.hour, from: now) / 3)"
        guard byItself, tried != today, tried != part, work == nil, Journal.shared.progress == nil else { return }
        tried = part
        Journal.shared.load {
            guard let day = self.days.first(where: { $0 < today }) else { return }
            self.look(day) { _ in
                if self.new(day) > 0 { self.write(day) } else if self.silent[day]?.isEmpty != false { self.tried = today }
            }
        }
    }

    private func ask(_ system: String, _ text: String, _ turn: Int, _ done: @escaping @MainActor (String, String?) -> Void) {
        let claude = AppStore.shared.claudeProgram
        guard !claude.isEmpty else { done("", tr("Claude Code isn't installed on this Mac.")); return }
        asked += 1
        let n = asked
        HeadlessAgent.run(FlowStep(name: "", agent: .claude, model: "sonnet"), prompt: text, cwd: NSTemporaryDirectory(), claude: claude, only: system) { p in
            DispatchQueue.main.async { MainActor.assumeIsolated { if self.turn == turn { self.processes[n] = p } else { p.terminate() } } }
        } done: { a in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.processes[n] = nil
                if self.turn == turn { done(a.text, a.error) }
            } }
        }
    }
}
