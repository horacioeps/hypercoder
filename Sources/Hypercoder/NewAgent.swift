import AppKit
import Darwin

/// Programs of the other agents: which one to run and which session each process is writing.
enum AgentProgram {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var codex: (path: String, noDaemon: Bool)?

    /// Program and arguments to start (`id` nil) or resume a session; nil if it isn't installed.
    static func command(_ kind: AgentKind, id: String?, env: [String: String]) -> (path: String, args: [String])? {
        let base = kind.resumeCommand(id: id ?? "")
        let args = id == nil ? [] : base.args
        guard kind == .codex else { return ShellEnv.which(base.program, env: env).map { ($0, args) } }
        guard let c = newestCodex(env: env) else { return nil }
        return (c.path, args + (c.noDaemon ? ["--no-daemon"] : []))
    }

    /// Cursor's program is dark unless told otherwise; without `light` it follows the system. nil if you chose a theme in its settings, which is kept.
    static func cursorTheme(light: Bool?, settings: String) -> String? {
        settings.range(of: "(?m)^[ \\t]*theme[ \\t]*=", options: .regularExpression) != nil ? nil : light.map { $0 ? "grokday" : "groknight" } ?? "auto"
    }

    /// The Codex in your PATH may be much older than the one inside the ChatGPT app or the Cursor extension,
    /// and an old one can't read their settings or sessions: the newest is used.
    private static func newestCodex(env: [String: String]) -> (path: String, noDaemon: Bool)? {
        lock.lock(); defer { lock.unlock() }
        if let c = codex, FileManager.default.isExecutableFile(atPath: c.path) { return c }
        var paths = [ShellEnv.which("codex", env: env)].compactMap { $0 }
        paths.append("/Applications/ChatGPT.app/Contents/Resources/codex")
        for editor in [".cursor", ".vscode"] {
            let dir = Paths.home.appendingPathComponent("\(editor)/extensions")
            for e in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where e.hasPrefix("openai.chatgpt-") {
                #if arch(arm64)
                paths.append(dir.appendingPathComponent("\(e)/bin/macos-aarch64/codex").path)
                #else
                paths.append(dir.appendingPathComponent("\(e)/bin/macos-x86_64/codex").path)
                #endif
            }
        }
        let found = paths.filter { FileManager.default.isExecutableFile(atPath: $0) }
            .map { (path: $0, version: version(run($0, "--version", env: env))) }
        guard var best = found.first else { return nil }
        for f in found.dropFirst() where best.version.lexicographicallyPrecedes(f.version) { best = f }
        codex = (best.path, run(best.path, "--help", env: env).contains("--no-daemon"))
        return codex
    }

    /// «codex-cli 0.180.0-alpha.5» → [0, 180, 0]
    static func version(_ s: String) -> [Int] {
        guard let r = s.range(of: "\\d+(\\.\\d+)+", options: .regularExpression) else { return [] }
        return s[r].split(separator: ".").compactMap { Int($0) }
    }

    private static func run(_ path: String, _ arg: String, env: [String: String]) -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = [arg]
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        DispatchQueue.global().asyncAfter(deadline: .now() + 4) { if p.isRunning { p.terminate() } }
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: d, as: UTF8.self)
    }

    // MARK: Which session a process is writing

    /// Codex and Cursor choose the id of a new session themselves; it is in the path of the file they keep open.
    static func sessionId(kind: AgentKind, openFiles: [String]) -> String? {
        let ids: [(file: String, id: String)] = openFiles.compactMap { f in
            let url = URL(fileURLWithPath: f)
            switch kind {
            case .claude, .local: return nil
            case .codex:
                let name = url.deletingPathExtension().lastPathComponent
                guard f.contains("/.codex/sessions/"), url.pathExtension == "jsonl", name.hasPrefix("rollout-") else { return nil }
                let id = String(name.suffix(36))
                return UUID(uuidString: id) == nil ? nil : (name, id)
            case .cursor:
                guard f.contains("/.cursor/chats/"), url.lastPathComponent == "store.db" else { return nil }
                return (f, url.deletingLastPathComponent().lastPathComponent)
            }
        }
        // Sub-agents write their own files later; the names start with the date.
        return ids.min { $0.file < $1.file }?.id
    }

    static func sessionId(kind: AgentKind, pid: Int32) -> String? {
        var files: [String] = []
        var pending = [pid], seen = Set<Int32>()
        while let p = pending.popLast(), seen.count < 60 {
            guard seen.insert(p).inserted else { continue }
            files += openFiles(of: p)
            pending += children(of: p)
        }
        return sessionId(kind: kind, openFiles: files) ?? (kind == .cursor ? cursorActive(among: seen) : nil)
    }

    /// The new Cursor CLI lists its running sessions, with their process, in a file.
    private static func cursorActive(among pids: Set<Int32>) -> String? {
        guard let d = try? Data(contentsOf: Paths.home.appendingPathComponent(".grok/active_sessions.json")) else { return nil }
        return cursorActive(d, among: pids)
    }

    static func cursorActive(_ json: Data, among pids: Set<Int32>) -> String? {
        let list = (try? JSONSerialization.jsonObject(with: json)) as? [[String: Any]] ?? []
        return list.first { ($0["pid"] as? NSNumber).map { pids.contains($0.int32Value) } ?? false }?["session_id"] as? String
    }

    private static func children(of pid: Int32) -> [Int32] {
        var buf = [pid_t](repeating: 0, count: 256)
        let n = proc_listchildpids(pid, &buf, Int32(buf.count * MemoryLayout<pid_t>.size))
        return n > 0 ? buf.prefix(Int(min(n, 256))).filter { $0 > 0 } : []
    }

    private static func openFiles(of pid: Int32) -> [String] {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.stride + 8)
        let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.stride))
        guard got > 0 else { return [] }
        return fds.prefix(Int(got) / MemoryLayout<proc_fdinfo>.stride).compactMap { fd in
            guard fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) else { return nil }
            var info = vnode_fdinfowithpath()
            let s = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, s) == s else { return nil }
            return withUnsafeBytes(of: &info.pvip.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        }
    }
}
