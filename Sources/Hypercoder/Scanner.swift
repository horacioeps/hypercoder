import Foundation
import Darwin

/// A Claude Code session as stored on disk (~/.claude/projects/<folder>/<id>.jsonl).
struct ScannedSession: Equatable, Codable {
    let id: String
    let cwd: String
    let file: URL
    let modified: Date
    var customTitle: String?
    var aiTitle: String?
    var firstPrompt: String?
    var summary: String? = nil
    /// Your last message (what Cursor shows when the session has no title).
    var lastPrompt: String? = nil
    /// nil = Claude Code; otherwise Codex or Cursor CLI.
    var kind: AgentKind? = nil
}

/// A live session according to ~/.claude/sessions/<pid>.json (written by the CLI, Cursor, the desktop app and `claude agents`).
struct LiveInfo: Equatable, Codable {
    let pid: Int32
    let sessionId: String
    let cwd: String
    let status: String
    let kind: String
    let entrypoint: String
    let name: String?
    let nameSource: String?
    let promptedAt: Double
    let statusUpdatedAt: Double
    /// Codex and Cursor CLI sessions appear here only when they run in Hypercoder.
    var agent: AgentKind = .claude
    /// Machine it runs on, if it isn't this Mac.
    var host: String? = nil

    /// Automatic sessions (scripts using `claude -p`, or launched by another app from the temp folder):
    /// they aren't your conversations and aren't shown in the activity list.
    var isAutomatic: Bool {
        entrypoint.hasPrefix("sdk") || !DebugSnapshot.isOn && (cwd.contains("/var/folders/") || cwd.hasPrefix("/tmp/") || cwd.hasPrefix("/private/tmp/"))
    }

    /// Where it's open, in human terms.
    var placeLabel: String {
        if kind == "bg" { return "claude agents" }
        switch entrypoint {
        case "claude-vscode": return "Cursor"
        case "claude-desktop": return tr("the Claude app")
        case "cli": return tr("another terminal")
        default: return entrypoint.isEmpty ? tr("another place") : entrypoint
        }
    }
}

/// A session that was open and closed not long ago, for «Recently closed».
struct EndedSession: Equatable, Codable {
    let info: LiveInfo
    let at: Date

    /// The ones closed in the last 24 hours and not open again, 30 at most.
    static func recent(_ list: [EndedSession], open: Set<String>, now: Date = Date()) -> [EndedSession] {
        Array(list.filter { !open.contains($0.info.sessionId) && now.timeIntervalSince($0.at) < 86_400 }.prefix(30))
    }
}

/// A tool the agent used: what for, with what and what it got.
struct ToolUse: Equatable {
    let name: String
    let what: String
    let detail: String
    var id: String?
    var output = ""

    init(_ name: String, input: Any?, id: String? = nil) {
        self.name = name.hasPrefix("mcp__") ? name.dropFirst(5).replacingOccurrences(of: "__", with: " · ") : name
        self.id = id
        var o = input as? [String: Any]
        if o == nil, let s = input as? String { o = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] }
        func text(_ keys: [String]) -> String? { keys.lazy.compactMap { o?[$0] as? String }.first { !$0.isEmpty } }
        let all = o.flatMap { $0.isEmpty ? "" : (try? JSONSerialization.data(withJSONObject: $0, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } }
            ?? (input as? String ?? "")
        let detail = text(["command", "cmd", "prompt"]) ?? all
        self.detail = Self.short(detail, 3000)
        let line = text(["description", "file_path", "path", "query", "pattern", "url", "skill"]) ?? detail
        what = Self.short(line.split(whereSeparator: \.isNewline).joined(separator: " "), 160)
    }

    static func short(_ s: String, _ most: Int) -> String { s.count > most ? s.prefix(most) + "…" : s }

    static func output(_ content: Any?) -> String {
        let t = content as? String ?? (content as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: "\n") ?? ""
        return short(t.trimmingCharacters(in: .whitespacesAndNewlines), 2000)
    }

    static func label(_ tools: [ToolUse]) -> String {
        let count = tools.count
        return tools.allSatisfy { $0.name == "Bash" } ? (count == 1 ? tr("Ran 1 command") : tr("Ran \(count) commands"))
            : (count == 1 ? tr("Used 1 tool") : tr("Used \(count) tools"))
    }
}

struct PreviewMessage: Identifiable, Equatable {
    enum Kind: Equatable { case user, assistant, tools }
    let id: Int
    let kind: Kind
    let text: String
    /// Already-parsed Markdown (done off the main thread).
    let blocks: [MDBlock]
    /// Message id in Claude's .jsonl (to fork from there).
    var uuid: String? = nil
    /// When it was sent, if its file says so (Codex).
    var at: Date? = nil
    /// When Claude finished answering; only on the last text of each answer.
    var finished: Date? = nil
    /// What it used, for the groups of tools.
    var tools: [ToolUse] = []
    /// Sent while the agent was working, which hasn't read it yet.
    var unread = false

    init(id: Int, kind: Kind, text: String, uuid: String? = nil, tools: [ToolUse] = [], at: Date? = nil) {
        self.uuid = uuid
        self.at = at
        self.tools = tools
        self.id = id
        self.kind = kind
        self.text = text
        self.blocks = kind == .assistant ? parseMarkdown(text) : []
    }

    static func == (a: PreviewMessage, b: PreviewMessage) -> Bool {
        a.id == b.id && a.kind == b.kind && a.text == b.text && a.finished == b.finished && a.unread == b.unread && a.tools == b.tools
    }
}

enum Paths {
    /// Your home folder; the tests point it to a temporary one.
    nonisolated(unsafe) static var home = FileManager.default.homeDirectoryForCurrentUser
    static var projects: URL { home.appendingPathComponent(".claude/projects") }
    static var liveSessions: URL { home.appendingPathComponent(".claude/sessions") }
}

/// Compares paths regardless of Unicode normalization of accents or a trailing slash.
func normPath(_ p: String) -> String {
    var s = p.precomposedStringWithCanonicalMapping
    while s.count > 1 && s.hasSuffix("/") { s.removeLast() }
    return s
}

func isInside(_ cwd: String, _ project: String) -> Bool {
    let c = normPath(cwd), p = normPath(project)
    return c == p || c.hasPrefix(p + "/")
}

/// Name to show for a session's folder: the open project that contains it (the innermost one) or,
/// failing that, the folder itself. A Claude worktree counts as its repository.
func projectName(of cwd: String, projects: [String]) -> String {
    if let p = projects.filter({ isInside(cwd, $0) }).max(by: { normPath($0).count < normPath($1).count }) {
        return ProjectNames.shown(p)
    }
    return ProjectNames.shown(repoFolder(cwd))
}

/// The repository a Claude worktree belongs to; any other folder, unchanged.
func repoFolder(_ cwd: String) -> String {
    cwd.range(of: "/.claude/worktrees/").map { String(cwd[..<$0.lowerBound]) } ?? cwd
}

/// Tabs left over from worktrees that no longer exist become their repository's tab.
func withoutDeadWorktrees(_ paths: [String], exists: (String) -> Bool) -> [String] {
    var out: [String] = []
    for p in paths {
        let q = repoFolder(p) != p && !exists(p) ? repoFolder(p) : p
        if !out.contains(q) { out.append(q) }
    }
    return out
}

/// Reads sessions from disk. Everything runs on its own queue, never the main one.
final class Scanner: @unchecked Sendable {
    let queue = DispatchQueue(label: "hypercoder.scanner", qos: .utility)

    private var dirCwd: [String: String] = [:]
    private struct Cached: Codable {
        var size: Int
        var scannedTo: Int
        var meta: ScannedSession
        var isScript: Bool
    }
    private var cache: [String: Cached] = [:]
    private var cacheDirty = false
    static let defaultCacheFile: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Hypercoder")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("sesiones-v3.json")
    }()

    private let cacheFile: URL

    init(cacheFile: URL = Scanner.defaultCacheFile) {
        self.cacheFile = cacheFile
        if let d = try? Data(contentsOf: cacheFile),
           let c = try? JSONDecoder().decode([String: Cached].self, from: d) { cache = c }
    }

    /// Saves what was read to disk so the list shows up instantly next time.
    func saveCacheIfNeeded() {
        guard cacheDirty, let d = try? JSONEncoder().encode(cache) else { return }
        try? d.write(to: cacheFile, options: .atomic)
        cacheDirty = false
    }

    // MARK: Sessions of a project

    func sessions(for project: String) -> [ScannedSession] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(atPath: Paths.projects.path) else { return [] }
        var out: [ScannedSession] = []
        var pending: [(URL, String, Date, Int)] = []
        for dir in dirs {
            let dirURL = Paths.projects.appendingPathComponent(dir)
            guard let cwd = cwdOf(dir: dir, url: dirURL), isInside(cwd, project) else { continue }
            guard let files = try? fm.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else { continue }
            for f in files where f.pathExtension == "jsonl" {
                guard let vals = try? f.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                      let mtime = vals.contentModificationDate, let size = vals.fileSize, size > 0 else { continue }
                if cache[f.path] == nil { pending.append((f, cwd, mtime, size)) }
                else if let s = meta(file: f, cwd: cwd, mtime: mtime, size: size) { out.append(s) }
            }
        }
        // Files never read before are read in parallel (the first time a project is opened).
        if !pending.isEmpty {
            var results = [Cached?](repeating: nil, count: pending.count)
            results.withUnsafeMutableBufferPointer { buf in
                DispatchQueue.concurrentPerform(iterations: pending.count) { i in
                    let p = pending[i]
                    buf[i] = Self.fullMeta(file: p.0, cwd: p.1, mtime: p.2, size: p.3)
                }
            }
            for (i, r) in results.enumerated() {
                guard let r else { continue }
                cache[pending[i].0.path] = r
                if !r.isScript { out.append(r.meta) }
            }
            cacheDirty = true
        }
        saveCacheIfNeeded()
        // Plus the Codex and Cursor CLI sessions of the same folder.
        out += FlowSessions.visible(CodexSessions.sessions(for: project))
        out += FlowSessions.visible(CursorCLISessions.sessions(for: project))
        return out.sorted { $0.modified > $1.modified }
    }

    /// Every folder with Claude conversations and when the last of them changed, without reading them.
    func folderUses() -> [(folder: String, at: Date)] {
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(atPath: Paths.projects.path)) ?? []).compactMap { dir in
            let url = Paths.projects.appendingPathComponent(dir)
            let files = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            let dates = files.filter { $0.pathExtension == "jsonl" }
                .compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            guard let last = dates.max(), let cwd = cwdOf(dir: dir, url: url) else { return nil }
            return (cwd, last)
        }
    }

    /// Working directory of a ~/.claude/projects folder (read from the first .jsonl that has it).
    private func cwdOf(dir: String, url: URL) -> String? {
        if let c = dirCwd[dir] { return c }
        guard let files = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else { return nil }
        for f in files where f.pathExtension == "jsonl" {
            // The first lines can be several MB (attachments, snapshots), so the whole file is searched.
            guard let data = try? Data(contentsOf: f, options: .alwaysMapped) else { continue }
            if let c = firstStringValue(key: "cwd", in: data) {
                dirCwd[dir] = c
                return c
            }
        }
        return nil
    }

    private func meta(file: URL, cwd: String, mtime: Date, size: Int) -> ScannedSession? {
        let key = file.path
        let id = file.deletingPathExtension().lastPathComponent
        if var c = cache[key] {
            if c.size == size {
                return c.isScript ? nil : c.meta
            }
            if !c.isScript, size > c.size, let data = try? Data(contentsOf: file, options: .alwaysMapped) {
                // Only what was appended since last time is scanned.
                let from = max(0, c.scannedTo - 4096)
                let tail = data.subdata(in: from..<data.count)
                if let t = lastRecordValue(tail, type: "custom-title", key: "customTitle") { c.meta.customTitle = t }
                if let t = lastRecordValue(tail, type: "ai-title", key: "aiTitle") { c.meta.aiTitle = t }
                if let t = lastRecordValue(tail, type: "last-prompt", key: "lastPrompt") { c.meta.lastPrompt = t }
                if c.meta.firstPrompt == nil { c.meta.firstPrompt = firstPrompt(in: data) }
                let last = lastMessageDate(in: tail) ?? c.meta.modified
                c.meta = ScannedSession(id: id, cwd: cwd, file: file, modified: last, customTitle: c.meta.customTitle, aiTitle: c.meta.aiTitle, firstPrompt: c.meta.firstPrompt, lastPrompt: c.meta.lastPrompt)
                c.size = size
                c.scannedTo = data.count
                cache[key] = c
                cacheDirty = true
                return c.meta
            }
        }
        guard let c = Self.fullMeta(file: file, cwd: cwd, mtime: mtime, size: size) else { return nil }
        cache[key] = c
        cacheDirty = true
        return c.isScript ? nil : c.meta
    }

    /// Full read of a session (doesn't touch the cache, so it can run in parallel).
    private static func fullMeta(file: URL, cwd: String, mtime: Date, size: Int) -> Cached? {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return nil }
        let id = file.deletingPathExtension().lastPathComponent
        // `claude -p` runs (scripts, automations) aren't conversations: they're hidden, unless they have been given a name to go on with them.
        let isScript = isScript(data)
        let m = ScannedSession(
            id: id, cwd: cwd, file: file, modified: lastMessageDate(in: data) ?? mtime,
            customTitle: lastRecordValue(data, type: "custom-title", key: "customTitle"),
            aiTitle: lastRecordValue(data, type: "ai-title", key: "aiTitle")
                ?? lastRecordValue(data, type: "summary", key: "summary"),
            firstPrompt: firstPrompt(in: data),
            lastPrompt: lastRecordValue(data, type: "last-prompt", key: "lastPrompt"))
        return Cached(size: size, scannedTo: data.count, meta: m, isScript: isScript)
    }

    static func isScript(_ d: Data) -> Bool {
        firstStringValue(key: "entrypoint", in: d) == "sdk-cli" && lastRecordValue(d, type: "custom-title", key: "customTitle") == nil
    }

    // MARK: Preview (latest messages)

    /// Recent conversation (the file's last MBs): your messages, Claude's, and a summary of tool calls.
    func preview(file: URL, limit: Int = 200) -> [PreviewMessage] {
        guard let h = try? FileHandle(forReadingFrom: file) else { return [] }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        let window: UInt64 = 4_194_304
        try? h.seek(toOffset: size > window ? size - window : 0)
        guard let data = try? h.readToEnd() else { return [] }
        var lines = data.split(separator: 10, omittingEmptySubsequences: true)
        if size > window, !lines.isEmpty { lines.removeFirst() }
        var msgs: [PreviewMessage] = []
        var n = 0
        var tools: [ToolUse] = []
        var results: [String: String] = [:]
        // What you send while it works goes to a queue, and from there to the conversation. nil: something without text.
        var queue: [String?] = []
        var dequeued = false
        // Last text of the current answer and when it was written.
        var answer: (index: Int, date: Date)?
        func endAnswer() {
            if let a = answer { msgs[a.index].finished = a.date }
            answer = nil
        }
        func flushTools() {
            guard !tools.isEmpty else { return }
            n += 1
            msgs.append(PreviewMessage(id: n, kind: .tools, text: ToolUse.label(tools), tools: tools))
            tools = []
        }
        for line in lines {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let type = obj["type"] as? String, (obj["isMeta"] as? Bool) != true, (obj["isSidechain"] as? Bool) != true else { continue }
            if type == "queue-operation" {
                let text = obj["content"] as? String
                switch obj["operation"] as? String {
                case "enqueue": queue.append(text)
                case "dequeue": if !queue.isEmpty { queue.removeFirst() }; dequeued = true
                case "remove": if let i = queue.firstIndex(of: text) { queue.remove(at: i) }
                default: queue = []
                }
                continue
            }
            if type == "attachment" {
                guard let a = obj["attachment"] as? [String: Any], a["type"] as? String == "queued_command", a["commandMode"] as? String == "prompt",
                      ((a["origin"] as? [String: Any])?["kind"] as? String ?? "human") == "human", let t = readableText(a["prompt"]) else { continue }
                // It read it without stopping: it goes where it was read.
                flushTools()
                n += 1
                msgs.append(PreviewMessage(id: n, kind: .user, text: String(t.prefix(4000))))
                continue
            }
            guard type == "user" || type == "assistant", let msg = obj["message"] as? [String: Any] else { continue }
            if type == "assistant", let blocks = msg["content"] as? [[String: Any]] {
                for b in blocks {
                    switch b["type"] as? String {
                    case "tool_use":
                        tools.append(ToolUse(b["name"] as? String ?? "", input: b["input"], id: b["id"] as? String))
                    case "text":
                        guard let t = (b["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { continue }
                        flushTools()
                        n += 1
                        msgs.append(PreviewMessage(id: n, kind: .assistant, text: String(t.prefix(20_000))))
                        if let at = (obj["timestamp"] as? String).flatMap(parseISODate) { answer = (msgs.count - 1, at) }
                    default: continue
                    }
                }
                continue
            }
            if let blocks = msg["content"] as? [[String: Any]] {
                for b in blocks where b["type"] as? String == "tool_result" {
                    if let id = b["tool_use_id"] as? String { results[id] = ToolUse.output(b["content"]) }
                }
            }
            guard let text = readableText(msg["content"]), !text.isEmpty else { continue }
            flushTools()
            if type == "user" {
                endAnswer()
                // A message that didn't come from the queue: what was left there belonged to a session that was closed.
                if !dequeued, !text.hasPrefix("[Image: ") { queue = [] }
                dequeued = false
            }
            n += 1
            msgs.append(PreviewMessage(id: n, kind: type == "user" ? .user : .assistant, text: String(text.prefix(4000)),
                                       uuid: obj["uuid"] as? String))
        }
        flushTools()
        endAnswer()
        for i in msgs.indices where msgs[i].kind == .tools {
            for j in msgs[i].tools.indices { if let r = msgs[i].tools[j].id.flatMap({ results[$0] }) { msgs[i].tools[j].output = r } }
        }
        // Numbers of their own, so that they don't take the place of what comes later.
        for (i, t) in queue.compactMap({ $0.flatMap { readableText($0) } }).enumerated() {
            var m = PreviewMessage(id: -1 - i, kind: .user, text: String(t.prefix(4000)))
            m.unread = true
            msgs.append(m)
        }
        return Array(msgs.suffix(limit))
    }

    // MARK: Live sessions

    func liveSessions() -> [LiveInfo] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: Paths.liveSessions, includingPropertiesForKeys: nil) else { return [] }
        var out: [LiveInfo] = []
        for f in files where f.pathExtension == "json" {
            guard let d = try? Data(contentsOf: f),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let pidN = o["pid"] as? NSNumber, let sid = o["sessionId"] as? String else { continue }
            let pid = pidN.int32Value
            // After a power cut these files stay, and their numbers go to other programs: one started later isn't the session.
            guard pid > 0, let process = SessionInspection.processInfo(pid),
                  let written = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                  process.started <= written.addingTimeInterval(2) else { continue }
            out.append(LiveInfo(
                pid: pid, sessionId: sid,
                cwd: o["cwd"] as? String ?? "",
                status: o["status"] as? String ?? "",
                kind: o["kind"] as? String ?? "",
                entrypoint: o["entrypoint"] as? String ?? "",
                name: o["name"] as? String,
                nameSource: o["nameSource"] as? String,
                promptedAt: (o["promptedAt"] as? NSNumber)?.doubleValue ?? 0,
                statusUpdatedAt: (o["statusUpdatedAt"] as? NSNumber)?.doubleValue ?? 0))
        }
        return out
    }

    // MARK: Fork

    /// Copies a Claude session under a new id. If `atUserUuid` is given, the copy goes up to that
    /// message of yours and Claude's answer (it cuts right before your next message). The original is untouched.
    static func fork(file: URL, atUserUuid: String?, title: String) throws -> String {
        let f = try forked(file: file, atUserUuid: atUserUuid, title: title)
        try f.data.write(to: file.deletingLastPathComponent().appendingPathComponent(f.id + ".jsonl"))
        return f.id
    }

    /// The copy of the conversation, without saving it.
    static func forked(file: URL, atUserUuid: String?, title: String) throws -> (id: String, data: Data) {
        try forked(data: Data(contentsOf: file), oldId: file.deletingPathExtension().lastPathComponent, atUserUuid: atUserUuid, title: title)
    }
    static func forked(data: Data, oldId: String, atUserUuid: String?, title: String) throws -> (id: String, data: Data) {
        var lines = data.split(separator: 10, omittingEmptySubsequences: false).map { Data($0) }
        if let target = atUserUuid {
            guard let i = lines.firstIndex(where: { $0.range(of: Data("\"uuid\":\"\(target)\"".utf8)) != nil }) else {
                throw NSError(domain: "Hypercoder", code: 1, userInfo: [NSLocalizedDescriptionKey: tr("That message was not found in the session.")])
            }
            var cut = lines.count
            for j in (i + 1)..<lines.count {
                guard let o = try? JSONSerialization.jsonObject(with: lines[j]) as? [String: Any],
                      o["type"] as? String == "user", (o["isMeta"] as? Bool) != true, (o["isSidechain"] as? Bool) != true,
                      let msg = o["message"] as? [String: Any] else { continue }
                // A real message of yours (not a tool result).
                if msg["content"] is String { cut = j; break }
                if let arr = msg["content"] as? [[String: Any]], arr.contains(where: { $0["type"] as? String == "text" }),
                   !arr.contains(where: { $0["type"] as? String == "tool_result" }) { cut = j; break }
            }
            lines = Array(lines[..<cut])
        }
        let newId = UUID().uuidString.lowercased()
        let from = Data("\"sessionId\":\"\(oldId)\"".utf8), to = Data("\"sessionId\":\"\(newId)\"".utf8)
        var out = Data()
        for var l in lines where !l.isEmpty {
            while let r = l.range(of: from) { l.replaceSubrange(r, with: to) }
            out.append(l); out.append(10)
        }
        let rec: [String: Any] = ["type": "custom-title", "customTitle": title, "sessionId": newId]
        out.append(try JSONSerialization.data(withJSONObject: rec, options: [.withoutEscapingSlashes])); out.append(10)
        return (newId, out)
    }

    // MARK: Rename

    /// Writes the same record as `/rename`, so the name also shows in `claude -r` and in Cursor.
    static func appendTitle(_ title: String, sessionId: String, file: URL) throws {
        let rec: [String: Any] = ["type": "custom-title", "customTitle": title, "sessionId": sessionId]
        var line = try JSONSerialization.data(withJSONObject: rec, options: [.withoutEscapingSlashes])
        line.append(10)
        let h = try FileHandle(forUpdating: file)
        defer { try? h.close() }
        let end = try h.seekToEnd()
        if end > 0 {
            try h.seek(toOffset: end - 1)
            if let last = try h.read(upToCount: 1), last != Data([10]) { line.insert(10, at: 0) }
            try h.seekToEnd()
        }
        try h.write(contentsOf: line)
    }
}

// MARK: - JSONL reading helpers

/// Value of the last record of a type (e.g. "custom-title"), searching backwards.
func lastRecordValue(_ data: Data, type: String, key: String) -> String? {
    let markers = ["\"type\":\"\(type)\"", "\"type\": \"\(type)\""].map { Data($0.utf8) }
    var best: (pos: Int, value: String)?
    for marker in markers {
        var upper = data.endIndex
        while let r = fastLast(marker, in: data, before: upper) {
            let start = data[data.startIndex..<r.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? data.startIndex
            let end = data[r.upperBound..<data.endIndex].firstIndex(of: 10) ?? data.endIndex
            if let o = try? JSONSerialization.jsonObject(with: data.subdata(in: start..<end)) as? [String: Any],
               o["type"] as? String == type, let v = o[key] as? String, !v.isEmpty {
                if best == nil || start > best!.pos { best = (start, v) }
                break
            }
            upper = r.lowerBound
        }
    }
    return best?.value
}

/// First string value of a key in a JSONL, raw search (works with files of many MB).
func firstStringValue(key: String, in data: Data) -> String? {
    for marker in ["\"\(key)\":\"", "\"\(key)\": \""] {
        guard let r = fastFirst(Data(marker.utf8), in: data, from: data.startIndex) else { continue }
        let end = min(data.endIndex, r.upperBound + 8192)
        let tail = String(decoding: data.subdata(in: r.upperBound..<end), as: UTF8.self)
        guard let re = try? NSRegularExpression(pattern: "^((?:[^\"\\\\]|\\\\.)*)\""),
              let m = re.firstMatch(in: tail, range: NSRange(tail.startIndex..., in: tail)),
              let rr = Range(m.range(at: 1), in: tail) else { continue }
        let raw = "\"" + tail[rr] + "\""
        if let v = (try? JSONSerialization.jsonObject(with: Data(raw.utf8), options: [.fragmentsAllowed])) as? String { return v }
    }
    return nil
}

/// A message as a name: on one line and, if long, cut after a whole word.
func shortTitle(_ text: String, max: Int = 90) -> String {
    let one = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    guard one.count > max else { return one }
    let cut = one.prefix(max - 1)
    let words = one[cut.endIndex] == " " ? cut : cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
    // A web address or a path can be a single very long word.
    return (words.count > max / 2 ? words : cut).trimmingCharacters(in: .whitespaces) + "…"
}

private func firstPrompt(in data: Data) -> String? {
    let marker = Data("\"type\":\"user\"".utf8)
    var from = data.startIndex
    var tries = 0
    while tries < 300, let r = fastFirst(marker, in: data, from: from) {
        tries += 1
        from = r.upperBound
        let start = data[data.startIndex..<r.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? data.startIndex
        let end = data[r.upperBound..<data.endIndex].firstIndex(of: 10) ?? data.endIndex
        from = end
        guard end - start < 400_000,
              let o = try? JSONSerialization.jsonObject(with: data.subdata(in: start..<end)) as? [String: Any],
              o["type"] as? String == "user", (o["isMeta"] as? Bool) != true,
              let msg = o["message"] as? [String: Any],
              let t = readableText(msg["content"]), !t.isEmpty else { continue }
        return shortTitle(t)
    }
    return nil
}

/// Readable text of a message: drops tool results and internal notices.
func readableText(_ content: Any?) -> String? {
    var parts: [String] = []
    if let s = content as? String {
        parts = [s]
    } else if let arr = content as? [[String: Any]] {
        for b in arr where b["type"] as? String == "text" {
            if let t = b["text"] as? String { parts.append(t) }
        }
    }
    let text = parts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty { return nil }
    let internalPrefixes = ["<command-", "<local-command", "<system-reminder", "Caveat:", "<bash-", "[Request interrupted", "<task-notification", "This session is being continued"]
    if internalPrefixes.contains(where: { text.hasPrefix($0) }) { return nil }
    return text
}

private let isoFrac: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()
private let isoPlain = ISO8601DateFormatter()

func parseISODate(_ s: String) -> Date? { isoFrac.date(from: s) ?? isoPlain.date(from: s) }

/// Date of the last message from you or Claude (how Cursor sorts), not the file's date.
func lastMessageDate(in data: Data) -> Date? {
    let markers = ["\"type\":\"assistant\"", "\"type\":\"user\""].map { Data($0.utf8) }
    var best: Date?
    for marker in markers {
        var upper = data.endIndex
        var tries = 0
        while tries < 200, let r = fastLast(marker, in: data, before: upper) {
            tries += 1
            upper = r.lowerBound
            let start = data[data.startIndex..<r.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? data.startIndex
            let end = data[r.upperBound..<data.endIndex].firstIndex(of: 10) ?? data.endIndex
            guard let o = try? JSONSerialization.jsonObject(with: data.subdata(in: start..<end)) as? [String: Any],
                  let t = o["timestamp"] as? String,
                  (o["isSidechain"] as? Bool) != true else { continue }
            if let d = parseISODate(t) {
                if best == nil || d > best! { best = d }
                break
            }
        }
    }
    return best
}

// MARK: - Fast search in large files (memmem instead of the slow Data.range)

func fastFirst(_ needle: Data, in data: Data, from: Int) -> Range<Int>? {
    guard from < data.endIndex, !needle.isEmpty else { return nil }
    return data.withUnsafeBytes { (hay: UnsafeRawBufferPointer) -> Range<Int>? in
        needle.withUnsafeBytes { (nd: UnsafeRawBufferPointer) -> Range<Int>? in
            let base = hay.baseAddress!
            let off = from - data.startIndex
            guard let p = memmem(base + off, hay.count - off, nd.baseAddress!, nd.count) else { return nil }
            let start = data.startIndex + (base.distance(to: UnsafeRawPointer(p)))
            return start..<(start + needle.count)
        }
    }
}

/// Last occurrence starting before `before`. Searches windows from the end, without copying memory.
func fastLast(_ needle: Data, in data: Data, before: Int) -> Range<Int>? {
    guard !needle.isEmpty, before > data.startIndex else { return nil }
    return data.withUnsafeBytes { (hay: UnsafeRawBufferPointer) -> Range<Int>? in
        needle.withUnsafeBytes { (nd: UnsafeRawBufferPointer) -> Range<Int>? in
            let base = hay.baseAddress!
            let endOff = min(before - data.startIndex, hay.count)
            var windowEnd = endOff
            var window = 1 << 18
            while windowEnd > 0 {
                let windowStart = max(0, windowEnd - window)
                let searchEnd = min(hay.count, windowEnd + nd.count - 1)
                var from = windowStart
                var last: Int?
                while from < searchEnd,
                      let p = memmem(base + from, searchEnd - from, nd.baseAddress!, nd.count) {
                    let off = base.distance(to: UnsafeRawPointer(p))
                    if off >= windowEnd { break }
                    last = off
                    from = off + 1
                }
                if let last { return (data.startIndex + last)..<(data.startIndex + last + nd.count) }
                windowEnd = windowStart
                window *= 4
            }
            return nil
        }
    }
}
