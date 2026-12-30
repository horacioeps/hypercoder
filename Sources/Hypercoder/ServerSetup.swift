import Foundation

// WHAT A NEW SESSION ON A SERVER FINDS THERE: the project cloned from its git remote in the session's folder and, for Claude, your
// rules (~/.claude/CLAUDE.md and the files it brings in), your skills and what Claude remembers of the project. Only what changed
// travels. What was edited there by hand is left as it is, what is replaced is kept, and files with keys are not taken. What Claude
// learns there comes back to this Mac's memory of the project.
//
// It runs in the session's terminal before connecting (`Hypercoder --prepare-server <what>`), so you see how it goes.

struct ServerSetup: Codable {
    var id = "", host = "", project = "", folder = ""
    var copies = true, clones = true

    /// What was done, for the right panel.
    struct Report: Codable, Equatable {
        var cloned: String?
        var notCloned: String?
        /// Files changed on this Mac and commits not pushed: the clone doesn't have them.
        var uncommitted = 0, unpushed = 0
        var copied: Int?
        var memories = 0
        /// Edited on the server: not replaced.
        var kept: [String] = []
        /// Not taken because they seem to hold a key.
        var keys: [String] = []
        var failed: String?
    }

    static let flag = "--prepare-server"
    static let reports = NSHomeDirectory() + "/Library/Application Support/Hypercoder/ServerSetup"
    static func report(_ id: String) -> Report? {
        (try? Data(contentsOf: URL(fileURLWithPath: reports + "/\(id).json"))).flatMap { try? JSONDecoder().decode(Report.self, from: $0) }
    }

    /// Memory of a project there, shared by all its sessions.
    static func memoryFolder(_ dir: String) -> String? {
        let p = dir.split(separator: "/")
        return p.count == 3 && p[0] == Remote.root ? "\(p[0])/\(p[1])/memory" : nil
    }

    static func runIfAsked() {
        let a = CommandLine.arguments
        guard a.count == 3, a[1] == flag else { return }
        AppLanguage.prepare()
        guard let d = Data(base64Encoded: a[2]), let s = try? JSONDecoder().decode(ServerSetup.self, from: d) else { exit(0) }
        exit(s.run())
    }

    private func say(_ s: String) { print(s); fflush(stdout) }

    /// 255, as ssh, when there is no connection: it is tried again.
    private func run() -> Int32 {
        var r = Report()
        say(tr("Preparing the session on \(host)…"))
        guard ServerFiles.ssh(host, "true") != nil else { return 255 }
        if clones { clone(&r) }
        if copies {
            say(tr("Taking your rules, skills and memory…"))
            do {
                try ServerFiles(host: host).take(project: project, dir: folder, &r)
                say("  " + (r.copied == 0 ? tr("Already up to date.") : tr("\(r.copied ?? 0) files copied.")))
            } catch { r.failed = (error as? ServerFiles.Failure)?.text ?? error.localizedDescription; say("  " + (r.failed ?? "")) }
        }
        try? FileManager.default.createDirectory(atPath: Self.reports, withIntermediateDirectories: true)
        try? JSONEncoder().encode(r).write(to: URL(fileURLWithPath: Self.reports + "/\(id).json"), options: .atomic)
        return 0
    }

    // MARK: The project

    /// Without the name or password it may carry; nil if a server couldn't reach it.
    static func address(_ remote: String) -> String? {
        let u = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        if u.hasPrefix("https://"), var c = URLComponents(string: u), c.host != nil { c.user = nil; c.password = nil; return c.string }
        if u.hasPrefix("ssh://") || u.range(of: #"^[A-Za-z0-9_.-]+@[A-Za-z0-9.-]+:[^:]+$"#, options: .regularExpression) != nil { return u }
        return nil
    }
    /// The same repository over HTTPS, for a server whose SSH key GitHub doesn't know.
    static func overHTTPS(_ a: String) -> String {
        a.hasPrefix("git@github.com:") ? "https://github.com/" + a.dropFirst(15) : a.hasPrefix("ssh://git@github.com/") ? "https://github.com/" + a.dropFirst(21) : a
    }

    private func git(_ args: String...) -> String? { Self.git(project, args) }
    /// Branch, files changed and commits not pushed of a project of this Mac; nil if it has no repository to clone.
    static func pending(_ project: String) -> (branch: String, uncommitted: Int, unpushed: Int)? {
        guard let top = git(project, ["rev-parse", "--show-toplevel"]), MacFiles.realPath(top) == MacFiles.realPath(project),
              git(project, ["remote", "get-url", "origin"]).flatMap(address) != nil else { return nil }
        return (git(project, ["symbolic-ref", "--short", "HEAD"]) ?? "", git(project, ["status", "--porcelain"])?.split(separator: "\n").count ?? 0,
                git(project, ["rev-list", "--count", "HEAD", "--not", "--remotes=origin"]).flatMap(Int.init) ?? 0)
    }
    static func git(_ project: String, _ args: [String]) -> String? {
        ServerFiles.program("/usr/bin/git", ["-C", project] + args).map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private func clone(_ r: inout Report) {
        guard let top = git("rev-parse", "--show-toplevel") else { r.notCloned = tr("the project is not a git repository"); return }
        guard MacFiles.realPath(top) == MacFiles.realPath(project) else { r.notCloned = tr("the project is only part of a git repository"); return }
        guard let url = git("remote", "get-url", "origin").flatMap(Self.address) else { r.notCloned = tr("the project has no remote repository"); return }
        guard let mine = Self.pending(project) else { return }
        let branch = mine.branch
        (r.uncommitted, r.unpushed) = (mine.uncommitted, mine.unpushed)
        say(tr("Cloning the project…"))
        let words = [folder, url, Self.overHTTPS(url), branch, git("config", "--local", "user.name") ?? "", git("config", "--local", "user.email") ?? ""].map(Remote.quote).joined(separator: " ")
        let p = Process(), i = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        p.arguments = RemoteFiles.connection + [host, "bash -l -s -- " + words]
        p.environment = ShellEnv.get().env
        p.standardInput = i
        guard (try? p.run()) != nil else { return }
        i.fileHandleForWriting.write(Data(Self.cloneScript.utf8))
        try? i.fileHandleForWriting.close()
        p.waitUntilExit()
        switch p.terminationStatus {
        case 0: r.cloned = branch.isEmpty ? "HEAD" : branch
        case 3: r.notCloned = tr("the folder there already had files")
        default: r.notCloned = tr("the server could not download it: check its access to the repository")
        }
        if let n = r.notCloned { say("  " + tr("Not cloned: \(n).")) }
        if r.cloned != nil, r.uncommitted + r.unpushed > 0 { say("  " + tr("This Mac has changes that are not in the repository, so they are not there.")) }
    }

    static let cloneScript = Remote.makeFolder + "\n" + Remote.guideFunction + "\n" + #"""
    make_folder "$1"
    d="$HOME/$1"
    { [ -L "$d" ] || [ -n "$(ls -A "$d")" ]; } && exit 3
    export GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes"
    get() {
      [ -n "$2" ] && git clone --progress --branch "$2" -- "$1" "$d" </dev/null && return
      git clone --progress -- "$1" "$d" </dev/null
    }
    get "$2" "$4" || { [ "$2" != "$3" ] && get "$3" "$4"; } || exit 4
    cd "$d" || exit 4
    [ -n "$5" ] && git config user.name "$5"
    [ -n "$6" ] && git config user.email "$6"
    # Codex and Cursor read it here; git doesn't see it.
    [ -e AGENTS.md ] || [ -L AGENTS.md ] || { guide > AGENTS.md; echo /AGENTS.md >> .git/info/exclude; }
    exit 0
    """#
}

/// Your files on a server, and the memory that comes back.
struct ServerFiles {
    struct Failure: Error { let text: String }
    let host: String
    var home = NSHomeDirectory()
    var replaced = NSHomeDirectory() + "/Library/Application Support/Hypercoder/Replaced"
    /// Runs the script there with that action and input.
    var ask: (String, Data) -> Data?

    init(host: String) {
        self.host = host
        ask = { action, input in Self.ssh(host, "python3 -c \"$(echo \(Data(Self.script.utf8).base64EncodedString()) | base64 -d)\" \(action)", input) }
    }

    static func ssh(_ host: String, _ command: String, _ input: Data = Data()) -> Data? { program("/usr/bin/ssh", RemoteFiles.connection + [host, command], input) }
    static func program(_ exe: String, _ args: [String], _ input: Data = Data()) -> Data? {
        final class Box: @unchecked Sendable { var out: Data? }
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.environment = ShellEnv.get().env
        p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let w = i.fileHandleForWriting
        _ = fcntl(w.fileDescriptor, F_SETNOSIGPIPE, 1)
        // The connection that stays open for the next question must not hold this one's input.
        _ = fcntl(w.fileDescriptor, F_SETFD, FD_CLOEXEC)
        // A thread of its own: with many of these waiting at once, the shared ones may never get to it.
        Thread.detachNewThread { try? w.write(contentsOf: input); try? w.close() }
        let d = o.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? d : nil
    }

    // MARK: What is taken

    /// Claude's name for a folder's data.
    static func slug(_ path: String) -> String { String(decoding: path.precomposedStringWithCanonicalMapping.utf16.map { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) ? $0 : 45 }, as: UTF16.self) }

    private static let skipped: Set<String> = [".git", ".trash", "synced", "node_modules", "__pycache__", ".venv", "venv", ".DS_Store"]
    private static func isKeyFile(_ n: String) -> Bool {
        n.range(of: #"^(\.env(\.(?!example|template).*)?|.*\.(env|pem|key|p8|p12|pfx|kdbx)|id_(rsa|dsa|ecdsa|ed25519)|\.netrc|auth\.json|(client_)?secrets?.*\.json|token\.json|cookies.*)$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Rules and skills: paths from the home folder.
    func ownFiles() -> [String] {
        var out: [String] = [], seen = Set<String>()
        func rules(_ p: String, _ hops: Int) {
            guard p.hasPrefix(home + "/"), seen.insert(p).inserted, let t = try? String(contentsOfFile: p, encoding: .utf8) else { return }
            out.append(String(p.dropFirst(home.count + 1)))
            guard hops < 5 else { return }
            for l in t.split(separator: "\n") where l.hasPrefix("@") {
                let n = l.dropFirst().trimmingCharacters(in: .whitespaces)
                let q = n.hasPrefix("~/") ? home + n.dropFirst() : n.hasPrefix("/") ? n : (p as NSString).deletingLastPathComponent + "/" + n
                rules(MacFiles.tidy(q), hops + 1)
            }
        }
        rules(home + "/.claude/CLAUDE.md", 0)
        func folder(_ rel: String, _ depth: Int) {
            for n in ((try? FileManager.default.contentsOfDirectory(atPath: home + "/" + rel)) ?? []).sorted() where !Self.skipped.contains(n) {
                var dir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: "\(home)/\(rel)/\(n)", isDirectory: &dir) else { continue }
                if !dir.boolValue { if depth > 0 { out.append("\(rel)/\(n)") } } else if depth < 12 { folder("\(rel)/\(n)", depth + 1) }
            }
        }
        folder(".claude/skills", 0)
        return out
    }

    func memoryHere(_ project: String) -> String { home + "/.claude/projects/" + Self.slug(MacFiles.realPath(project) ?? project) + "/memory" }

    private struct Plan: Decodable { var need: [String] = [], kept: [String] = [] }
    private struct Item: Codable { var data = "", mode = 0o644, mtime = 0.0 }

    /// First brings back what is new there, then takes what changed here.
    func take(project: String, dir: String, _ r: inout ServerSetup.Report) throws {
        let here = memoryHere(project), there = ServerSetup.memoryFolder(dir)
        if let there { _ = try bring(to: here, from: there) }
        var paths: [String: String] = [:] // there → here
        for p in ownFiles() { paths[p.precomposedStringWithCanonicalMapping] = home + "/" + p }
        if let there { for n in Self.notes(here) { paths["\(there)/\(n)"] = "\(here)/\(n)"; r.memories += 1 } }
        var sums: [String: [String: Double]] = [:], items: [String: Item] = [:]
        for (p, full) in paths {
            guard let d = FileManager.default.contents(atPath: full), d.count < 10_000_000 else { continue }
            if Self.isKeyFile((p as NSString).lastPathComponent) || MacFiles.holdsKey(d) { r.keys.append(p); continue }
            let a = try? FileManager.default.attributesOfItem(atPath: MacFiles.realPath(full) ?? full)
            let i = Item(data: d.base64EncodedString(), mode: a?[.posixPermissions] as? Int ?? 0o644, mtime: (a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
            items[p] = i
            sums[p] = [Self.sum(d): i.mtime]
        }
        guard let o = ask("plan", try JSONEncoder().encode(sums)), let plan = try? JSONDecoder().decode(Plan.self, from: o) else {
            throw Failure(text: tr("The rules, skills and memory could not be taken. The server needs Python 3."))
        }
        if !plan.need.isEmpty {
            let send = items.filter { Set(plan.need).contains($0.key) }
            guard ask("put", try JSONEncoder().encode(send)) != nil else { throw Failure(text: tr("The rules, skills and memory could not be taken. The server needs Python 3.")) }
        }
        r.copied = plan.need.count
        r.kept = plan.kept.sorted()
        r.keys.sort()
    }

    static func sum(_ d: Data) -> String { SHA.hex(d) }

    /// Notes of a memory folder.
    static func notes(_ folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter(isNote).sorted()
    }
    static func isNote(_ n: String) -> Bool { n.hasSuffix(".md") && !n.hasPrefix(".") && !n.contains("/") && n.count < 200 }

    // MARK: What comes back

    private struct Back: Decodable { let data: String; let base: String? }

    /// Notes written or changed there since they were last taken; gives how many came.
    @discardableResult
    func bring(to here: String, from there: String) throws -> Int {
        guard let o = ask("back", Data(there.utf8)), let list = try? JSONDecoder().decode([String: Back].self, from: o) else { throw Failure(text: tr("The memory of the server could not be read.")) }
        let fm = FileManager.default
        var taken: [String: String] = [:], came: [String] = [], index = ""
        for (n, b) in list.sorted(by: { $0.key < $1.key }) {
            guard Self.isNote(n), let d = Data(base64Encoded: b.data), d.count < 500_000, !MacFiles.holdsKey(d) else { continue }
            if n == "MEMORY.md" { index = String(decoding: d, as: UTF8.self); continue }
            try fm.createDirectory(atPath: here, withIntermediateDirectories: true)
            let to = here + "/" + n, mine = fm.contents(atPath: to)
            if mine == d { taken[n] = Self.sum(d); continue }
            if let mine, Self.sum(mine) != b.base {
                // Changed in both places: the one from there goes apart.
                let apart = "\((n as NSString).deletingPathExtension)--\(Remote.folder(for: host)).md"
                if fm.contents(atPath: here + "/" + apart) == d { continue }
                try keep(here + "/" + apart)
                try d.write(to: URL(fileURLWithPath: here + "/" + apart), options: .atomic)
                index += "\n- [\(apart)](\(apart)) — another version of \(n), changed on \(host)"
                came.append(apart)
                continue
            }
            try keep(to)
            try d.write(to: URL(fileURLWithPath: to), options: .atomic)
            taken[n] = Self.sum(d)
            came.append(n)
        }
        if !came.isEmpty {
            let file = here + "/MEMORY.md", old = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
            let new = Self.joined(old, index, only: Set(came))
            if new != old { try keep(file); try new.write(toFile: file, atomically: true, encoding: .utf8) }
        }
        if !taken.isEmpty { _ = ask("taken", try JSONEncoder().encode(Dictionary(uniqueKeysWithValues: taken.map { ("\(there)/\($0.key)", $0.value) }))) }
        return came.count
    }

    private func keep(_ path: String) throws {
        guard FileManager.default.fileExists(atPath: path) else { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
        let folder = replaced + "/" + f.string(from: Date())
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.copyItem(atPath: path, toPath: folder + "/" + (path as NSString).lastPathComponent)
    }

    /// The index with the lines of `other` for those notes, unless it already names them.
    static func joined(_ mine: String, _ other: String, only notes: Set<String>) -> String {
        var out = mine
        for l in other.split(separator: "\n") where l.hasPrefix("- ") {
            guard let n = notes.first(where: { l.contains("(\($0))") }), !out.contains("(\(n))") else { continue }
            if !out.isEmpty, !out.hasSuffix("\n") { out += "\n" }
            out += l + "\n"
        }
        return out
    }

    /// Runs there. `copied.json` says how each file was when it was last the same on both sides.
    static let script = #"""
    import base64, hashlib, json, os, re, sys, time
    HOME = os.path.expanduser("~")
    ROOT = HOME + "/Hypercoder-remote-mac"
    STATE = ROOT + "/.mac/copied.json"
    os.umask(0o077)
    os.makedirs(ROOT + "/.mac", exist_ok=True)


    def full(p):
        q = os.path.normpath(HOME + "/" + p)
        if not q.startswith(HOME + "/"):
            sys.exit("bad path")
        return q


    def read(p):
        try:
            with open(p, "rb") as f:
                return f.read()
        except OSError:
            return None


    def save(p, d, mode=0o600, mtime=None):
        os.makedirs(os.path.dirname(p), exist_ok=True)
        p = os.path.realpath(p)
        t = "%s.%d.hc" % (p, os.getpid())
        with open(t, "wb") as f:
            f.write(d)
        os.chmod(t, mode)
        if mtime:
            os.utime(t, (mtime, mtime))
        os.replace(t, p)


    def sha(d):
        return hashlib.sha256(d).hexdigest()


    def index(p):
        return p.startswith("Hypercoder-remote-mac/") and p.endswith("/memory/MEMORY.md")


    def names(line):
        return set(re.findall(r"\(([^()]+\.md)\)", line))


    state = json.loads(read(STATE) or b"{}")
    what, given = sys.argv[1], sys.stdin.buffer.read()
    out = {}
    if what == "plan":
        need, kept = [], []
        for p, v in json.loads(given).items():
            (h, mtime), = v.items()
            d = read(full(p))
            if d is None:
                need.append(p)
            elif sha(d) == h:
                state[p] = h
            elif index(p):
                if state.get(p) != h:
                    need.append(p)
            elif p in state:
                (need if state[p] == sha(d) else kept).append(p)
            else:
                (kept if os.stat(full(p)).st_mtime > mtime else need).append(p)
        out = {"need": need, "kept": kept}
    elif what == "put":
        old = ROOT + "/.mac/replaced/" + time.strftime("%Y-%m-%d %H.%M.%S")
        for p, i in json.loads(given).items():
            f, d = full(p), base64.b64decode(i["data"])
            was = read(f)
            if was is not None and was != d:
                save(old + "/" + p, was)
            state[p] = sha(d)
            if index(p) and was is not None:
                # What only this server's notes say stays.
                has = names(d.decode("utf-8", "replace"))
                more = [l for l in was.decode("utf-8", "replace").splitlines() if l.startswith("- ") and names(l) and not names(l) & has
                        and all(os.path.exists(os.path.dirname(f) + "/" + n) for n in names(l))]
                if more:
                    d = d.rstrip(b"\n") + ("\n" + "\n".join(more) + "\n").encode()
            save(f, d, i["mode"] & 0o777, i["mtime"])
    elif what == "back":
        folder = given.decode()
        if os.path.isdir(full(folder)):
            for n in sorted(os.listdir(full(folder))):
                p = folder + "/" + n
                d = read(full(p)) if n.endswith(".md") and not n.startswith(".") else None
                if d is not None and len(d) < 500000 and state.get(p) != sha(d):
                    out[n] = {"data": base64.b64encode(d).decode(), "base": state.get(p)}
    elif what == "taken":
        state.update(json.loads(given))
    save(STATE, json.dumps(state).encode())
    print(json.dumps(out))
    """#
}
