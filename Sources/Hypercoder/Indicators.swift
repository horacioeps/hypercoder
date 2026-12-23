import Foundation

/// Límites del plan (5 h y 7 días) que Claude Code pasa a la barra de estado; el script de
/// Tablero IA (~/.claude/tablero-ia/statusline.sh) deja una copia en limits.json.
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

/// Porcentaje de contexto que Claude Code dio a la barra de estado para una sesión (si la tiene).
func statusContextPercent(_ sessionId: String) -> (pct: Double, model: String?, at: Date)? {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/tablero-ia/status/\(sessionId).json")
    guard let d = try? Data(contentsOf: url),
          let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
          let ctx = (o["ctx"] as? NSNumber)?.doubleValue else { return nil }
    let at = (o["at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } ?? .distantPast
    return (ctx, o["model"] as? String, at)
}

/// Tokens de una sesión: lo que ocupa ahora el contexto y lo gastado en total.
struct TokenUsage: Equatable {
    var context: Int = 0        // entrada del último mensaje de Claude (= contexto actual)
    var total: Int = 0          // todo lo procesado (entrada + caché + salida)
    var output: Int = 0         // lo que ha escrito Claude
    var messages = 0
}

/// Cuenta tokens en los .jsonl sin leerlos enteros cada vez (sigue por donde se quedó).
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

    /// Lee lo nuevo de un fichero y devuelve (sesión, solo hoy).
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
        // Solo líneas completas; lo que quede a medias se lee la próxima vez.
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

    /// Tokens de hoy en todas las sesiones (solo mira los ficheros tocados hoy).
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

/// Estado git del proyecto.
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
