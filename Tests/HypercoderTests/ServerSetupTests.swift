import Foundation
import Testing
@testable import Hypercoder

@Suite struct ServerSetupTests {
    let base: String, mac: String, server: String, dir = "Hypercoder-remote-mac/Garden/2026-12-29-1a2b3c4d"
    let project: String, memory = "Hypercoder-remote-mac/Garden/memory"

    init() throws {
        base = MacFiles.realPath(NSTemporaryDirectory())! + "/hc-setup-" + UUID().uuidString.prefix(8)
        mac = base + "/mac"; server = base + "/server"; project = mac + "/Garden"
        for d in [project, server, mac + "/.claude/skills/water", mac + "/.claude/skills/.trash/old", mac + "/rules"] { try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true) }
        try put(mac, ".claude/CLAUDE.md", "Rules\n@~/rules/a.md\n@~/../outside.md\n")
        try put(base, "outside.md", "no")
        try put(mac, "rules/a.md", "Water early\n")
        try put(mac, ".claude/skills/water/SKILL.md", "water\n")
        try put(mac, ".claude/skills/water/run.sh", "echo hi\n", mode: 0o755)
        try put(mac, ".claude/skills/water/.env", "A=1")
        try put(mac, ".claude/skills/water/conf.py", "API_KEY = \"abc123def456ghi\"\n")
        try put(mac, ".claude/skills/.trash/old/SKILL.md", "old")
        try put(mac, notes + "/MEMORY.md", "- [One](one.md) — first\n")
        try put(mac, notes + "/one.md", "one\n")
    }
    private var notes: String { ".claude/projects/" + ServerFiles.slug(project) + "/memory" }
    private func clean() { try? FileManager.default.removeItem(atPath: base) }
    private func put(_ home: String, _ p: String, _ t: String, mode: Int = 0o644, ago: Double = 0) throws {
        let f = home + "/" + p
        try FileManager.default.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try t.write(toFile: f, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: mode, .modificationDate: Date(timeIntervalSinceNow: -ago)], ofItemAtPath: f)
    }
    private func get(_ home: String, _ p: String) -> String? { try? String(contentsOfFile: home + "/" + p, encoding: .utf8) }

    /// The real script, with another folder as the server's home.
    private var files: ServerFiles {
        var f = ServerFiles(host: "labserver")
        let server = server
        f.home = mac; f.replaced = base + "/replaced"
        f.ask = { action, input in ServerFiles.program("/usr/bin/env", ["HOME=" + server, "python3", "-c", ServerFiles.script, action], input) }
        return f
    }
    private func take() throws -> ServerSetup.Report {
        var r = ServerSetup.Report()
        try files.take(project: project, dir: dir, &r)
        return r
    }

    @Test func rulesSkillsAndMemoryGetThere() throws {
        defer { clean() }
        let r = try take()
        #expect(get(server, ".claude/CLAUDE.md")?.hasPrefix("Rules") == true && get(server, "rules/a.md") == "Water early\n")
        #expect(get(server, ".claude/skills/water/SKILL.md") == "water\n" && get(server, memory + "/one.md") == "one\n")
        #expect(FileManager.default.isExecutableFile(atPath: server + "/.claude/skills/water/run.sh"))
        #expect(r.keys == [".claude/skills/water/.env", ".claude/skills/water/conf.py"] && r.memories == 2 && r.copied == 6)
        #expect(get(server, ".claude/skills/.trash/old/SKILL.md") == nil && get(server, ".claude/skills/water/.env") == nil)
        #expect(try take().copied == 0)
    }
    @Test func whatWasEditedThereStays() throws {
        defer { clean() }
        try put(server, ".claude/CLAUDE.md", "Older there", ago: 9000)
        try put(server, "rules/a.md", "Newer there", ago: -9000)
        #expect(try take().kept == ["rules/a.md"])
        #expect(get(server, "rules/a.md") == "Newer there" && get(server, ".claude/CLAUDE.md")?.hasPrefix("Rules") == true)
        let old = try FileManager.default.subpathsOfDirectory(atPath: server + "/Hypercoder-remote-mac/.mac/replaced").filter { $0.hasSuffix("CLAUDE.md") }
        #expect(old.count == 1)
        try put(server, ".claude/skills/water/SKILL.md", "edited there")
        try put(mac, ".claude/skills/water/SKILL.md", "edited here", ago: -9000)
        try put(mac, ".claude/skills/water/run.sh", "echo ho\n", mode: 0o755)
        #expect(try take().kept == [".claude/skills/water/SKILL.md", "rules/a.md"])
        #expect(get(server, ".claude/skills/water/SKILL.md") == "edited there" && get(server, ".claude/skills/water/run.sh") == "echo ho\n")
    }
    @Test func whatIsLearntThereComesBack() throws {
        defer { clean() }
        _ = try take()
        let here = mac + "/" + notes
        #expect(try files.bring(to: here, from: memory) == 0)
        try put(server, memory + "/two.md", "two\n")
        try put(server, memory + "/key.md", "ghp_" + String(repeating: "a1", count: 18))
        try put(server, memory + "/MEMORY.md", "- [One](one.md) — first\n- [Two](two.md) — second\n- [Key](key.md) — x\n")
        #expect(try files.bring(to: here, from: memory) == 1)
        #expect(get(mac, notes + "/two.md") == "two\n" && get(mac, notes + "/key.md") == nil)
        #expect(get(mac, notes + "/MEMORY.md") == "- [One](one.md) — first\n- [Two](two.md) — second\n")
        #expect(try files.bring(to: here, from: memory) == 0)
        // Deleted here on purpose: it doesn't come back.
        try FileManager.default.removeItem(atPath: here + "/two.md")
        #expect(try files.bring(to: here, from: memory) == 0 && get(mac, notes + "/two.md") == nil)
    }
    @Test func aNoteChangedInBothPlacesIsNotLost() throws {
        defer { clean() }
        _ = try take()
        let here = mac + "/" + notes
        try put(server, memory + "/one.md", "one there\n")
        #expect(try files.bring(to: here, from: memory) == 1 && get(mac, notes + "/one.md") == "one there\n")
        #expect(try FileManager.default.subpathsOfDirectory(atPath: base + "/replaced").contains { $0.hasSuffix("one.md") })
        try put(mac, notes + "/one.md", "one here\n")
        try put(server, memory + "/one.md", "one again there\n")
        #expect(try files.bring(to: here, from: memory) == 1)
        #expect(get(mac, notes + "/one.md") == "one here\n" && get(mac, notes + "/one--labserver.md") == "one again there\n")
        #expect(get(mac, notes + "/MEMORY.md")?.contains("(one--labserver.md)") == true)
        #expect(try files.bring(to: here, from: memory) == 0)
        _ = try take()
        #expect(get(server, memory + "/one.md") == "one again there\n")
    }

    @Test func theProjectIsCloned() throws {
        defer { clean() }
        func sh(_ s: String) -> Bool { ServerFiles.program("/bin/bash", ["-c", s]) != nil }
        #expect(sh("cd '\(base)' && git init -q -b trunk src && cd src && git -c user.name=a -c user.email=a@b.c commit -q --allow-empty -m x"))
        func clone(_ dir: String, _ url: String) -> Int32 {
            let p = Process(), i = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = ["-s", "--", dir, url, url, "trunk", "Me", "me@example.org"]
            p.environment = ["HOME": server, "PATH": "/usr/bin:/bin"]
            p.standardInput = i; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try? p.run()
            i.fileHandleForWriting.write(Data(ServerSetup.cloneScript.utf8)); try? i.fileHandleForWriting.close()
            p.waitUntilExit()
            return p.terminationStatus
        }
        #expect(clone(dir, base + "/none") == 4)
        #expect(clone(dir, base + "/src") == 0)
        #expect(clone(dir, base + "/src") == 3)
        #expect(get(server, dir + "/AGENTS.md")?.contains("runs on a server") == true)
        #expect(ServerFiles.program("/usr/bin/git", ["-C", server + "/" + dir, "status", "--porcelain"])?.isEmpty == true)
        #expect(ServerFiles.program("/usr/bin/git", ["-C", server + "/" + dir, "config", "user.email"]) == Data("me@example.org\n".utf8))
        // A project that already had its folder there is not cloned over it.
        try put(server, "hypercoder/Orchard/a.txt", "a")
        #expect(clone("Hypercoder-remote-mac/Orchard/s1", base + "/src") == 3)
    }
    @Test func addressesCarryNoPassword() {
        defer { clean() }
        #expect(ServerSetup.address("https://me:ghp_x@github.com/a/b.git\n") == "https://github.com/a/b.git")
        #expect(ServerSetup.address("git@github.com:a/b.git") == "git@github.com:a/b.git" && ServerSetup.address("/Users/x/b") == nil && ServerSetup.address("--upload-pack=x") == nil)
        #expect(ServerSetup.overHTTPS("git@github.com:a/b.git") == "https://github.com/a/b.git" && ServerSetup.overHTTPS("https://x.org/a") == "https://x.org/a")
        #expect(ServerFiles.slug("/Users/x/Jardín pequeño") == "-Users-x-Jard-n-peque-o")
        #expect(ServerSetup.memoryFolder(dir) == memory && ServerSetup.memoryFolder("hypercoder/Garden") == nil)
    }
}
