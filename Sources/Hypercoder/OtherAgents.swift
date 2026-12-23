import Foundation
import SQLite3

/// De qué programa es una sesión.
enum AgentKind: String, Codable {
    case claude, codex, cursor

    var label: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .cursor: return "Cursor CLI"
        }
    }

    /// Programa y argumentos para retomar una sesión en la terminal.
    func resumeCommand(id: String) -> (program: String, args: [String]) {
        switch self {
        case .claude: return ("claude", ["--resume", id])
        case .codex: return ("codex", ["resume", id])
        case .cursor: return ("cursor-agent", ["--resume", id])
        }
    }
}

// MARK: - Codex (~/.codex/sessions/AAAA/MM/DD/rollout-…-<id>.jsonl)

enum CodexSessions {
    static let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
    static let index = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/session_index.jsonl")

    private static let lock = NSLock()
    private static var cache: [String: (size: Int, id: String, cwd: String, last: Date, firstPrompt: String?)] = [:]

    /// Nombres que Codex da a cada conversación (el último gana).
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
            return String(m.text.replacingOccurrences(of: "\n", with: " ").prefix(90))
        }
        return nil
    }

    /// Conversación: mensajes tuyos y de Codex, y un resumen de las herramientas.
    static func preview(file: URL, limit: Int = 200) -> [PreviewMessage] {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return [] }
        var msgs: [PreviewMessage] = []
        var n = 0, tools = 0
        func flush() {
            guard tools > 0 else { return }
            n += 1
            msgs.append(PreviewMessage(id: n, kind: .tools, text: tools == 1 ? "Usó 1 herramienta" : "Usó \(tools) herramientas"))
            tools = 0
        }
        for line in data.split(separator: 10) {
            guard let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  o["type"] as? String == "response_item", let p = o["payload"] as? [String: Any],
                  let type = p["type"] as? String else { continue }
            if type.hasSuffix("call") { tools += 1; continue }
            guard type == "message", let role = p["role"] as? String, role == "user" || role == "assistant",
                  let content = p["content"] as? [[String: Any]] else { continue }
            let text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            // Lo que Codex mete él solo al empezar (instrucciones, entorno) no es tuyo.
            if role == "user", text.hasPrefix("<") || text.hasPrefix("# AGENTS.md") { continue }
            flush()
            n += 1
            msgs.append(PreviewMessage(id: n, kind: role == "user" ? .user : .assistant, text: String(text.prefix(20_000))))
        }
        flush()
        return Array(msgs.suffix(limit))
    }
}

// MARK: - Cursor CLI (~/.cursor/chats/<hash>/<chatId>/{meta.json, store.db})

enum CursorCLISessions {
    static let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cursor/chats")
    private static let lock = NSLock()
    private static var cache: [String: (mtime: Date, title: String?, first: String?)] = [:]

    static func sessions(for project: String) -> [ScannedSession] {
        let fm = FileManager.default
        guard let hashes = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        var out: [ScannedSession] = []
        for h in hashes {
            guard let chats = try? fm.contentsOfDirectory(at: h, includingPropertiesForKeys: nil) else { continue }
            for c in chats {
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

    private static func open(_ db: URL) -> OpaquePointer? {
        let enc = db.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? db.path
        // Solo lectura normal; si no se deja (falta el -shm, carpeta sin permiso…), en modo «inmutable».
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

    /// Mensajes en orden: el blob raíz es una lista de identificadores (protobuf: campo 1, 32 bytes cada uno).
    private static func messages(_ db: URL) -> [(role: String, text: String, isTool: Bool)] {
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
        var out: [(String, String, Bool)] = []
        for id in ids {
            guard let d = blob(id), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let role = o["role"] as? String else { continue }
            if role == "tool" { out.append((role, "", true)); continue }
            guard role == "user" || role == "assistant" else { continue }
            var text = ""
            if let s = o["content"] as? String { text = s }
            else if let arr = o["content"] as? [[String: Any]] {
                text = arr.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
                if role == "assistant", arr.contains(where: { $0["type"] as? String == "tool-call" }) { out.append(("tool", "", true)) }
            }
            if role == "user" {
                if let r = text.range(of: "<user_query>"), let e = text.range(of: "</user_query>") {
                    text = String(text[r.upperBound..<e.lowerBound])
                } else if text.hasPrefix("<") { continue }
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { out.append((role, text, false)) }
        }
        return out
    }

    private static func firstQuery(_ db: URL) -> String? {
        messages(db).first { $0.role == "user" }.map { String($0.text.replacingOccurrences(of: "\n", with: " ").prefix(90)) }
    }

    static func preview(db: URL, limit: Int = 200) -> [PreviewMessage] {
        var msgs: [PreviewMessage] = []
        var n = 0, tools = 0
        for m in messages(db) {
            if m.isTool { tools += 1; continue }
            if tools > 0 {
                n += 1; msgs.append(PreviewMessage(id: n, kind: .tools, text: tools == 1 ? "Usó 1 herramienta" : "Usó \(tools) herramientas")); tools = 0
            }
            n += 1
            msgs.append(PreviewMessage(id: n, kind: m.role == "user" ? .user : .assistant, text: String(m.text.prefix(20_000))))
        }
        return Array(msgs.suffix(limit))
    }
}

// MARK: - Uso del plan (lo que enseña `/usage` en Claude Code, con Fable)

struct PlanUsageLine: Equatable, Identifiable {
    var id: String { name }
    let name: String
    let percent: Double
    let resets: String?
}

enum ClaudeUsage {
    /// Ejecuta `claude -p /usage` sin guardar sesión y lee las líneas «Current week (…): N% used · resets …».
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
            var name = period == "week" ? "Semana" : "Sesión (5 h)"
            if !scope.isEmpty { name += scope == "all models" ? " · todos los modelos" : " · \(scope)" }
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
