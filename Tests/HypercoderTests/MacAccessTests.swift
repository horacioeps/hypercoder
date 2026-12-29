import Foundation
import Testing
@testable import Hypercoder

@Suite struct MacAccessTests {
    let base: String, home: String, files: MacFiles
    let read = MacAccessRule(level: .read), full = MacAccessRule(level: .full)

    init() throws {
        base = MacFiles.realPath(NSTemporaryDirectory())! + "/hc-test-" + UUID().uuidString.prefix(8)
        home = base + "/me"
        let fm = FileManager.default
        for d in ["Notes", "Notes/.git", ".ssh", ".config/weather", "Library/Cookies", "Library/Obsidian/Vault", "Tools"] { try fm.createDirectory(atPath: home + "/" + d, withIntermediateDirectories: true) }
        try fm.createDirectory(atPath: base + "/other", withIntermediateDirectories: true)
        for (p, t) in ["me/Notes/Año nuevo.md": "Water the garden\n", "me/Notes/.env": "A=1", "me/Notes/plan.md": "garden\nAPI_KEY=\"abc123def456ghi\"\n", "me/Notes/.git/config": "x", "me/.ssh/config": "x",
                       "me/.config/weather/key.ini": "k", "me/Library/Cookies/c": "x", "me/Library/Obsidian/Vault/day.md": "garden day\n", "other/f.txt": "outside"] {
            try t.write(toFile: base + "/" + p, atomically: true, encoding: .utf8)
        }
        try fm.createSymbolicLink(atPath: home + "/Notes/link", withDestinationPath: base + "/other/f.txt")
        try fm.createSymbolicLink(atPath: home + "/Notes/harmless.txt", withDestinationPath: ".env")
        files = MacFiles(home: home, replaced: base + "/replaced")
    }
    private func clean() { try? FileManager.default.removeItem(atPath: base) }

    /// What it answers, or why it doesn't.
    private func ask(_ op: String, _ path: String? = nil, _ text: String? = nil, _ rule: MacAccessRule, body: String = "") -> String {
        do { return String(decoding: try files.answer(MacRequest(op: op, path: path, text: text), body: Data(body.utf8), rule: rule).data, as: UTF8.self) }
        catch let d as MacFiles.Denied { return "denied " + d.kind.rawValue + " " + d.path.replacingOccurrences(of: base, with: "") }
        catch { return "failed " + ((error as? MacFiles.Failure)?.text ?? "?") }
    }

    @Test func offGivesNothing() {
        defer { clean() }
        for op in ["ls", "read", "find", "search", "put", "roots", "ask-write"] { #expect(ask(op, "Notes/plan.md", "x", MacAccessRule()) == "denied off Notes/plan.md") }
    }
    @Test func readingStaysInTheHomeFolder() {
        defer { clean() }
        #expect(ask("read", "Notes/Año nuevo.md", nil, read) == "Water the garden\n")
        #expect(ask("read", "~/Library/Obsidian/Vault/day.md", nil, read) == "garden day\n")
        #expect(ask("read", "../other/f.txt", nil, read) == "denied blocked /other/f.txt")
        #expect(ask("read", base + "/other/f.txt", nil, read) == "denied blocked /other/f.txt")
        #expect(ask("read", base + "/other/none", nil, read) == "denied blocked /other/none")
        #expect(ask("read", "Notes/link", nil, read) == "denied blocked /other/f.txt")
        #expect(ask("read", home + "x", nil, read).hasPrefix("denied blocked"))
        #expect(ask("read", "Notes", nil, read) == "failed not a file")
        #expect(ask("read", "Notes/none", nil, read) == "failed No such file or directory")
        #expect(ask("erase", "Notes", nil, read) == "failed unknown request")
        #expect(ask("read", "Notes\0", nil, read) == "failed bad request")
    }
    @Test func keysAreNotShown() {
        defer { clean() }
        for p in ["Notes/.env", "Notes/.ENV", "Notes/harmless.txt", "Notes/plan.md", "Notes/.git/config", ".ssh/config", ".SSH/config", ".config/weather/key.ini", "Library/Cookies/c", "library/COOKIES/c"] {
            #expect(ask("read", p, nil, read).hasPrefix("denied blocked"), "\(p)")
        }
        #expect(!ask("ls", "Notes", nil, read).contains(".env"))
        #expect(ask("ls", "Notes", nil, read).contains("4 not shown"))
        #expect(!ask("search", "Notes", "garden", read).contains("plan.md") && ask("search", "Notes", "GARDEN", read).contains("Año nuevo.md".precomposedStringWithCanonicalMapping + ":1:"))
        #expect(ask("find", "Notes", ".env", read) == "")
        #expect(ask("find", "Notes", "ano", read) == home + "/Notes/Año nuevo.md".precomposedStringWithCanonicalMapping)
        #expect(ask("search", "Notes", "--files", read) == "")
        #expect(MacFiles.isKeyName("id_rsa") && MacFiles.isKeyName("mis contraseñas.txt".decomposedStringWithCanonicalMapping) && !MacFiles.isKeyName("garden.md"))
        #expect(MacFiles.holdsKey(Data("x ghp_\(String(repeating: "a1", count: 18))".utf8)) && !MacFiles.holdsKey(Data("the password: is written on the wall".utf8)))
    }
    @Test func whatIsAllowedApart() {
        defer { clean() }
        let one = MacAccessRule(level: .read, readable: [home + "/.config/weather/key.ini"], writable: [home + "/Notes/new.md"])
        #expect(ask("read", ".config/weather/key.ini", nil, one) == "k")
        #expect(ask("read", ".ssh/config", nil, one).hasPrefix("denied blocked"))
        #expect(ask("put", "Notes/new.md", nil, one, body: "hi").hasPrefix("Written:") && ask("read", "Notes/new.md", nil, one) == "hi")
        #expect(ask("put", "Notes/new.mdx", nil, one, body: "hi") == "denied write /me/Notes/new.mdx")
        #expect(ask("put", "Notes/new.md/../../x", nil, one, body: "hi") == "denied write /me/x")
        #expect(ask("read", "../other/f.txt", nil, MacAccessRule(level: .read, readable: [base + "/other"])) == "outside")
    }
    @Test func writingKeepsTheVersionBefore() throws {
        defer { clean() }
        #expect(ask("put", "Notes/Año nuevo.md", "why", read, body: "x") == "denied write /me/Notes/Año nuevo.md" || ask("read", "Notes/Año nuevo.md", nil, read) == "Water the garden\n")
        #expect(ask("read", "Notes/Año nuevo.md", nil, read) == "Water the garden\n")
        #expect(ask("put", "Notes/Año nuevo.md", nil, full, body: "Rest").contains("previous version"))
        #expect(ask("read", "Notes/Año nuevo.md", nil, full) == "Rest")
        let kept = try FileManager.default.subpathsOfDirectory(atPath: base + "/replaced").filter { $0.hasSuffix(".md") }
        #expect(try kept.count == 1 && String(contentsOfFile: base + "/replaced/" + kept[0], encoding: .utf8) == "Water the garden\n")
    }
    @Test func onlyTheFullAccessRuns() throws {
        defer { clean() }
        #expect(ask("run", nil, "echo hi", read) == "denied run echo hi")
        let a = try files.answer(MacRequest(op: "run", text: "pwd; exit 3"), rule: full)
        #expect(String(decoding: a.data, as: UTF8.self).hasSuffix(home + "\n") && a.code == 3)
        #expect(ask("read", ".ssh/config", nil, full) == "x" && ask("read", base + "/other/f.txt", nil, full) == "outside")
        #expect(full.saved.level == .read && read.saved == read)
    }

    /// With no access, a command is not asked for as if reading were enough; allowed once, it runs once and only that one.
    @Test func aCommandCanBeAllowedOnce() {
        defer { clean() }
        let core = MacAccessCore(files: files, log: nil)
        core.update(rules: [:], hosts: ["s": "lab", "o": "lab"])
        func run(_ c: String, _ s: String = "s", op: String = "run") -> Bool {
            var q = MacRequest(op: op, path: op == "run" ? nil : c, text: c); q.session = s
            return core.answer(q, body: Data(), from: "lab").0.ok
        }
        #expect(!run("echo hi"))
        #expect(core.notices(of: "s").map(\.kind) == [.run] && core.notices(of: "s")[0].whole)
        core.allowOnce("s", "echo hi")
        #expect(!run("echo hi; pwd") && !run("echo hi", "o") && !run("Notes/plan.md", op: "read"))
        #expect(run("echo hi") && !run("echo hi"))
        core.allowOnce("s", "echo hi"); core.forgetOnce("s")
        #expect(!run("echo hi"))
        // What isn't shown to the letter, or is too long to be read, can't be allowed once.
        #expect(!run("echo a\necho b") && core.notices(of: "s")[0].path == "echo a echo b" && !core.notices(of: "s")[0].whole)
        #expect(!run("echo " + String(repeating: "x", count: 500)) && !core.notices(of: "s")[0].whole)
    }

    @Test func noticesAddUpAndCanBeIgnored() {
        defer { clean() }
        let core = MacAccessCore(files: files, log: nil)
        core.update(rules: ["s": read], hosts: ["s": "labserver"])
        var q = MacRequest(op: "read", path: ".ssh/config"); q.session = "s"
        #expect(core.answer(q, body: Data(), from: "other").0.unknown && core.notices(of: "s").isEmpty)
        for _ in 0..<3 { #expect(!core.answer(q, body: Data(), from: "labserver").0.ok) }
        #expect(core.notices(of: "s").map(\.count) == [3])
        q = MacRequest(op: "ask-write", path: "Notes/a.md", text: "line one\nline two\u{1b}[31m"); q.session = "s"
        _ = core.answer(q, body: Data(), from: "labserver")
        #expect(core.notices(of: "s").first?.why == "line one line two [31m")
        let n = core.notices(of: "s")[1]
        core.ignore("s", n)
        q = MacRequest(op: "read", path: ".ssh/config"); q.session = "s"
        _ = core.answer(q, body: Data(), from: "labserver")
        #expect(core.notices(of: "s").map(\.kind) == [.write])
    }

    /// The real `mac` command against the real server, through a socket.
    @Test func theCommandOfTheServer() throws {
        defer { clean() }
        let core = MacAccessCore(files: files, log: nil)
        core.update(rules: ["s1": full, "s2": read], hosts: ["s1": "lab", "s2": "lab"])
        let dir = "/tmp/hc-test-" + UUID().uuidString.prefix(6)
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        try MacBridge.client.write(toFile: dir + "/mac", atomically: true, encoding: .utf8)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: Array((dir + "/a.sock").utf8)) }
        #expect(withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } } == 0 && listen(fd, 8) == 0)
        Thread.detachNewThread { while true { let c = accept(fd, nil, nil); if c < 0 { return }; core.serve(c, from: "lab") } }
        defer { close(fd) }
        func mac(_ session: String, _ args: String...) throws -> (String, Int32) {
            let p = Process(), o = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = ["python3", dir + "/mac"] + args
            p.currentDirectoryURL = URL(fileURLWithPath: dir)
            p.environment = ["HYPERCODER_SESSION": session, "PATH": "/opt/homebrew/bin:/usr/bin:/bin", "LANG": "en_US.UTF-8"]
            p.standardOutput = o; p.standardError = o
            try p.run()
            let d = o.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (String(decoding: d, as: UTF8.self), p.terminationStatus)
        }
        #expect(try mac("s2", "read", "Notes/Año nuevo.md") == ("Water the garden\n", 0))
        #expect(try mac("s2", "read", ".ssh/config").0.contains("not given"))
        #expect(try mac("s2", "run", "echo hi").1 == 1)
        #expect(try mac("nobody", "ls").0.contains("not open in Hypercoder"))
        #expect(try mac("s1", "run", "echo hi; exit 4") == ("hi\n", 4))
        #expect(try mac("s1", "put", "mac", "Notes/copy").1 == 0)
        #expect(try String(contentsOfFile: home + "/Notes/copy", encoding: .utf8) == MacBridge.client)
        #expect(try mac("s2", "get", "Notes/copy").1 == 0)
        #expect(FileManager.default.fileExists(atPath: dir + "/from-mac" + home + "/Notes/copy"))
    }

    @Test func eachSessionHasItsFolder() throws {
        defer { clean() }
        let day = Date(timeIntervalSince1970: 1_798_534_158)
        let dir = Remote.sessionFolder(project: "/x/My Garden", id: "1a2b3c4d-ffff", day: day)
        #expect(dir == "Hypercoder-remote-mac/My-Garden/2026-12-29-1a2b3c4d")
        let old = #"[{"id":"a","project":"/x/Garden","host":"labserver","kind":"codex","light":false,"named":false,"modified":1}]"#
        #expect(try JSONDecoder().decode([RemoteSession].self, from: Data(old.utf8)).first?.dir == "hypercoder/Garden")
        try FileManager.default.createDirectory(atPath: home + "/hypercoder/Meadow/notes", withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", Remote.makeFolder + "\nmake_folder \(dir); make_folder Hypercoder-remote-mac/Meadow/s1; make_folder Hypercoder-remote-mac/Meadow/s1; make_folder hypercoder/Garden"]
        p.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        try p.run(); p.waitUntilExit()
        #expect(MacFiles.realPath(home + "/" + dir) == home + "/" + dir)
        #expect(MacFiles.realPath(home + "/Hypercoder-remote-mac/Meadow/s1") == home + "/hypercoder/Meadow")
        #expect(MacFiles.realPath(home + "/hypercoder/Garden") == home + "/hypercoder/Garden")
        #expect(try FileManager.default.contentsOfDirectory(atPath: home + "/hypercoder/Meadow") == ["notes"])
    }
    @Test func theTunnelLeavesOtherForwardingsOut() {
        defer { clean() }
        let o = MacBridge.options("host lab\nhostname lab.example.org\nuser me\nlocalforward 11435 [127.0.0.1]:11435\nproxycommand /x/go %h %p\nproxyjump none\n")
        #expect(o.starts(with: ["-F", "none", "-o", "hostname=lab.example.org", "-o", "user=me", "-o", "proxycommand=/x/go %h %p", "-o", "BatchMode=yes"]))
    }
}
