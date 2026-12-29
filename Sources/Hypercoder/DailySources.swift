import Foundation

// What was asked in a day where «Your days» doesn't count: Cursor's sessions, the ones on your servers and Cursor's cloud.
// Nothing is changed there. What a server or the cloud gave is kept for a month, so a day that is over is asked only once.

/// A session with what was asked in it that day.
struct DailyPiece {
    let project: String, id: String, kind: AgentKind
    var title: String?
    /// The server, or «Cloud»; nil on this Mac.
    var place: String?
    /// The session it is in the list, when its conversation has another name.
    var owner: String?
    /// nil: it can't be known what was said that day.
    var turns: [SessionTurn]?
}

enum DailySources {
    static var cache: URL {
        (DebugSnapshot.isOn ? FileManager.default.temporaryDirectory.appendingPathComponent("hypercoder-daily") : Paths.home.appendingPathComponent("Library/Caches/Hypercoder")).appendingPathComponent("away")
    }

    /// From the first moment of a day to the first of the next.
    static func bounds(_ day: String) -> (from: Date, to: Date)? {
        let n = day.split(separator: "-").compactMap { Int($0) }
        guard n.count == 3, let a = Calendar.current.date(from: DateComponents(year: n[0], month: n[1], day: n[2])), let b = Calendar.current.date(byAdding: .day, value: 1, to: a) else { return nil }
        return (a, b)
    }

    private static func cached(_ name: String) -> (data: Data, at: Date)? {
        let f = cache.appendingPathComponent(name)
        guard let d = try? Data(contentsOf: f), let at = (try? FileManager.default.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date else { return nil }
        return (d, at)
    }
    private static func keep(_ d: Data, _ name: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: cache, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? d.write(to: cache.appendingPathComponent(name), options: .atomic)
        for f in (try? fm.contentsOfDirectory(at: cache, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            if let m = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, m < Date().addingTimeInterval(-30 * 86400) { try? fm.removeItem(at: f) }
        }
    }

    // MARK: Cursor, on this Mac

    static func cursor(_ day: String, projects: [String]) -> [DailyPiece] {
        guard let b = bounds(day) else { return [] }
        return FlowSessions.visible(CursorCLISessions.sessions(for: Paths.home.path)).compactMap { s in
            let a = try? FileManager.default.attributesOfItem(atPath: s.file.path), last = max(s.modified, a?[.modificationDate] as? Date ?? .distantPast)
            guard last >= b.from, let p = Journal.place(s.cwd, in: projects) else { return nil }
            let born = a?[.creationDate] as? Date
            if let born, born >= b.to { return nil }
            return DailyPiece(project: p, id: s.id, kind: .cursor, title: s.customTitle ?? s.firstPrompt,
                              turns: DailyWriter.only(day, TurnReader.read(.cursor, s.file), born: born, modified: last))
        }
    }

    // MARK: Servers

    /// Arguments: the two UTC dates that cover the day, and then id, agent and folder of each session. Prints each conversation
    /// of those folders, only what was said those days, after a line hc-day|id|agent|name|bytes; and hc-end when it is all.
    static let script = #"""
    a=$1 b=$2; shift 2
    t=$(mktemp) || exit 3
    trap 'rm -f "$t"' EXIT
    give() { [ -s "$t" ] && printf '\nhc-day|%s|%s|%s|%s\n' "$id" "$kind" "${f##*/}" "$(($(wc -c < "$t")))" && cat "$t"; }
    while [ $# -ge 3 ]; do
      id=$1 kind=$2 dir=$3; shift 3
      here=$(cd -P "$HOME/$dir" 2>/dev/null && pwd)
      if [ "$kind" = claude ]; then
        # After /clear it goes on in another file of the same folder.
        slug=$(printf %s "$here" | LC_ALL=C.UTF-8 sed 's/[^A-Za-z0-9]/-/g')
        { [ -n "$here" ] && find "$HOME/.claude/projects/$slug" -maxdepth 1 -name '*.jsonl'; ls "$HOME"/.claude/projects/*/"$id.jsonl"; } 2>/dev/null | sort -u | while IFS= read -r f; do
          grep -aE "\"timestamp\":\"($a|$b)" "$f" | grep -aE '"type":"(user|text)"|queued_command' | grep -av '"type":"tool_result"' > "$t"
          give
        done
      elif [ -z "$here" ]; then :
      elif [ "$kind" = codex ]; then
        find "$HOME/.codex/sessions" -name 'rollout-*.jsonl' -newermt "$a" 2>/dev/null | while IFS= read -r f; do
          head -n 1 "$f" | grep -qF "\"cwd\":\"$here\"" || continue
          grep -aE "\"timestamp\":\"($a|$b)" "$f" | grep -aE '"role":"(user|assistant)"' > "$t"
          give
        done
      else
        for m in "$HOME"/.grok/agent-host/sessions/*/meta.json; do
          grep -qF "\"$here\"" "$m" 2>/dev/null || continue
          n=${m%/meta.json}; n=${n##*/}
          for f in "$HOME"/.grok/agent-host/projects/*/agent-transcripts/"$n/$n.jsonl"; do
            [ -f "$f" ] || continue
            grep -avE '"role": ?"tool"' "$f" > "$t"
            give
          done
        done
      fi
    done
    printf '\nhc-end\n'
    """#

    static func arguments(_ day: String, _ list: [RemoteSession]) -> [String]? {
        guard let b = bounds(day) else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return [f.string(from: b.from), f.string(from: b.to.addingTimeInterval(-1))] + list.sorted { $0.id < $1.id }.flatMap { [$0.id, $0.kind.rawValue, $0.dir] }
    }

    /// Each conversation once, though two sessions share a folder. nil: the answer was cut.
    static func parse(_ d: Data) -> [(id: String, kind: AgentKind, name: String, data: Data)]? {
        var out: [(id: String, kind: AgentKind, name: String, data: Data)] = [], at = d.startIndex
        let mark = Data("\nhc-day|".utf8), end = Data("\nhc-end\n".utf8)
        while let r = d.range(of: mark, in: at..<d.endIndex) {
            guard let e = d[r.upperBound...].firstIndex(of: 10) else { return nil }
            let f = String(decoding: d[r.upperBound..<e], as: UTF8.self).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 4, let kind = AgentKind(rawValue: f[1]), let n = Int(f[3]), n >= 0, n <= d.distance(from: e, to: d.endIndex) - 1 else { return nil }
            let from = d.index(after: e), to = d.index(from, offsetBy: n)
            if let i = out.firstIndex(where: { $0.name == f[2] }) {
                // It belongs to the session with its same name.
                if f[2].contains(f[0]) { out[i] = (f[0], kind, f[2], Data(d[from..<to])) }
            } else { out.append((f[0], kind, f[2], Data(d[from..<to]))) }
            at = to
        }
        return d.range(of: end, in: at..<d.endIndex) == nil ? nil : out
    }

    /// nil: the server doesn't answer, and it wasn't asked before. `isOld`: it doesn't, and this is from the last time.
    static func server(_ host: String, _ day: String, _ list: [RemoteSession]) -> (pieces: [DailyPiece], isOld: Bool)? {
        guard let b = bounds(day), let words = arguments(day, list) else { return nil }
        let name = "\(day) \(host).txt", had = cached(name)
        var data = had?.data, isOld = false
        // The clock there may be a little behind.
        if had == nil || had!.at < b.to.addingTimeInterval(600) {
            let new = ServerFiles.ssh(host, "bash -l -s -- " + words.map(Remote.quote).joined(separator: " "), Data(script.utf8))
            if let new, parse(new) != nil { data = new; keep(new, name) } else { isOld = true }
        }
        guard let data, let found = parse(data) else { return nil }
        let by = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return (found.compactMap { c in
            guard let r = by[c.id] else { return nil }
            let turns = read(c.kind, c.data)
            return DailyPiece(project: r.project, id: (c.name as NSString).deletingPathExtension, kind: c.kind, title: r.title, place: host, owner: r.id,
                              turns: DailyWriter.only(day, turns, born: nil, modified: .distantFuture))
        }, isOld)
    }

    /// The last thing that session said today, or yesterday if today it has said nothing.
    static func lastAnswer(_ r: RemoteSession) -> String? {
        for back in [0.0, 86_400] {
            guard let words = arguments(UsageScan.day(Date().addingTimeInterval(-back)), [r]),
                  let d = ServerFiles.ssh(r.host, "bash -l -s -- " + words.map(Remote.quote).joined(separator: " "), Data(script.utf8)), let found = parse(d) else { return nil }
            if let t = found.flatMap({ read($0.kind, $0.data) }).last(where: { !$0.said.isEmpty }) { return t.said.last }
        }
        return nil
    }

    static func read(_ kind: AgentKind, _ d: Data) -> [SessionTurn] {
        if kind == .claude { return TurnReader.claude(d) }
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("hc-day-\(UUID().uuidString).jsonl")
        guard (try? d.write(to: f)) != nil else { return [] }
        defer { try? FileManager.default.removeItem(at: f) }
        return TurnReader.read(kind, f)
    }

    // MARK: Cursor's cloud

    struct CloudAgent: Equatable {
        let id: String, name: String, repo: String, created: Date, updated: Date
    }

    /// A JSON object in each line.
    static func agents(_ d: Data) -> [CloudAgent] {
        d.split(separator: 10).compactMap { l in
            guard let o = (try? JSONSerialization.jsonObject(with: l)) as? [String: Any], let id = o["bcId"] as? String,
                  id.range(of: "^bc-[a-z0-9-]+$", options: .regularExpression) != nil, let c = (o["createdAtMs"] as? NSNumber)?.doubleValue else { return nil }
            return CloudAgent(id: id, name: o["name"] as? String ?? "", repo: repository(o["repoUrl"] as? String ?? ""), created: Date(timeIntervalSince1970: c / 1000),
                              updated: Date(timeIntervalSince1970: ((o["updatedAtMs"] as? NSNumber)?.doubleValue ?? c) / 1000))
        }
    }

    /// «owner/name», however its address is written.
    static func repository(_ address: String) -> String {
        let p = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().split { $0 == "/" || $0 == ":" }.suffix(2).joined(separator: "/")
        return p.hasSuffix(".git") ? String(p.dropLast(4)) : p
    }

    /// The repository of a folder of this Mac.
    static func origin(_ folder: String) -> String? {
        guard let t = try? String(contentsOfFile: folder + "/.git/config", encoding: .utf8), let r = t.range(of: "[remote \"origin\"]") else { return nil }
        for l in t[r.upperBound...].split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if l.hasPrefix("[") { return nil }
            if l.hasPrefix("url"), let e = l.firstIndex(of: "=") { return repository(String(l[l.index(after: e)...])) }
        }
        return nil
    }

    /// It isn't waited for more than a while: what is on this Mac doesn't depend on it.
    private static func program(_ words: String) -> Data? {
        ServerFiles.program("/bin/sh", ["-c", "command -v cursor-agent >/dev/null || exit 9; exec perl -e 'alarm 45; exec @ARGV' cursor-agent cloud " + words + " 2>/dev/null"])
    }

    /// nil: Cursor's program is here but gives no list. `folders`: where a project of that repository may be.
    static func cloud(_ day: String, mine: [RemoteSession], folders: [String]) -> [DailyPiece]? {
        guard let b = bounds(day) else { return [] }
        guard ServerFiles.program("/bin/sh", ["-c", "command -v cursor-agent"]) != nil else { return [] }
        let name = "\(day) cloud.txt", had = cached(name)
        var list = had?.data
        if had == nil || had!.at < b.to.addingTimeInterval(600) {
            guard let new = program("list --format json -n 100") else { return nil }
            keep(new, name); list = new
        }
        let some = agents(list ?? Data()).filter { $0.created < b.to && $0.updated >= b.from }
        guard !some.isEmpty else { return [] }
        let known = Dictionary(folders.compactMap { f in origin(f).map { ($0, f) } }, uniquingKeysWith: { a, _ in a })
        let own = Dictionary(mine.compactMap { r in r.url.map { (Cloud.sessionId($0), r) } }, uniquingKeysWith: { a, _ in a })
        // They can be long: four at a time.
        final class Box: @unchecked Sendable { var out: [DailyPiece?]; let lock = NSLock(); init(_ n: Int) { out = Array(repeating: nil, count: n) } }
        let box = Box(some.count), lanes = min(4, some.count)
        @Sendable func piece(_ a: CloudAgent) -> DailyPiece {
            let file = "\(a.id) \(Int(a.updated.timeIntervalSince1970)).jsonl"
            var talk = cached(file)?.data
            if talk == nil, let t = program("transcript \(a.id) --stdout"), !t.isEmpty {
                // What its tools gave is most of it.
                talk = Data(t.split(separator: 10).filter { l in !["{\"role\":\"tool\"", "{\"role\": \"tool\""].contains { l.starts(with: Data($0.utf8)) } }.joined(separator: [10]))
                keep(talk!, file)
            }
            var turns = talk.flatMap { DailyWriter.only(day, read(.cursor, $0), born: a.created, modified: a.updated) }
            // One left open for weeks is named only the days that are sure: the first and the last.
            if turns == nil, day != UsageScan.day(a.created), day != UsageScan.day(a.updated) { turns = [] }
            return DailyPiece(project: own[a.id]?.project ?? known[a.repo] ?? (a.repo.isEmpty ? tr("Cloud") : "github.com/" + a.repo), id: a.id, kind: .cursor, title: own[a.id]?.title ?? a.name.nonEmpty,
                              place: tr("Cloud"), owner: own[a.id]?.id, turns: turns)
        }
        DispatchQueue.concurrentPerform(iterations: lanes) { lane in
            for i in stride(from: lane, to: some.count, by: lanes) { let p = piece(some[i]); box.lock.withLock { box.out[i] = p } }
        }
        return box.out.compactMap { $0 }
    }
}
