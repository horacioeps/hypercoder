import Foundation
import SQLite3

/// Which program a session belongs to.
enum AgentKind: String, Codable {
    case claude, codex, cursor
    /// A model of one of your servers, without any of the others (`LocalAgent`).
    case local

    var label: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .cursor: return "Cursor CLI"
        case .local: return "Local"
        }
    }

    /// Program and arguments to resume a session in the terminal.
    func resumeCommand(id: String) -> (program: String, args: [String]) {
        switch self {
        case .claude: return ("claude", ["--resume", id])
        case .codex: return ("codex", ["resume", id])
        case .cursor: return ("cursor-agent", ["--resume", id])
        case .local: return ("", []) // only on servers
        }
    }
}

// MARK: - Codex (~/.codex/sessions/YYYY/MM/DD/rollout-…-<id>.jsonl)

enum CodexSessions {
    static var root: URL { Paths.home.appendingPathComponent(".codex/sessions") }
    static var index: URL { Paths.home.appendingPathComponent(".codex/session_index.jsonl") }

    private static let lock = NSLock()
    private static var cache: [String: (size: Int, id: String, cwd: String, last: Date, firstPrompt: String?)] = [:]

    /// Names Codex gives each conversation (the last one wins).
    static func names() -> [String: String] {
        guard let d = try? Data(contentsOf: index) else { return [:] }
        var out: [String: String] = [:]
        for line in d.split(separator: 10) {
            guard let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let id = o["id"] as? String, let n = o["thread_name"] as? String, !n.isEmpty else { continue }
            out[id] = n
        }
        return out
    }

    static func sessions(for project: String) -> [ScannedSession] {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return [] }
        let titles = names()
        var out: [ScannedSession] = []
        lock.lock(); defer { lock.unlock() }
        for case let f as URL in e where f.pathExtension == "jsonl" {
            guard let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = v.fileSize, let mtime = v.contentModificationDate else { continue }
            var info = cache[f.path]
            if info == nil || info!.size != size {
                guard let h = try? FileHandle(forReadingFrom: f) else { continue }
                let head = (try? h.read(upToCount: 65_536)) ?? Data()
                try? h.close()
                guard let firstLine = head.split(separator: 10).first,
                      let o = try? JSONSerialization.jsonObject(with: Data(firstLine)) as? [String: Any],
                      let p = o["payload"] as? [String: Any],
                      let id = (p["id"] as? String) ?? (p["session_id"] as? String),
                      let cwd = p["cwd"] as? String else { continue }
                let first = info?.firstPrompt ?? firstUserText(file: f)
                info = (size, id, cwd, mtime, first)
                cache[f.path] = info
            }
            guard let i = info, isInside(i.cwd, project) else { continue }
            out.append(ScannedSession(id: i.id, cwd: i.cwd, file: f, modified: i.last,
                                      customTitle: titles[i.id], aiTitle: nil, firstPrompt: i.firstPrompt,
                                      kind: .codex))
        }
        return out
    }

    private static func firstUserText(file: URL) -> String? {
        for m in preview(file: file, limit: 400) where m.kind == .user {
            return shortTitle(m.text)
        }
        return nil
    }

    /// Conversation: your messages, Codex's, and a summary of tool calls.
    static func preview(file: URL, limit: Int = 200) -> [PreviewMessage] {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return [] }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var msgs: [PreviewMessage] = []
        var n = 0
        var tools: [ToolUse] = []
        func flush() {
            guard !tools.isEmpty else { return }
            n += 1
            msgs.append(PreviewMessage(id: n, kind: .tools, text: ToolUse.label(tools), tools: tools))
            tools = []
        }
        for line in data.split(separator: 10) {
            guard let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  o["type"] as? String == "response_item", let p = o["payload"] as? [String: Any],
                  let type = p["type"] as? String else { continue }
            if type.hasSuffix("call") { tools.append(ToolUse(p["name"] as? String ?? type, input: p["arguments"] ?? p["input"] ?? p["action"])); continue }
            guard type == "message", let role = p["role"] as? String, role == "user" || role == "assistant",
                  let content = p["content"] as? [[String: Any]] else { continue }
            // An attached image comes wrapped in texts of its own: «<image name=…>» and «</image>».
            let images = content.contains { $0["type"] as? String == "input_image" }
            let text = content.compactMap { $0["text"] as? String }
                .filter { !images || !($0.hasPrefix("<image") || $0 == "</image>") }.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            // What Codex adds by itself at the start (instructions, environment) isn't yours.
            if role == "user", text.hasPrefix("<") || text.hasPrefix("# AGENTS.md") { continue }
            flush()
            n += 1
            msgs.append(PreviewMessage(id: n, kind: role == "user" ? .user : .assistant, text: String(text.prefix(20_000)), at: (o["timestamp"] as? String).flatMap(iso.date(from:))))
        }
        flush()
        return Array(msgs.suffix(limit))
    }
}

// MARK: - Cursor CLI (~/.cursor/chats/<hash>/<chatId>/{meta.json, store.db})

enum CursorCLISessions {
    static var root: URL { Paths.home.appendingPathComponent(".cursor/chats") }
    private static let lock = NSLock()
    private static var cache: [String: (mtime: Date, title: String?, first: String?)] = [:]

    static func sessions(for project: String) -> [ScannedSession] {
        let fm = FileManager.default
        var out = newSessions(for: project)
        let seen = Set(out.map(\.id))
        guard let hashes = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return out }
        for h in hashes {
            guard let chats = try? fm.contentsOfDirectory(at: h, includingPropertiesForKeys: nil) else { continue }
            for c in chats where !seen.contains(c.lastPathComponent) {
                let metaURL = c.appendingPathComponent("meta.json")
                guard let d = try? Data(contentsOf: metaURL),
                      let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      let cwd = o["cwd"] as? String, isInside(cwd, project),
                      (o["hasConversation"] as? Bool) != false else { continue }
                let updated = (o["updatedAtMs"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } ?? Date.distantPast
                let db = c.appendingPathComponent("store.db")
                let mtime = (try? metaURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                lock.lock()
                var entry = cache[c.path]
                lock.unlock()
                if entry == nil || entry!.mtime != mtime {
                    let name = chatMeta(db)?["name"] as? String
                    let title = name == "New Agent" ? nil : name
                    entry = (mtime, title, title == nil ? firstQuery(db) : nil)
                    lock.lock(); cache[c.path] = entry; lock.unlock()
                }
                out.append(ScannedSession(id: c.lastPathComponent, cwd: cwd, file: db, modified: updated,
                                          customTitle: entry!.title, aiTitle: nil, firstPrompt: entry!.first,
                                          kind: .cursor))
            }
        }
        return out
    }

    // Since December 2026 the CLI is Grok Build: ~/.grok/agent-host/sessions/<id>/meta.json, and the conversation
    // in ~/.grok/agent-host/projects/<folder>/agent-transcripts/<id>/<id>.jsonl.
    private static var newRoot: URL { Paths.home.appendingPathComponent(".grok/agent-host") }

    static func isNewFormat(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: newRoot.appendingPathComponent("sessions/\(id)/meta.json").path)
    }

    private static func newSessions(for project: String) -> [ScannedSession] {
        let fm = FileManager.default
        guard let ids = try? fm.contentsOfDirectory(atPath: newRoot.appendingPathComponent("sessions").path) else { return [] }
        var folders: [String]?
        return ids.compactMap { id in
            guard let d = try? Data(contentsOf: newRoot.appendingPathComponent("sessions/\(id)/meta.json")),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let title = o["title"] as? String,
                  let cwd = (o["workspacePaths"] as? [String])?.first, isInside(cwd, project) else { return nil }
            if folders == nil { folders = (try? fm.contentsOfDirectory(atPath: newRoot.appendingPathComponent("projects").path)) ?? [] }
            let files = folders!.lazy.map { newRoot.appendingPathComponent("projects/\($0)/agent-transcripts/\(id)/\(id).jsonl") }
            guard let file = files.first(where: { fm.fileExists(atPath: $0.path) }) else { return nil }
            let ms = (o["updatedAtMs"] as? NSNumber ?? o["createdAtMs"] as? NSNumber)?.doubleValue ?? 0
            return ScannedSession(id: id, cwd: cwd, file: file, modified: Date(timeIntervalSince1970: ms / 1000), customTitle: title, kind: .cursor)
        }
    }

    /// When a message was sent, which Cursor writes before it: «<timestamp>Monday, Dec 28, 2026, 7:33 PM (UTC+1)</timestamp>».
    static func sent(_ text: String) -> Date? {
        guard let m = text.prefix(4000).firstMatch(of: #/<timestamp>[^<,]*, *([A-Z][a-z]{2})[a-z]* (\d{1,2}), (\d{4}), (\d{1,2}):(\d{2}) ([AP])M(?: \(UTC(?:([+-])(\d{1,2})(?::?(\d{2}))?)?\))?/#),
              let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"].firstIndex(of: String(m.1)) else { return nil }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: (m.7 == "-" ? -60 : 60) * ((Int(m.8 ?? "0") ?? 0) * 60 + (Int(m.9 ?? "0") ?? 0))) ?? .current
        return c.date(from: DateComponents(year: Int(m.3), month: month + 1, day: Int(m.2), hour: Int(m.4)! % 12 + (m.6 == "P" ? 12 : 0), minute: Int(m.5)))
    }

    /// Messages of the new format, one JSON per line.
    static func newMessages(_ data: Data) -> [(role: String, text: String, tool: ToolUse?, at: Date?)] {
        var out: [(String, String, ToolUse?, Date?)] = []
        for line in data.split(separator: 10) {
            guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let role = o["role"] as? String,
                  role == "user" || role == "assistant", let parts = (o["message"] as? [String: Any])?["content"] as? [[String: Any]] else { continue }
            for p in parts {
                if p["type"] as? String == "tool_use" { out.append(("tool", "", ToolUse(p["name"] as? String ?? "", input: p["input"]), nil)); continue }
                guard var text = p["text"] as? String else { continue }
                let at = role == "user" ? sent(text) : nil
                if role == "user" {
                    if let r = text.range(of: "<user_query>"), let e = text.range(of: "</user_query>") { text = String(text[r.upperBound..<e.lowerBound]) }
                    else if text.hasPrefix("<") { continue }
                }
                text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { out.append((role, text, nil, at)) }
            }
        }
        return out
    }

    private static func open(_ db: URL) -> OpaquePointer? {
        let enc = db.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? db.path
        // Plain read-only first; if that fails (missing -shm, folder not writable…), "immutable" mode.
        for uri in ["file:\(enc)?mode=ro", "file:\(enc)?mode=ro&immutable=1"] {
            var h: OpaquePointer?
            if sqlite3_open_v2(uri, &h, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK {
                sqlite3_busy_timeout(h, 500)
                var st: OpaquePointer?
                let ok = sqlite3_prepare_v2(h, "SELECT 1 FROM meta LIMIT 1", -1, &st, nil) == SQLITE_OK && sqlite3_step(st) != SQLITE_ERROR
                sqlite3_finalize(st)
                if ok { return h }
            }
            sqlite3_close(h)
        }
        return nil
    }

    private static func chatMeta(_ db: URL) -> [String: Any]? {
        guard let h = open(db) else { return nil }
        defer { sqlite3_close(h) }
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(h, "SELECT value FROM meta WHERE key = '0'", -1, &st, nil) == SQLITE_OK,
              sqlite3_step(st) == SQLITE_ROW, let raw = sqlite3_column_text(st, 0) else { return nil }
        let hex = String(cString: raw)
        var bytes = Data(capacity: hex.count / 2)
        var i = hex.startIndex
        while i < hex.endIndex, let j = hex.index(i, offsetBy: 2, limitedBy: hex.endIndex), let b = UInt8(hex[i..<j], radix: 16) {
            bytes.append(b); i = j
        }
        return try? JSONSerialization.jsonObject(with: bytes) as? [String: Any]
    }

    /// Messages in order: the root blob is a list of ids (protobuf: field 1, 32 bytes each).
    private static func messages(_ db: URL) -> [(role: String, text: String, tool: ToolUse?, at: Date?)] {
        guard let meta = chatMeta(db), let rootId = meta["latestRootBlobId"] as? String, let h = open(db) else { return [] }
        defer { sqlite3_close(h) }
        func blob(_ id: String) -> Data? {
            var st: OpaquePointer?
            defer { sqlite3_finalize(st) }
            guard sqlite3_prepare_v2(h, "SELECT data FROM blobs WHERE id = ?", -1, &st, nil) == SQLITE_OK else { return nil }
            sqlite3_bind_text(st, 1, id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            guard sqlite3_step(st) == SQLITE_ROW, let p = sqlite3_column_blob(st, 0) else { return nil }
            return Data(bytes: p, count: Int(sqlite3_column_bytes(st, 0)))
        }
        guard let root = blob(rootId) else { return [] }
        var ids: [String] = []
        var k = root.startIndex
        while k + 34 <= root.endIndex, root[k] == 0x0A, root[k + 1] == 0x20 {
            ids.append(root[(k + 2)..<(k + 34)].map { String(format: "%02x", $0) }.joined())
            k += 34
        }
        var out: [(String, String, ToolUse?, Date?)] = []
        for id in ids {
            guard let d = blob(id), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let role = o["role"] as? String else { continue }
            guard role == "user" || role == "assistant" else { continue }
            var text = "", tools: [ToolUse] = []
            if let s = o["content"] as? String { text = s }
            else if let arr = o["content"] as? [[String: Any]] {
                text = arr.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
                if role == "assistant" { tools = arr.filter { $0["type"] as? String == "tool-call" }.map { ToolUse($0["toolName"] as? String ?? "", input: $0["args"] ?? $0["input"]) } }
            }
            let at = role == "user" ? sent(text) : nil
            if role == "user" {
                if let r = text.range(of: "<user_query>"), let e = text.range(of: "</user_query>") {
                    text = String(text[r.upperBound..<e.lowerBound])
                } else if text.hasPrefix("<") { continue }
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { out.append((role, text, nil, at)) }
            for t in tools { out.append(("tool", "", t, nil)) }
        }
        return out
    }

    private static func firstQuery(_ db: URL) -> String? {
        messages(db).first { $0.role == "user" }.map { shortTitle($0.text) }
    }

    static func preview(db: URL, limit: Int = 200) -> [PreviewMessage] {
        var msgs: [PreviewMessage] = []
        var n = 0
        var tools: [ToolUse] = []
        func flush() {
            guard !tools.isEmpty else { return }
            n += 1
            msgs.append(PreviewMessage(id: n, kind: .tools, text: ToolUse.label(tools), tools: tools))
            tools = []
        }
        for m in db.pathExtension == "jsonl" ? newMessages((try? Data(contentsOf: db)) ?? Data()) : messages(db) {
            if let t = m.tool { tools.append(t); continue }
            flush()
            n += 1
            msgs.append(PreviewMessage(id: n, kind: m.role == "user" ? .user : .assistant, text: String(m.text.prefix(20_000)), at: m.at))
        }
        flush()
        return Array(msgs.suffix(limit))
    }
}

// MARK: - Plan usage (what `/usage` shows in Claude Code, including Fable)

struct PlanUsageLine: Equatable, Identifiable {
    var id: String { name }
    let name: String
    let percent: Double
    let resets: String?
}

enum ClaudeUsage {
    /// Runs `claude -p /usage` without saving a session and parses the "Current week (…): N% used · resets …" lines.
    static func fetch(claude: String, env: [String: String]) -> [PlanUsageLine] {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Hypercoder/uso")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: claude)
        p.arguments = ["-p", "/usage", "--no-session-persistence"]
        p.currentDirectoryURL = dir
        p.environment = env
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(decoding: d, as: UTF8.self)
        var lines: [PlanUsageLine] = []
        let re = try! NSRegularExpression(pattern: "^Current (session|week)(?: \\(([^)]*)\\))?: *(\\d+(?:\\.\\d+)?)% used(.*)$", options: [.anchorsMatchLines])
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let ns = text as NSString
            let period = ns.substring(with: m.range(at: 1))
            let scope = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : ""
            let pct = Double(ns.substring(with: m.range(at: 3))) ?? 0
            let rest = ns.substring(with: m.range(at: 4))
            var name = period == "week" ? tr("Week") : tr("Session (5 h)")
            if !scope.isEmpty { name += scope == "all models" ? " · " + tr("all models") : " · \(scope)" }
            var resets: String?
            if let r = rest.range(of: "resets ") {
                resets = String(rest[r.upperBound...]).replacingOccurrences(of: " (Europe/Madrid)", with: "")
                    .trimmingCharacters(in: .whitespaces)
            }
            lines.append(PlanUsageLine(name: name, percent: pct, resets: resets))
        }
        return lines
    }
}
