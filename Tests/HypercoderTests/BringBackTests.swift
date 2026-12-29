import Foundation
import Testing
@testable import Hypercoder

@Suite struct BringBackTests {
    let base = MacFiles.realPath(NSTemporaryDirectory())! + "/hc-back-" + UUID().uuidString.prefix(8)
    let id = "11111111-2222-4333-8444-555555555555", dir = "Hypercoder-remote-mac/Garden/2026-12-29-11111111"

    private func put(_ p: String, _ t: String) throws {
        let f = base + "/" + p
        try FileManager.default.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try t.write(toFile: f, atomically: true, encoding: .utf8)
    }
    private func ask(_ what: String, _ kind: String) -> Data? {
        ServerFiles.program("/usr/bin/env", ["HOME=" + base, "bash", "-s", "--", what, kind, id, dir], Data(BringBack.script.utf8))
    }
    private func sh(_ s: String) -> Bool { ServerFiles.program("/bin/bash", ["-c", "cd '\(base)/\(dir)' && " + s]) != nil }

    @Test func aClaudeConversationComesWhole() throws {
        defer { try? FileManager.default.removeItem(atPath: base) }
        try put(dir + "/a.txt", "a")
        #expect(ask("look", "claude") == nil)
        let line = "{\"type\":\"user\",\"sessionId\":\"\(id)\",\"cwd\":\"\(base)/\(dir)\",\"message\":{\"content\":\"see \(base)/\(dir)/a.txt\"}}\n"
        let sub = "{\"sessionId\":\"\(id)\",\"cwd\":\"\(base)/\(dir)/sub\"}\n{\"cwd\":\"\(base)/\(dir)-other\"}\n"
        try put(".claude/projects/-x/\(id).jsonl", line + sub)
        let look = try #require(ask("look", "claude").flatMap(BringBack.parse))
        #expect(look.there.branch == nil && look.there.uncommitted == 1 && !look.there.working && look.conversation.isEmpty)
        #expect(sh("git init -q -b trunk && git -c user.name=a -c user.email=a@b.c commit -q --allow-empty -m x"))
        let (there, d) = try #require(ask("take", "claude").flatMap(BringBack.parse))
        #expect(there.branch == "trunk" && there.uncommitted == 1 && there.unpushed == 1 && d == Data((line + sub).utf8))

        let c = try BringBack.copy(d, kind: .claude, there: there, project: "/Users/x/Gar\"den", title: "Roses")
        let t = String(decoding: c.data, as: UTF8.self)
        #expect(c.id != id && !t.contains("\"sessionId\":\"\(id)\"") && t.contains("\"customTitle\":\"Roses\""))
        #expect(t.contains("\"cwd\":\"/Users/x/Gar\\\"den\"") && t.contains("\"cwd\":\"/Users/x/Gar\\\"den/sub\"") && t.contains("\(dir)-other\""))
        #expect(t.contains("see \(base)/\(dir)/a.txt")) // what was said stays
        try BringBack.save(c, kind: .claude, there: there, project: "/Users/x/Garden", home: base + "/mac")
        #expect(FileManager.default.contents(atPath: base + "/mac/.claude/projects/-Users-x-Garden/" + c.name) == c.data)
        #expect(throws: (any Error).self) { try BringBack.save(c, kind: .claude, there: there, project: "/Users/x/Garden", home: base + "/mac") }
    }

    @Test func aCodexConversationComesWithAnotherId() throws {
        defer { try? FileManager.default.removeItem(atPath: base) }
        let own = "01a2c14c-f7e4-7153-98d3-7a18fe055cbf", name = "rollout-2026-12-29T11-16-16-"
        try put(dir + "/a.txt", "a")
        try put("hypercoder/.hc/ids/\(id)", own + "\n")
        try put(".codex/sessions/2026/12/29/\(name)\(own).jsonl", "{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(own)\",\"cwd\":\"\(base)/\(dir)\"}}\n")
        let (there, d) = try #require(ask("take", "codex").flatMap(BringBack.parse))
        let c = try BringBack.copy(d, kind: .codex, there: there, project: "/w/Garden", title: "x")
        #expect(c.name == name + c.id + ".jsonl")
        #expect(String(decoding: c.data, as: UTF8.self) == "{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(c.id)\",\"cwd\":\"/w/Garden\"}}\n")
        try BringBack.save(c, kind: .codex, there: there, project: "/w/Garden", home: base + "/mac")
        #expect(FileManager.default.fileExists(atPath: base + "/mac/.codex/sessions/2026/12/29/" + c.name))
    }

    @Test func whatTheServerSaysIsRead() {
        func p(_ s: String) -> BringBack.There? { BringBack.parse(Data(s.utf8))?.there }
        #expect(p("Welcome\n\nhc-session||0|0|main|/h/x|/h/a.jsonl|\n")?.working == false)
        #expect(p("\nhc-session|yes|0|0|main|/h/x|/h/a.jsonl|\n")?.working == true)
        #expect(p("\nhc-session||0|0|main|/h/x|/h/a.jsonl|[ ! ] Action Required | x\n")?.working == true)
        #expect(p("\nhc-session||0|0|main|/h/x|/h/a.jsonl|⠋ x\n")?.working == true && p("nothing") == nil)
        #expect(BringBack.pending(0, 0) == nil)
        let q = BringBack.question(.init(uncommitted: 2, unpushed: 1, branch: "fix"), host: "labserver", branchHere: "main")
        #expect(q.contains("⚠️") && q.contains("fix"))
        #expect(!BringBack.question(.init(branch: "main"), host: "labserver", branchHere: "main").contains("⚠️"))
    }
}
