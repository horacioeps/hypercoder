import Foundation
import Testing
@testable import Hypercoder

@Suite struct RemoteTrustTests {
    @Test func itIsAskedUnlessYouChoseIt() {
        let r = RemoteSession(id: "a", project: "/w/Garden", host: "labserver", kind: .claude, light: false)
        #expect(Remote.command(r).args.last?.hasSuffix(" dark ask -") == true)
        #expect(Remote.command(r, trusts: true).args.last?.hasSuffix(" dark trust -") == true)
    }

    /// What a session is started with there reaches the agent as it is.
    @Test func moreArgumentsArrive() throws {
        let home = MacFiles.realPath(NSTemporaryDirectory())! + "/hc-args-" + UUID().uuidString.prefix(8)
        defer { try? FileManager.default.removeItem(atPath: home) }
        try FileManager.default.createDirectory(atPath: home + "/bin", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: home + "/w", withIntermediateDirectories: true)
        for (n, t) in [("claude", "[ \"$1\" = --version ] && echo 1.2.3 || printf '<%s>' \"$@\""), ("timeout", "shift; exec \"$@\"")] {
            try "#!/bin/bash\n\(t)\n".write(toFile: home + "/bin/" + n, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/bin/" + n)
        }
        let flags = NightRules.flags(.claude, canEdit: false) + ["--", "Two \"beds\"\nof $HOME roses"]
        let there = try #require(Remote.command(RemoteSession(id: "a", project: "/w/Garden", host: "labserver", kind: .claude, light: false), extra: flags).args.last)
        let word = String(there.split(separator: " ").last!)
        func run(_ more: String) -> String {
            ServerFiles.program("/usr/bin/env", ["-i", "HOME=" + home, "PATH=" + home + "/bin:/usr/bin:/bin", "/bin/bash", "-c", Remote.script, "run.sh", "inner", "claude", "a", "w", "dark", "ask", more], Data()).map { String(decoding: $0, as: UTF8.self) } ?? ""
        }
        #expect(run(word).hasSuffix(flags.map { "<\($0)>" }.joined()) && run("-").contains("<--session-id>") && !run("-").contains("dontAsk"))
    }

    /// The real function, in a home of its own.
    @Test func onlyThatFolderIsNoted() throws {
        let fm = FileManager.default
        let home = MacFiles.realPath(NSTemporaryDirectory())! + "/hc-trust-" + UUID().uuidString.prefix(8)
        defer { try? fm.removeItem(atPath: home) }
        for d in ["w/One", "w/Two", "repo/in", ".grok"] { try fm.createDirectory(atPath: home + "/" + d, withIntermediateDirectories: true) }
        let config = home + "/.claude.json", folders = home + "/.grok/trusted_folders.toml"
        let functions = try #require(Remote.script.components(separatedBy: "\ncmd=$1; shift").first)
        func trust(_ kind: String, _ dir: String) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = ["-c", functions + "\ncd -P \"$HOME/$1\" && trust \(kind)", "run.sh", dir]
            p.environment = ["HOME": home, "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            #expect(p.terminationStatus == 0)
        }
        func trusted() throws -> [String: Bool] {
            let o = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: config))) as? [String: Any]
            #expect(o?["userID"] as? String == "ñ")
            return (o?["projects"] as? [String: [String: Any]] ?? [:]).compactMapValues { $0["hasTrustDialogAccepted"] as? Bool }
        }
        // Without its file, or with one that can't be read, nothing is written.
        try trust("claude", "w/One")
        #expect(!fm.fileExists(atPath: config))
        try "{broken".write(toFile: config, atomically: true, encoding: .utf8)
        try trust("claude", "w/One")
        #expect(try String(contentsOfFile: config, encoding: .utf8) == "{broken")

        try #"{"userID":"ñ","projects":{"/x":{"hasTrustDialogAccepted":false}}}"#.write(toFile: config, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: config)
        try trust("claude", "w/One")
        #expect(try trusted() == ["/x": false, home + "/w/One": true])
        #expect(try fm.attributesOfItem(atPath: config)[.posixPermissions] as? Int == 0o600)
        #expect(!fm.fileExists(atPath: config + ".lock"))
        // Neither the home folder nor part of a larger repository.
        try trust("claude", "")
        _ = ServerFiles.program("/usr/bin/git", ["init", "-q", home + "/repo"], Data())
        try trust("claude", "repo/in")
        #expect(try trusted().count == 2)
        try trust("claude", "repo")
        #expect(try trusted()[home + "/repo"] == true)

        let no = "[folders.\"\(home)/w/One\"]\ntrusted = false\n"
        try no.write(toFile: folders, atomically: true, encoding: .utf8)
        try trust("cursor", "w/One"); try trust("cursor", "w/Two"); try trust("cursor", "w/Two")
        let t = try String(contentsOfFile: folders, encoding: .utf8)
        #expect(t.hasPrefix(no) && t.components(separatedBy: "[folders.").count == 3 && t.contains("[folders.\"\(home)/w/Two\"]\ntrusted = true\n"))

        let codex = home + "/.codex/config.toml"
        try trust("codex", "w/Two")
        #expect(!fm.fileExists(atPath: home + "/.codex"))
        try fm.createDirectory(atPath: home + "/.codex", withIntermediateDirectories: true)
        let had = "model = \"x\"\n\n[projects.\"\(home)/w/One\"]\ntrust_level = \"untrusted\"\n"
        try had.write(toFile: codex, atomically: true, encoding: .utf8)
        for d in ["w/One", "w/Two", "w/Two", "repo/in", ""] { try trust("codex", d) }
        #expect(try String(contentsOfFile: codex, encoding: .utf8) == had + "\n[projects.\"\(home)/w/Two\"]\ntrust_level = \"trusted\"\n")
        // Written in another way, it is left as it is.
        try "projects = {}\n".write(toFile: codex, atomically: true, encoding: .utf8)
        try trust("codex", "w/Two")
        #expect(try String(contentsOfFile: codex, encoding: .utf8) == "projects = {}\n")
    }
}
