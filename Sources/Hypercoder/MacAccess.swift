import Foundation

// A SESSION ON YOUR SERVER THAT USES THIS MAC'S FILES. While such a session is open, Hypercoder keeps an SSH connection to its
// server with a reverse tunnel between two private Unix sockets, and puts a small `mac` command there. What `mac` asks is answered
// here, by what you chose for that session: nothing (as it starts), reading, or the same as a session on this Mac. What it asks for
// and is not given becomes a notice in the right panel. Every request is noted in ~/Library/Logs/Hypercoder-mac-access.log.

/// What a session on a server may do on this Mac.
enum MacAccessLevel: String, Codable { case off, read, full }

struct MacAccessRule: Codable, Equatable {
    var level = MacAccessLevel.off
    /// Real paths (with what they hold) you allowed one by one.
    var readable: [String] = []
    var writable: [String] = []

    /// What is kept between launches: the full access never is.
    var saved: MacAccessRule { var r = self; if r.level == .full { r.level = .read }; return r }
}

/// Something a session asked of this Mac and wasn't given.
struct MacNotice: Identifiable, Equatable {
    enum Kind: String { case off, blocked, system, write, run }
    let kind: Kind
    /// The file or, in `run`, the command.
    var path: String
    var why = ""
    /// In `run`: `path` is the command to the letter and short enough to be read whole, so it can be allowed once.
    var whole = false
    var count = 1
    var at = Date()
    var id: String { kind == .off ? "off" : kind.rawValue + ":" + path }
}

struct MacRequest: Decodable {
    var session = "", op = "", path: String?, text: String?, size: Int?
    init(op: String, path: String? = nil, text: String? = nil) { self.op = op; self.path = path; self.text = text }
    enum Keys: String, CodingKey { case session, op, path, text, size }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Keys.self)
        session = try c.decodeIfPresent(String.self, forKey: .session) ?? ""
        op = try c.decode(String.self, forKey: .op)
        path = try c.decodeIfPresent(String.self, forKey: .path)
        text = try c.decodeIfPresent(String.self, forKey: .text)
        size = try c.decodeIfPresent(Int.self, forKey: .size)
    }
}

/// Answers the requests on the files of a home folder. It knows nothing about connections or windows.
struct MacFiles {
    struct Failure: Error { let text: String }
    /// Not given: it becomes a notice.
    struct Denied: Error { let kind: MacNotice.Kind; let path: String; var why = "" }
    struct Answer { var path = ""; var data = Data(); var code: Int32 = 0 }

    static let maxFile = 200_000_000
    static let maxResults = 200
    private static let skipped: Set<String> = [".git", "node_modules", ".build", "__pycache__", ".venv", "venv"]

    let home: String
    /// Where the previous version of a replaced file is kept.
    let replaced: String
    /// How long a search may take.
    var patience = 60.0

    init(home: String = NSHomeDirectory(), replaced: String? = nil) {
        self.home = Self.realPath(home) ?? home
        self.replaced = replaced ?? self.home + "/Library/Application Support/Hypercoder/Replaced"
    }

    func answer(_ q: MacRequest, body: Data = Data(), rule: MacAccessRule) throws -> Answer {
        for s in [q.path, q.text] where s?.contains("\0") == true { throw Failure(text: "bad request") }
        // Reading would not be enough for a command: it is asked for as what it is.
        if rule.level == .off, q.op != "run" { throw Denied(kind: .off, path: q.path ?? q.text ?? "") }
        func need(_ s: String?) throws -> String {
            guard let s, !s.trimmingCharacters(in: .whitespaces).isEmpty else { throw Failure(text: "nothing to look for") }
            return s
        }
        switch q.op {
        case "roots": return Answer(data: Data((rule.level == .full ? "/" : home).utf8))
        case "ls": fetchFromCloud(true); return try list(q.path ?? "", rule)
        case "read": fetchFromCloud(true); return try read(try need(q.path), rule)
        case "find": fetchFromCloud(false); return try find(try need(q.text), in: q.path ?? "", rule)
        case "search": fetchFromCloud(false); return try search(try need(q.text), in: q.path ?? "", rule)
        case "ask-write":
            let path = try target(try need(q.path), rule)
            if canWrite(path, rule) { return Answer(data: Data("You may already write there: mac put LOCAL_FILE \(path)".utf8)) }
            throw Denied(kind: .write, path: path, why: q.text ?? "")
        case "put":
            let path = try target(try need(q.path), rule)
            guard canWrite(path, rule) else { throw Denied(kind: .write, path: path, why: q.text ?? "") }
            return try write(body, to: path)
        case "run":
            let command = try need(q.text)
            guard rule.level == .full else { throw Denied(kind: .run, path: command) }
            return try run(command)
        default: throw Failure(text: "unknown request")
        }
    }

    // MARK: What may be seen

    /// Names that are never shown in any folder: keys and accounts.
    private static let keyNames = try! NSRegularExpression(pattern: #"^(\.git|\.ssh|\.aws|\.gnupg|\.kube|\.docker|\.netrc|\.npmrc|\.pypirc|\.pgpass|\.claude\.json.*|auth\.json|\.fnmt|\.afirma|\.putty|\.appstoreconnect|\.android|\.anydesk|\.xauthority|\.serverauth.*|\.[a-z]*_history|\.zsh_sessions|\.viminfo|\.env.*|.*\.env|id_(rsa|dsa|ecdsa|ed25519).*|.*\.(pem|key|p8|p12|pfx|jks|kdbx|keychain|keychain-db|ovpn|mobileprovision)|.*(secret|credential|password|passwd|contrase.a|token|cookies|oauth|certificado|_cert\.).*)$"#, options: .caseInsensitive)
    /// Contents that look like a key, whatever the file is called.
    private static let keyContents = try! NSRegularExpression(pattern: #"-----BEGIN [A-Z ]*PRIVATE KEY-----|\bsk-[A-Za-z0-9_-]{20,}|\b[rs]k_live_[A-Za-z0-9]{16,}|\bgh[pousr]_[A-Za-z0-9]{30,}|\bgithub_pat_[A-Za-z0-9_]{30,}|\bAKIA[0-9A-Z]{16}\b|\bAIza[A-Za-z0-9_-]{35}|\bxox[abprs]-[A-Za-z0-9-]{10,}|\bGOCSPX-[A-Za-z0-9_-]{20,}|\bya29\.[A-Za-z0-9_-]{20,}|(?i:(?:password|passwd|api_?key|secret|access_?token)["']?\s{0,3}[=:]\s{0,3}["']?(?=[^\s"']{0,200}[0-9])[^\s"'<>${}()]{10,200})"#)
    /// Of ~/Library, only where documents live: the rest is app databases, with their open accounts and passwords.
    private static let library: Set<String> = ["obsidian", "mobile documents", "cloudstorage"]

    static func isKeyName(_ n: String) -> Bool {
        let n = n.precomposedStringWithCanonicalMapping
        return keyNames.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)) != nil
    }
    static func holdsKey(_ d: Data) -> Bool {
        guard let s = NSString(data: d, encoding: String.Encoding.isoLatin1.rawValue) else { return true }
        return keyContents.firstMatch(in: s as String, range: NSRange(location: 0, length: s.length)) != nil
    }

    static func isIn(_ p: String, _ folder: String) -> Bool { p == folder || folder == "/" || p.hasPrefix(folder + "/") }
    private static func isIn(_ p: String, any folders: [String]) -> Bool { folders.contains { isIn(p, $0) } }
    private func granted(_ p: String, _ r: MacAccessRule) -> Bool { r.level == .full || Self.isIn(p, any: r.readable) || Self.isIn(p, any: r.writable) }

    /// `p`: a real path.
    func mayRead(_ p: String, _ r: MacAccessRule) -> Bool {
        if granted(p, r) { return true }
        guard Self.isIn(p, home) else { return false }
        let parts = p.dropFirst(home.count).split(separator: "/").map(String.init)
        guard let first = parts.first?.lowercased() else { return true }
        if first == ".config" || (first == "library" && parts.count > 1 && !Self.library.contains(parts[1].lowercased())) { return false }
        return !parts.contains(where: Self.isKeyName)
    }
    private func canWrite(_ p: String, _ r: MacAccessRule) -> Bool { r.level == .full || Self.isIn(p, any: r.writable) }

    // MARK: Paths

    /// From the home folder if relative, without «..» or «.».
    func absolute(_ path: String) -> String {
        var p = path
        if p == "~" || p.hasPrefix("~/") { p = home + p.dropFirst() } else if !p.hasPrefix("/") { p = home + "/" + p }
        return Self.tidy(p)
    }
    static func tidy(_ p: String) -> String {
        var out: [Substring] = []
        for c in p.split(separator: "/") where c != "." { if c == ".." { _ = out.popLast() } else { out.append(c) } }
        return "/" + out.joined(separator: "/")
    }
    static func realPath(_ p: String) -> String? {
        guard let r = realpath(p, nil) else { return nil }
        defer { free(r) }
        return String(cString: r)
    }

    /// Opens first and checks what was opened, so neither a link nor other capitals lead anywhere else.
    private func open(_ path: String, _ rule: MacAccessRule) throws -> (fd: Int32, path: String) {
        let written = absolute(path), real = Self.realPath(written)
        // What is outside gets the same answer whether it exists or not.
        guard [written, real ?? written].contains(where: { Self.isIn($0, home) || granted($0, rule) }) else { throw Denied(kind: .blocked, path: real ?? written) }
        let fd = Darwin.open(written, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            let e = errno
            if e == EPERM { throw Denied(kind: mayRead(real ?? written, rule) ? .system : .blocked, path: real ?? written) }
            throw Failure(text: String(cString: strerror(e)))
        }
        var b = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &b) == 0 else { close(fd); throw Failure(text: "failed") }
        let opened = String(cString: b)
        guard mayRead(opened, rule) else { close(fd); throw Denied(kind: .blocked, path: opened) }
        return (fd, opened)
    }
    private func folder(_ path: String, _ rule: MacAccessRule) throws -> String {
        let f = try open(path, rule)
        defer { close(f.fd) }
        var s = stat()
        guard fstat(f.fd, &s) == 0, s.st_mode & S_IFMT == S_IFDIR else { throw Failure(text: "not a folder") }
        return f.path
    }

    /// Real path of a file to write, which may not exist yet.
    private func target(_ path: String, _ rule: MacAccessRule) throws -> String {
        let p = absolute(path)
        if let r = Self.realPath(p) { return r }
        var s = stat()
        if lstat(p, &s) == 0 { throw Failure(text: "it is a link to something that doesn't exist") }
        let parent = (p as NSString).deletingLastPathComponent
        return ((Self.realPath(parent) ?? parent) as NSString).appendingPathComponent((p as NSString).lastPathComponent)
    }

    // MARK: Reading

    private func contents(_ path: String, _ rule: MacAccessRule) throws -> Answer {
        let f = try open(path, rule)
        let h = FileHandle(fileDescriptor: f.fd, closeOnDealloc: true)
        var s = stat()
        guard fstat(f.fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { throw Failure(text: "not a file") }
        guard s.st_size <= Self.maxFile else { throw Failure(text: "larger than \(Self.maxFile / 1_000_000) MB") }
        let d: Data
        do { d = try h.readToEnd() ?? Data() } catch { throw Failure(text: "it could not be read; it may be only in the cloud, not downloaded to the Mac") }
        if !granted(f.path, rule), Self.holdsKey(d) { throw Denied(kind: .blocked, path: f.path) }
        return Answer(path: f.path, data: d)
    }
    private func read(_ path: String, _ rule: MacAccessRule) throws -> Answer { try contents(path, rule) }

    private func text(_ lines: [String], _ path: String) -> Answer {
        // The Mac may keep accents as separate marks, which programs on Linux take for another name.
        Answer(path: path, data: Data(lines.joined(separator: "\n").precomposedStringWithCanonicalMapping.utf8))
    }

    private func list(_ path: String, _ rule: MacAccessRule) throws -> Answer {
        let base = try folder(path, rule)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: base) else { throw Failure(text: "it could not be read") }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "yyyy-MM-dd HH:mm"
        var out = [base], hidden = 0
        for n in names.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            let p = (base as NSString).appendingPathComponent(n)
            var s = stat()
            guard lstat(p, &s) == 0 else { continue }
            guard mayRead(p, rule), s.st_mode & S_IFMT != S_IFLNK || mayRead(Self.realPath(p) ?? p, rule) else { hidden += 1; continue }
            let dir = s.st_mode & S_IFMT == S_IFDIR
            let size = dir ? "-" : String(s.st_size)
            let when = day.string(from: Date(timeIntervalSince1970: Double(s.st_mtimespec.tv_sec)))
            let space = String(repeating: " ", count: max(1, 13 - size.count))
            out.append("\(when)\(space)\(size)  \(n)\(dir ? "/" : "")")
        }
        if hidden > 0 { out.append("… \(hidden) not shown (keys, accounts and app data); if you need one, read it by its path and the user will be asked") }
        return text(out, base)
    }

    static func plain(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }

    /// Every file and folder under `base` that may be read, without entering other disks or what isn't downloaded.
    private func walk(_ base: String, _ rule: MacAccessRule, _ each: (String, String, Bool) -> Bool) {
        let end = Date().addingTimeInterval(patience)
        guard let root = strdup(base) else { return }
        defer { free(root) }
        var argv: [UnsafeMutablePointer<CChar>?] = [root, nil]
        guard let f = fts_open(&argv, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return }
        defer { fts_close(f) }
        while let e = fts_read(f) {
            if Date() > end { _ = each("… stopped after \(Int(patience)) seconds: look in a smaller folder", "", false); return }
            let kind = Int32(e.pointee.fts_info)
            guard e.pointee.fts_level > 0, kind == FTS_D || kind == FTS_F else { continue }
            let p = String(cString: e.pointee.fts_path), n = (p as NSString).lastPathComponent
            guard mayRead(p, rule), kind == FTS_F || !Self.skipped.contains(n) else { if kind == FTS_D { fts_set(f, e, FTS_SKIP) }; continue }
            if !each(p, n, kind == FTS_D) { return }
        }
    }

    private func find(_ what: String, in path: String, _ rule: MacAccessRule) throws -> Answer {
        let base = try folder(path, rule)
        let words = Self.plain(what).split(whereSeparator: { $0.isWhitespace || "\"\\*".contains($0) }).map(String.init)
        guard !words.isEmpty else { throw Failure(text: "nothing to look for") }
        if Self.isIn(home, base) { return text(try spotlight(words.map { "kMDItemFSName == \"*\($0)*\"cd" }.joined(separator: " && "), in: base, rule, contents: false), base) }
        var out: [String] = [], more = 0
        walk(base, rule) { p, n, dir in
            if n.isEmpty { out.append(p); return false }
            let name = Self.plain(n)
            guard words.allSatisfy({ name.contains($0) }) else { return true }
            if out.count < Self.maxResults { out.append(p + (dir ? "/" : "")) } else { more += 1 }
            return true
        }
        return text(out + (more > 0 ? ["… and \(more) more"] : []), base)
    }

    /// The whole home folder is too big to walk: Spotlight's index answers at once.
    private func spotlight(_ query: String, in base: String, _ rule: MacAccessRule, contents: Bool) throws -> [String] {
        let r = Self.output("/usr/bin/mdfind", ["-onlyin", base, query], seconds: patience)
        if r.late { throw Failure(text: "Spotlight took too long: look in a smaller folder") }
        var out: [String] = []
        for l in String(decoding: r.data, as: UTF8.self).split(separator: "\n") {
            let p = String(l)
            guard Self.skipped.isDisjoint(with: p.split(separator: "/").map(String.init)), mayRead(p, rule), mayRead(Self.realPath(p) ?? p, rule) else { continue }
            if contents, (try? self.contents(p, rule)) == nil { continue }
            out.append(p)
            if out.count == Self.maxResults { return out + ["… there may be more: look in a smaller folder"] }
        }
        return out
    }

    private func search(_ what: String, in path: String, _ rule: MacAccessRule) throws -> Answer {
        let base = try folder(path, rule)
        if Self.isIn(home, base) {
            let t = String(what.map { "\"\\*".contains($0) ? " " : $0 })
            return text(try spotlight("kMDItemTextContent == \"\(t)\"cd", in: base, rule, contents: true), base)
        }
        let rg = (ShellEnv.get().env["PATH"] ?? "").split(separator: ":").map { $0 + "/rg" }.first { FileManager.default.isExecutableFile(atPath: $0) }
        var exe = "/usr/bin/grep", args = ["-rIinF", "--null", "-m", "5"] + Self.skipped.map { "--exclude-dir=" + $0 }
        if let rg {
            exe = rg
            args = ["--no-config", "-inF", "--null", "--no-heading", "--color", "never", "--no-ignore", "--hidden", "-m", "5", "--max-columns", "1000", "--max-columns-preview",
                    "--max-filesize", "20M", "--one-file-system", "--threads", "4"] + Self.skipped.flatMap { ["-g", "!" + $0] }
        }
        args += ["-e", what, "--", base]
        // Through this same program, which first says not to download what is only in the cloud.
        if let me = Bundle.main.executablePath, Bundle.main.bundleIdentifier?.contains("hypercoder") == true { args = [OfflineExec.flag, exe] + args; exe = me }
        var out: [String] = [], clean: [String: Bool] = [:]
        let r = Self.output(exe, args, seconds: patience) { line in
            guard let cut = line.firstIndex(of: 0) else { return true }
            let p = String(decoding: line[..<cut], as: UTF8.self)
            if clean[p] == nil { clean[p] = mayRead(p, rule) && (try? contents(p, rule)) != nil }
            if clean[p] == true { out.append(p + ":" + String(decoding: line[line.index(after: cut)...], as: UTF8.self).prefix(300)) }
            return out.count < Self.maxResults
        }
        if out.count >= Self.maxResults { out.append("… there may be more: look in a smaller folder") }
        else if r.late { out.append("… stopped after \(Int(patience)) seconds: look in a smaller folder") }
        return text(out, base)
    }

    // MARK: Writing and running

    /// Puts it in place at once, and keeps what was there before.
    private func write(_ d: Data, to path: String) throws -> Answer {
        let fm = FileManager.default
        var dir: ObjCBool = false
        let exists = fm.fileExists(atPath: path, isDirectory: &dir)
        if dir.boolValue { throw Failure(text: "it is a folder") }
        var kept = ""
        do {
            let mode = exists ? try fm.attributesOfItem(atPath: path)[.posixPermissions] : nil
            if exists {
                let stamp = DateFormatter()
                stamp.locale = Locale(identifier: "en_US_POSIX"); stamp.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
                let folder = replaced + "/" + stamp.string(from: Date())
                try fm.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                kept = folder + "/" + (path as NSString).lastPathComponent
                try fm.copyItem(atPath: path, toPath: kept)
            }
            try d.write(to: URL(fileURLWithPath: path), options: .atomic)
            if let mode { try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: path) }
        } catch { throw Failure(text: "not written: " + error.localizedDescription) }
        return Answer(path: path, data: Data(("Written: " + path + (kept.isEmpty ? "" : "\nThe previous version is in " + kept)).utf8))
    }

    private func run(_ command: String) throws -> Answer {
        let r = Self.output("/bin/zsh", ["-lc", command], seconds: 600, folder: home, errors: true)
        var d = r.data
        if r.late { d += Data("\n… stopped after 10 minutes\n".utf8) }
        return Answer(data: d, code: r.code)
    }

    private final class Flag: @unchecked Sendable { var on = false }

    /// Runs a program and gives what it prints, up to 20 MB; with `each`, line by line until it says enough.
    private static func output(_ exe: String, _ args: [String], seconds: Double, folder: String? = nil, errors: Bool = false, each: ((Data) -> Bool)? = nil) -> (data: Data, code: Int32, late: Bool) {
        let p = Process(), out = Pipe(), late = Flag()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.environment = ShellEnv.get().env
        if let folder { p.currentDirectoryURL = URL(fileURLWithPath: folder) }
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = errors ? out : FileHandle.nullDevice
        guard (try? p.run()) != nil else { return (Data("could not run".utf8), 127, false) }
        let limit = DispatchWorkItem { late.on = true; p.terminate(); try? out.fileHandleForReading.close() }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: limit)
        var all = Data(), rest = Data()
        let fd = out.fileHandleForReading.fileDescriptor
        var b = [UInt8](repeating: 0, count: 65_536)
        reading: while true {
            let n = Darwin.read(fd, &b, b.count)
            if n <= 0 { break }
            guard let each else {
                all.append(contentsOf: b[..<n])
                if all.count > 20_000_000 { all.append(Data("\n… cut at 20 MB\n".utf8)); break }
                continue
            }
            rest.append(contentsOf: b[..<n])
            while let i = rest.firstIndex(of: 10) {
                let line = Data(rest[rest.startIndex..<i])
                rest = Data(rest[rest.index(after: i)...])
                if !each(line) { break reading }
            }
        }
        if p.isRunning, each != nil || all.count > 20_000_000 { p.terminate() }
        p.waitUntilExit()
        limit.cancel()
        return (all, p.terminationStatus, late.on)
    }

    /// Whether this thread downloads, when it reads it, what is only in iCloud, Dropbox… A search must never do that.
    private func fetchFromCloud(_ on: Bool) {
        _ = setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, on ? IOPOL_MATERIALIZE_DATALESS_FILES_ON : IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
    }
}

/// `Hypercoder --offline-exec <program> …`: becomes that program, which won't download files that are only in the cloud.
enum OfflineExec {
    static let flag = "--offline-exec"
    static func runIfAsked() {
        let a = CommandLine.arguments
        guard a.count > 2, a[1] == flag else { return }
        _ = setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        var argv = a.dropFirst(2).map { strdup($0) } + [nil]
        execv(a[2], &argv)
        exit(127)
    }
}

/// Rules and notices, shared by the threads that answer and the window.
final class MacAccessCore: @unchecked Sendable {
    private let lock = NSLock()
    private var rules: [String: MacAccessRule] = [:]
    private var hosts: [String: String] = [:]
    private var notices: [String: [MacNotice]] = [:]
    private var ignored: Set<String> = []
    /// Commands each session may run one time. Never saved.
    private var once: [String: Set<String>] = [:]
    let files: MacFiles
    let log: String?
    /// A session has a new notice (or an old one once more).
    var onNotice: (@Sendable (String, MacNotice, Bool) -> Void)?

    init(files: MacFiles = MacFiles(), log: String? = NSHomeDirectory() + "/Library/Logs/Hypercoder-mac-access.log") { self.files = files; self.log = log }

    func update(rules: [String: MacAccessRule], hosts: [String: String]) { lock.withLock { self.rules = rules; self.hosts = hosts } }
    func notices(of session: String) -> [MacNotice] { lock.withLock { notices[session] ?? [] } }
    func drop(_ session: String, _ keep: (MacNotice) -> Bool = { _ in false }) { lock.withLock { notices[session] = notices[session]?.filter(keep) } }
    func ignore(_ session: String, _ n: MacNotice) {
        drop(session) { $0.id != n.id }
        lock.withLock { _ = ignored.insert(session + n.id) }
    }

    func allowOnce(_ session: String, _ command: String) { lock.withLock { _ = once[session, default: []].insert(command) } }
    func forgetOnce(_ session: String) { lock.withLock { once[session] = nil } }
    /// Uses up the permission, if there is one for that very command.
    private func takeOnce(_ q: MacRequest) -> Bool {
        guard q.op == "run", let c = q.text else { return false }
        return lock.withLock { once[q.session]?.remove(c) != nil }
    }

    struct Head: Encodable { var ok = false, unknown = false, path = "", size = 0, code: Int32 = 0, error = "" }

    /// `host`: the machine whose tunnel it came through; a session is only answered through its own.
    func answer(_ q: MacRequest, body: Data, from host: String) -> (Head, Data) {
        let (known, rule) = lock.withLock { (hosts[q.session] == host, rules[q.session] ?? MacAccessRule()) }
        guard known else { return (Head(unknown: true, error: "this session is not open in Hypercoder"), Data()) }
        do {
            let once = rule.level != .full && takeOnce(q)
            let a = try files.answer(q, body: body, rule: once ? MacAccessRule(level: .full) : rule)
            note(q, (once ? "allowed once: " : "") + "\(a.data.count) bytes" + (a.code == 0 ? "" : ", exit \(a.code)"))
            return (Head(ok: true, path: a.path.precomposedStringWithCanonicalMapping, size: a.data.count, code: a.code), a.data)
        } catch let d as MacFiles.Denied {
            note(q, "not given: \(d.kind.rawValue) \(d.path)")
            let shown = Self.clean(d.path)
            add(MacNotice(kind: d.kind, path: shown, why: Self.clean(d.why), whole: d.kind == .run && shown.utf8.elementsEqual(d.path.utf8) && shown.count <= 400), to: q.session)
            let said = " The user has been told in Hypercoder, next to this session. Tell them too what you need and why, and don't look for another way."
            switch d.kind {
            case .off: return (Head(error: "access to the Mac is off for this session." + said), Data())
            case .blocked: return (Head(error: "not given: keys, accounts, app data or outside the user's folder." + said), Data())
            case .system: return (Head(error: "macOS itself doesn't let Hypercoder read that." + said), Data())
            case .write: return (Head(error: "this session may not write there; nothing was changed." + said), Data())
            case .run: return (Head(error: "this session may not run commands on the Mac." + said + " They can allow it once: then run exactly the same command."), Data())
            }
        } catch {
            let t = (error as? MacFiles.Failure)?.text ?? "failed"
            note(q, "failed: " + t)
            return (Head(error: t), Data())
        }
    }

    func example(_ n: MacNotice, _ session: String) { add(n, to: session) }

    /// It is shown to you and comes from another machine: one line, and not too long.
    private static func clean(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : $0 }).prefix(1000))
    }

    private func add(_ n: MacNotice, to session: String) {
        let new: (MacNotice, Bool)? = lock.withLock {
            guard !ignored.contains(session + n.id) else { return nil }
            var list = notices[session] ?? [], n = n
            let old = list.firstIndex { $0.id == n.id }
            if let old {
                n.count = list[old].count + 1
                if n.why.isEmpty { n.why = list[old].why }
                list.remove(at: old)
            }
            list.insert(n, at: 0)
            notices[session] = Array(list.prefix(30))
            return (n, old == nil)
        }
        if let new { onNotice?(session, new.0, new.1) }
    }

    private func note(_ q: MacRequest, _ result: String) {
        guard let log else { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var parts: [String] = [f.string(from: Date()), String(q.session.prefix(8)), q.op]
        for p in [q.path, q.text] { if let p, !p.isEmpty { parts.append(Self.clean(p)) } }
        let line = parts.joined(separator: " · ") + " → " + result + "\n"
        lock.withLock {
            // Two files at most of 5 MB.
            if let s = try? FileManager.default.attributesOfItem(atPath: log)[.size] as? Int, s > 5_000_000 { rename(log, log + ".1") }
            let fd = open(log, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
            guard fd >= 0 else { return }
            _ = Array(line.utf8).withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            close(fd)
        }
    }

    // MARK: One conversation

    /// A line with the request, then its file if it has one; back, a line with the result and its data.
    func serve(_ fd: Int32, from host: String) {
        defer { close(fd) }
        var on: Int32 = 1, wait = timeval(tv_sec: 120, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var d = Data(), b = [UInt8](repeating: 0, count: 65_536)
        while d.firstIndex(of: 10) == nil {
            let n = read(fd, &b, b.count)
            guard n > 0, d.count < 1_000_000 else { return }
            d.append(contentsOf: b[..<n])
        }
        let cut = d.firstIndex(of: 10)!
        var body = Data(d[d.index(after: cut)...])
        var head = Head(error: "bad request"), out = Data()
        if let q = try? JSONDecoder().decode(MacRequest.self, from: d[..<cut]), (0...MacFiles.maxFile).contains(q.size ?? 0) {
            while body.count < q.size ?? 0 {
                let n = read(fd, &b, b.count)
                guard n > 0 else { return } // cut halfway: nothing is written
                body.append(contentsOf: b[..<n])
            }
            (head, out) = answer(q, body: body, from: host)
        }
        guard var reply = try? JSONEncoder().encode(head) else { return }
        reply.append(10); reply.append(out)
        reply.withUnsafeBytes { p in
            var sent = 0
            while sent < p.count {
                let n = Darwin.write(fd, p.baseAddress! + sent, p.count - sent)
                if n <= 0 { return }
                sent += n
            }
        }
    }
}

/// The connection with one machine: it stays while a session of yours is open there, and comes back by itself.
final class MacBridge: @unchecked Sendable {
    static let folder = "Hypercoder-remote-mac/.mac"
    let host: String
    private let core: MacAccessCore
    private let state: @Sendable (Bool) -> Void
    private let lock = NSLock()
    private var stopped = false
    private var ssh: Process?
    private let dir: String
    private let turns = DispatchSemaphore(value: 16)

    init(host: String, core: MacAccessCore, state: @escaping @Sendable (Bool) -> Void) {
        self.host = host; self.core = core; self.state = state
        dir = NSTemporaryDirectory() + "hc-" + UUID().uuidString.prefix(8)
    }
    private var over: Bool { lock.withLock { stopped } }

    func start() {
        guard let fd = listen() else { return }
        Thread.detachNewThread { [self] in
            while !over {
                var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                guard poll(&p, 1, 1000) > 0 else { continue }
                let c = accept(fd, nil, nil)
                guard c >= 0 else { continue }
                _ = fcntl(c, F_SETFD, FD_CLOEXEC)
                turns.wait()
                Thread.detachNewThread { [self] in core.serve(c, from: host); turns.signal() }
            }
            close(fd)
            try? FileManager.default.removeItem(atPath: dir)
        }
        Thread.detachNewThread { [self] in
            var pause = 5
            while !over {
                if connect() { pause = 5 } else { pause = min(60, pause * 2) }
                for _ in 0..<pause where !over { sleep(1) }
            }
        }
    }

    func stop() {
        let p = lock.withLock { stopped = true; return ssh }
        if let p, p.isRunning { p.terminate() }
    }

    private func listen() -> Int32? {
        guard mkdir(dir, 0o700) == 0 else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let path = Array((dir + "/s").utf8)
        guard fd >= 0, path.count < MemoryLayout.size(ofValue: a.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: path) }
        let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard ok == 0, Darwin.listen(fd, 16) == 0 else { close(fd); return nil }
        return fd
    }

    /// How you usually reach that machine, without the port forwardings of your configuration.
    static func options(_ config: String) -> [String] {
        let kept: Set<String> = ["hostname", "user", "port", "identityfile", "identityagent", "identitiesonly", "certificatefile", "proxycommand", "proxyjump", "hostkeyalias",
                                 "userknownhostsfile", "globalknownhostsfile", "usekeychain", "addkeystoagent", "stricthostkeychecking", "kexalgorithms", "hostkeyalgorithms",
                                 "pubkeyacceptedalgorithms", "ciphers", "macs", "addressfamily", "bindaddress"]
        var out = ["-F", "none"]
        for l in config.split(separator: "\n") {
            let p = l.split(separator: " ", maxSplits: 1).map(String.init)
            if p.count == 2, kept.contains(p[0]), p[1] != "none" { out += ["-o", p[0] + "=" + p[1]] }
        }
        for o in ["BatchMode=yes", "ExitOnForwardFailure=yes", "ConnectTimeout=15", "ServerAliveInterval=15", "ServerAliveCountMax=3"] { out += ["-o", o] }
        return out
    }

    /// Connects and stays until it is lost; false if it couldn't.
    private func connect() -> Bool {
        guard let config = Self.say("/usr/bin/ssh", ["-G", host]) else { return false }
        let options = Self.options(config), d = Self.folder
        // Puts the `mac` command there.
        let put = "umask 077; mkdir -p ~/\(d) && cd ~/\(d) && cat > mac.$$ && chmod 700 mac.$$ && mv mac.$$ mac && pwd"
        guard !over, let there = Self.say("/usr/bin/ssh", options + [host, put], input: Data(Self.client.utf8))?.split(separator: "\n").last, there.hasPrefix("/") else { return false }
        let sock = "\(there)/\(UUID().uuidString.prefix(8)).sock"
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        // It ends there when its input does, so nothing is left behind even if Hypercoder is killed.
        p.arguments = options + ["-T", "-R", "\(sock):\(dir)/s", host, "echo ready; cat >/dev/null; rm -f \(Remote.quote(sock))"]
        p.environment = ShellEnv.get().env
        p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        _ = fcntl(i.fileHandleForWriting.fileDescriptor, F_SETFD, FD_CLOEXEC)
        guard lock.withLock({ if stopped { return false }; ssh = p; return (try? p.run()) != nil }) else { return false }
        let ready = String(decoding: o.fileHandleForReading.availableData, as: UTF8.self).contains("ready")
        if ready { state(true) }
        p.waitUntilExit()
        try? i.fileHandleForWriting.close()
        if ready { state(false) }
        return ready
    }

    private static func say(_ exe: String, _ args: [String], input: Data? = nil) -> String? {
        final class Box: @unchecked Sendable { var out: String? }
        let done = DispatchSemaphore(value: 0), box = Box()
        Remote.run(exe, args, input: input) { box.out = $0; done.signal() }
        done.wait()
        return box.out
    }

    /// The `mac` command of the server (Python 3, nothing to install).
    static let client = #"""
    #!/usr/bin/env python3
    """Uses the files of the user's Mac from this server. Written by Hypercoder; changes here are lost.

      mac ls [FOLDER]              what is in a folder
      mac find WORDS [FOLDER]      files and folders by name, ignoring accents and case
      mac search TEXT [FOLDER]     files that contain a text (whole phrase, ignoring case)
      mac read FILE                prints a text file
      mac get FILE...              copies files to ./from-mac/ here and prints their paths (PDFs, images...)
      mac put FILE MAC_FILE        writes a file of this server on the Mac, if the user allows it
      mac ask-write MAC_FILE WHY   asks the user to let you write that file
      mac run COMMAND              runs a command on the Mac, if the user allows it

    Paths are those of the Mac; a relative one starts at the user's home folder there. Quote paths with spaces.
    Look in the smallest folder you can: in the whole home folder, search gives only file names.
    What you are not given is shown to the user, who can allow it. Tell them too, and do not look for another way.
    """
    import glob, json, os, socket, subprocess, sys

    HERE = os.path.dirname(os.path.realpath(__file__))


    def session():
        if os.environ.get("HYPERCODER_SESSION"):
            return os.environ["HYPERCODER_SESSION"]
        try:
            n = subprocess.run(["tmux", "display-message", "-p", "#S"], capture_output=True, text=True, timeout=5).stdout.strip()
        except (OSError, subprocess.SubprocessError):
            n = ""
        if not n.startswith("hc-"):
            sys.exit("mac: this only works inside a session opened from Hypercoder")
        return n[3:]


    def ask(body=b"", **q):
        q.update(session=session(), size=len(body))
        unknown = False
        for path in sorted(glob.glob(HERE + "/*.sock"), key=lambda p: -os.lstat(p).st_mtime if os.path.lexists(p) else 0):
            s = socket.socket(socket.AF_UNIX)
            s.settimeout(660)
            try:
                s.connect(path)
            except (ConnectionRefusedError, FileNotFoundError):
                try:
                    os.unlink(path)  # left by a connection that was lost
                except OSError:
                    pass
                continue
            except OSError as e:
                sys.exit("mac: this program may not use the connection with the Mac (%s); it may need permission to run outside its sandbox" % e.strerror)
            try:
                s.sendall(json.dumps(q).encode() + b"\n" + body)
                f = s.makefile("rb")
                line = f.readline()
                if not line:
                    continue
                head = json.loads(line)
                if head["unknown"]:
                    unknown = True
                    continue
                d = f.read(head["size"])
            except (OSError, ValueError):
                sys.exit("mac: the connection was cut; try again")
            if not head["ok"]:
                sys.exit("mac: " + head["error"])
            if len(d) != head["size"]:
                sys.exit("mac: the connection was cut; try again")
            return head, d
        if unknown:
            sys.exit("mac: this session is not open in Hypercoder on the Mac")
        sys.exit("mac: the Mac is not connected (asleep, offline, or Hypercoder is closed)")


    def main():
        a = sys.argv[1:]
        op, n = (a[0] if a else ""), len(a)
        code = 0
        if op == "ls" and n <= 2:
            d = ask(op=op, path=a[1] if n > 1 else "")[1]
        elif op in ("find", "search") and n in (2, 3):
            d = ask(op=op, text=a[1], path=a[2] if n > 2 else "")[1] or b"(nothing found)"
        elif op == "read" and n == 2:
            d = ask(op=op, path=a[1])[1]
            if b"\0" in d[:8192]:
                sys.exit("mac: not a text file; use: mac get FILE")
        elif op == "get" and n > 1:
            for p in a[1:]:
                head, d = ask(op="read", path=p)
                to = os.path.join(os.getcwd(), "from-mac", head["path"].lstrip("/"))
                os.makedirs(os.path.dirname(to), exist_ok=True)
                with open(to, "wb") as f:
                    f.write(d)
                print(to)
            return
        elif op == "put" and n == 3:
            with open(a[1], "rb") as f:
                d = ask(f.read(), op=op, path=a[2])[1]
        elif op == "ask-write" and n >= 3:
            d = ask(op=op, path=a[1], text=" ".join(a[2:]))[1]
        elif op == "run" and n >= 2:
            head, d = ask(op=op, text=" ".join(a[1:]))
            code = head["code"]
        else:
            sys.exit(__doc__)
        sys.stdout.buffer.write(d + (b"" if d.endswith(b"\n") or not d else b"\n"))
        sys.stdout.flush()
        sys.exit(code)


    main()
    """#

    /// What the agent there is told, once, when its session starts.
    static let guide = """
        This session runs on a server, but the user works on a Mac. Files of the user's Mac are not here: use the command ~/\(folder)/mac \
        (without arguments it explains itself) to list, find, search, read and copy them. Projects, notes and documents the user mentions \
        may be there. Whether this session may read the Mac, write on it or run commands there is the user's choice in Hypercoder, and may \
        change at any moment. If something is not given, say in your answer, in bold and first, what you need from the Mac and why; the user \
        sees a notice and can allow it. Never look for another way around it. Keep what you create inside the folder of this session.
        """
}
