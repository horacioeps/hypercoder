import Foundation

/// Plan limits (5 h and 7 days) that Claude Code passes to the status line; a status line
/// script (~/.claude/tablero-ia/statusline.sh) can keep a copy in limits.json.
struct PlanLimits: Equatable {
    var fivePct: Double?, fiveReset: Date?
    var sevenPct: Double?, sevenReset: Date?
    var at: Date

    static func load() -> PlanLimits? {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/tablero-ia/limits.json")
        guard let d = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let rl = o["rate_limits"] as? [String: Any] else { return nil }
        func pct(_ k: String) -> Double? { ((rl[k] as? [String: Any])?["used_percentage"] as? NSNumber)?.doubleValue }
        func reset(_ k: String) -> Date? {
            ((rl[k] as? [String: Any])?["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        }
        let at = (o["at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } ?? Date()
        return PlanLimits(fivePct: pct("five_hour"), fiveReset: reset("five_hour"),
                          sevenPct: pct("seven_day"), sevenReset: reset("seven_day"), at: at)
    }
}

/// Context percentage Claude Code gave the status line for a session (if any).
func statusContextPercent(_ sessionId: String) -> (pct: Double, model: String?, at: Date)? {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/tablero-ia/status/\(sessionId).json")
    guard let d = try? Data(contentsOf: url),
          let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
          let ctx = (o["ctx"] as? NSNumber)?.doubleValue else { return nil }
    let at = (o["at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } ?? .distantPast
    return (ctx, o["model"] as? String, at)
}

/// Tokens of a session: current context size and total usage.
struct TokenUsage: Equatable {
    var context: Int = 0        // input of Claude's last message (= current context)
    var total: Int = 0          // everything processed (input + cache + output)
    var output: Int = 0         // what Claude wrote
    var messages = 0
    var window = 0              // size of the context, when the agent says it (Codex)
}

/// One of Codex's plan limits: its length, how much is used and when it starts again.
struct CodexLimit: Equatable, Identifiable {
    let minutes: Int
    var percent: Double
    var reset: Date?
    var id: Int { minutes }

    var name: String {
        switch minutes {
        case 300: return tr("5 horas")
        case 10_080: return tr("Semana")
        default: return minutes % 1440 == 0 ? "\(minutes / 1440) d" : "\(minutes / 60) h"
        }
    }

    /// Once its time is up the limit starts again from zero, though Codex hasn't written it yet.
    func current(_ now: Date = Date()) -> CodexLimit {
        guard let reset, reset <= now else { return self }
        return CodexLimit(minutes: minutes, percent: 0, reset: nil)
    }
}

/// What Codex has used today in all its sessions, and its plan limits as of its last answer.
struct CodexUsage: Equatable {
    var today = TokenUsage()
    var limits: [CodexLimit] = []
    var at: Date?
}

/// Reads the counts Codex writes in its session files after each answer (`token_count`), only what's new each time.
final class CodexCounter: @unchecked Sendable {
    static let shared = CodexCounter()
    private let lock = NSLock()
    private struct FileState {
        var offset = 0, lastTotal = -1, day = ""
        var usage = TokenUsage(), today = TokenUsage()
        var limits: [CodexLimit] = [], at: Date?
    }
    private var files: [String: FileState] = [:]
    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()

    func session(_ url: URL) -> TokenUsage { lock.lock(); defer { lock.unlock() }; return update(url, now: Date()).usage }

    /// Only opens files changed in the last week, the longest a limit lasts.
    func overview(now: Date = Date()) -> CodexUsage {
        lock.lock(); defer { lock.unlock() }
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let e = FileManager.default.enumerator(at: CodexSessions.root, includingPropertiesForKeys: keys) else { return CodexUsage() }
        var out = CodexUsage()
        for case let f as URL in e where f.pathExtension == "jsonl" {
            guard let m = try? f.resourceValues(forKeys: Set(keys)).contentModificationDate, now.timeIntervalSince(m) < 7 * 86_400 else { continue }
            let s = update(f, now: now)
            out.today.total += s.today.total; out.today.output += s.today.output; out.today.messages += s.today.messages
            if let at = s.at, at > out.at ?? .distantPast { out.at = at; out.limits = s.limits }
        }
        return out
    }

    private func update(_ url: URL, now: Date) -> FileState {
        let cal = Calendar.current, c = cal.dateComponents([.year, .month, .day], from: now), day = "\(c.year!)-\(c.month!)-\(c.day!)"
        var st = files[url.path] ?? FileState()
        if st.day != day { st.today = TokenUsage(); st.day = day }
        defer { files[url.path] = st }
        guard let h = try? FileHandle(forReadingFrom: url) else { return st }
        defer { try? h.close() }
        let size = Int((try? h.seekToEnd()) ?? 0)
        if size < st.offset { st = FileState(day: day) }
        guard size > st.offset, (try? h.seek(toOffset: UInt64(st.offset))) != nil, let data = try? h.readToEnd(),
              let end = data.lastIndex(of: 10) else { return st }
        let chunk = data[data.startIndex...end], marker = Data("\"token_count\"".utf8)
        var from = chunk.startIndex
        while let r = fastFirst(marker, in: chunk, from: from) {
            let start = chunk[chunk.startIndex..<r.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? chunk.startIndex
            let stop = chunk[r.upperBound...].firstIndex(of: 10) ?? chunk.endIndex
            from = stop
            guard stop - start < 100_000, let o = try? JSONSerialization.jsonObject(with: Data(chunk[start..<stop])) as? [String: Any],
                  let p = o["payload"] as? [String: Any], p["type"] as? String == "token_count" else { continue }
            let at = (o["timestamp"] as? String).flatMap(iso.date(from:))
            if let at, let l = p["rate_limits"] as? [String: Any] {
                let limits = ["primary", "secondary"].compactMap { k -> CodexLimit? in
                    guard let w = l[k] as? [String: Any], let m = (w["window_minutes"] as? NSNumber)?.intValue,
                          let pct = (w["used_percent"] as? NSNumber)?.doubleValue else { return nil }
                    return CodexLimit(minutes: m, percent: pct, reset: (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
                }
                if !limits.isEmpty { st.limits = limits; st.at = at }
            }
            guard let info = p["info"] as? [String: Any], let total = info["total_token_usage"] as? [String: Any],
                  let last = info["last_token_usage"] as? [String: Any] else { continue }
            func n(_ d: [String: Any], _ k: String) -> Int { (d[k] as? NSNumber)?.intValue ?? 0 }
            let sum = n(total, "total_tokens")
            // Codex writes the same count again when only the limits changed.
            guard sum != st.lastTotal else { continue }
            st.lastTotal = sum
            st.usage.context = n(last, "total_tokens")
            st.usage.window = n(info, "model_context_window")
            st.usage.total = sum
            st.usage.output = n(total, "output_tokens")
            st.usage.messages += 1
            if let at, cal.isDate(at, inSameDayAs: now) {
                st.today.total += n(last, "total_tokens")
                st.today.output += n(last, "output_tokens")
                st.today.messages += 1
            }
        }
        st.offset += chunk.count
        return st
    }
}

/// Counts tokens in the .jsonl files without rereading them whole (continues where it left off).
final class TokenCounter: @unchecked Sendable {
    static let shared = TokenCounter()
    private let lock = NSLock()
    private struct FileState { var offset = 0; var seen = Set<String>(); var usage = TokenUsage(); var today = TokenUsage(); var day = "" }
    private var files: [String: FileState] = [:]

    private static let dayFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()

    /// Reads what's new in a file and returns (session, today only).
    @discardableResult
    func update(_ url: URL) -> (session: TokenUsage, today: TokenUsage) {
        lock.lock(); defer { lock.unlock() }
        let key = url.path
        var st = files[key] ?? FileState()
        let today = Self.dayFmt.string(from: Date())
        if st.day != today { st.today = TokenUsage(); st.day = today; if st.offset > 0 { st = FileState(day: today) } }
        guard let h = try? FileHandle(forReadingFrom: url) else { return (st.usage, st.today) }
        defer { try? h.close() }
        let size = Int((try? h.seekToEnd()) ?? 0)
        if size < st.offset { st = FileState(day: today) }
        guard size > st.offset else { files[key] = st; return (st.usage, st.today) }
        try? h.seek(toOffset: UInt64(st.offset))
        guard let data = try? h.readToEnd() else { return (st.usage, st.today) }
        // Whole lines only; a half-written line is read next time.
        guard let lastNL = data.lastIndex(of: 10) else { files[key] = st; return (st.usage, st.today) }
        let chunk = data[data.startIndex...lastNL]
        let marker = Data("\"usage\":{".utf8)
        var from = chunk.startIndex
        while let r = fastFirst(marker, in: chunk, from: from) {
            let lineStart = chunk[chunk.startIndex..<r.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? chunk.startIndex
            let lineEnd = chunk[r.upperBound...].firstIndex(of: 10) ?? chunk.endIndex
            from = lineEnd
            let line = chunk[lineStart..<lineEnd]
            guard line.count < 2_000_000,
                  let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  o["type"] as? String == "assistant", (o["isSidechain"] as? Bool) != true,
                  let msg = o["message"] as? [String: Any], let u = msg["usage"] as? [String: Any] else { continue }
            let id = msg["id"] as? String ?? UUID().uuidString
            guard !st.seen.contains(id) else { continue }
            st.seen.insert(id)
            func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
            let input = n("input_tokens") + n("cache_read_input_tokens") + n("cache_creation_input_tokens")
            let out = n("output_tokens")
            st.usage.context = input
            st.usage.total += input + out
            st.usage.output += out
            st.usage.messages += 1
            if let t = o["timestamp"] as? String, let d = Self.iso.date(from: t), Self.dayFmt.string(from: d) == today {
                st.today.total += input + out
                st.today.output += out
                st.today.messages += 1
            }
        }
        st.offset += chunk.count
        files[key] = st
        return (st.usage, st.today)
    }

    /// Today's tokens across all sessions (only looks at files touched today).
    func today() -> TokenUsage {
        let fm = FileManager.default
        let start = Calendar.current.startOfDay(for: Date())
        var sum = TokenUsage()
        guard let dirs = try? fm.contentsOfDirectory(at: Paths.projects, includingPropertiesForKeys: nil) else { return sum }
        for dir in dirs {
            guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            for f in files where f.pathExtension == "jsonl" {
                guard let m = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, m >= start else { continue }
                let t = update(f).today
                sum.total += t.total; sum.output += t.output; sum.messages += t.messages
            }
        }
        return sum
    }
}

/// Git status of the project.
struct GitStatus: Equatable {
    var branch = ""
    var upstream: String?
    var ahead = 0, behind = 0
    var changes = 0
    var lastCommit = ""
    var isRepo = true

    static func read(_ path: String) -> GitStatus {
        func git(_ args: [String]) -> (String, Int32) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = ["-C", path] + args
            let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return ("", 1) }
            let d = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (String(decoding: d, as: UTF8.self), p.terminationStatus)
        }
        let (st, code) = git(["status", "-sb", "--porcelain=v1"])
        guard code == 0 else { return GitStatus(isRepo: false) }
        var g = GitStatus()
        let lines = st.split(separator: "\n", omittingEmptySubsequences: true)
        if let head = lines.first, head.hasPrefix("## ") {
            var h = String(head.dropFirst(3))
            if let br = h.range(of: " [") {
                let extra = h[br.upperBound...].dropLast()
                for part in extra.split(separator: ",") {
                    let t = part.trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix("ahead ") { g.ahead = Int(t.dropFirst(6)) ?? 0 }
                    if t.hasPrefix("behind ") { g.behind = Int(t.dropFirst(7)) ?? 0 }
                }
                h = String(h[..<br.lowerBound])
            }
            let parts = h.components(separatedBy: "...")
            g.branch = parts[0].replacingOccurrences(of: "No commits yet on ", with: "")
            g.upstream = parts.count > 1 ? parts[1] : nil
        }
        g.changes = max(0, lines.count - 1)
        g.lastCommit = git(["log", "-1", "--format=%cr"]).0.trimmingCharacters(in: .whitespacesAndNewlines)
        return g
    }
}

func formatTokens(_ n: Int) -> String {
    switch n {
    case ..<1000: return "\(n)"
    case ..<1_000_000: return String(format: "%.0f k", Double(n) / 1000)
    default: return String(format: "%.1f M", Double(n) / 1_000_000).replacingOccurrences(of: ".", with: ",")
    }
}
