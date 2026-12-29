import Foundation
import Testing
@testable import Hypercoder

@Suite struct CursorMoveTests {
    let base = MacFiles.realPath(NSTemporaryDirectory())! + "/hc-cur-" + UUID().uuidString.prefix(8)
    let old = "11111111-2222-4333-8444-555555555555", dir = "Hypercoder-remote-mac/Garden/2026-12-29-11111111"
    private let host = ".grok/agent-host"

    private func put(_ p: String, _ t: String) throws {
        let f = base + "/" + p
        try FileManager.default.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try t.write(toFile: f, atomically: true, encoding: .utf8)
    }
    private func session(_ home: String, folder: String, version: Int = 1) throws -> URL {
        try put("\(home)/\(host)/sessions/\(old)/meta.json", "{\"schemaVersion\":\(version),\"sessionId\":\"\(old)\",\"title\":\"a\",\"workspacePaths\":[\"\(folder)\"]}")
        try put("\(home)/\(host)/sessions/\(old)/grok-session-model", "m-1")
        try put("\(home)/\(host)/sessions/\(old)/other", "x")
        let said = "\(home)/\(host)/projects/\(CursorMove.slug(folder))/agent-transcripts/\(old)/\(old).jsonl"
        try put(said, "{\"role\":\"user\"}\n")
        #expect(sql(home, old, "PRAGMA journal_mode=WAL; CREATE TABLE ItemTable (key TEXT UNIQUE, value BLOB); INSERT INTO ItemTable VALUES('agentHost:sessionManifest','{\"manifestVersion\":1,\"sessionId\":\"\(old)\",\"latestRootBlobIdHex\":\"ab\"}')") != nil)
        return URL(fileURLWithPath: base + "/" + said)
    }
    private func sql(_ home: String, _ id: String, _ q: String) -> String? {
        ServerFiles.program("/usr/bin/sqlite3", ["\(base)/\(home)/\(host)/sessions/\(id)/session.sqlite", q]).map { String(decoding: $0, as: UTF8.self) }
    }
    private func meta(_ home: String, _ id: String) -> [String: Any]? {
        FileManager.default.contents(atPath: "\(base)/\(home)/\(host)/sessions/\(id)/meta.json").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    @Test func itGoesToTheServerAndComesBack() throws {
        defer { try? FileManager.default.removeItem(atPath: base) }
        let fm = FileManager.default, id = "99999999-2222-4333-8444-555555555555"
        let said = try session("mac", folder: "/w/Garden")
        let pack = try CursorMove.pack(id: old, as: id, said: said, title: "Ro\"ses", home: base + "/mac")
        try fm.createDirectory(atPath: base + "/server", withIntermediateDirectories: true)
        func receive() -> Data? { ServerFiles.program("/usr/bin/env", ["HOME=\(base)/server", "bash", "-c", CursorMove.receive(dir, id: id)], pack) }
        #expect(receive() != nil)
        let there = base + "/server/" + dir
        let m = try #require(meta("server", id))
        #expect(m["sessionId"] as? String == id && m["workspacePaths"] as? [String] == [there] && m["title"] as? String == "Ro\"ses")
        #expect(sql("server", id, "SELECT value FROM ItemTable")?.contains("\"sessionId\":\"\(id)\"") == true)
        let left = try fm.contentsOfDirectory(atPath: "\(base)/server/\(host)/sessions/\(id)").sorted()
        #expect(left == ["grok-session-model", "meta.json", "session.sqlite"], "\(left)")
        #expect(fm.fileExists(atPath: "\(base)/server/\(host)/projects/\(CursorMove.slug(there))/agent-transcripts/\(id)/\(id).jsonl"))
        // Never over another one, and nothing left half done.
        #expect(receive() == nil)
        #expect(Set(try fm.contentsOfDirectory(atPath: "\(base)/server/\(host)")) == ["sessions", "projects"])
        // The original is as it was.
        #expect(meta("mac", old)?["sessionId"] as? String == old && sql("mac", old, "SELECT value FROM ItemTable")?.contains(old) == true)

        let d = try #require(ServerFiles.program("/usr/bin/env", ["HOME=\(base)/server", "bash", "-s", "--", "take", "cursor", id, dir], Data(BringBack.script.utf8)))
        let (t, got) = try #require(BringBack.parse(d))
        #expect(t.folder == there && !t.working)
        let back = try CursorMove.save(got, there: t, project: "/w/Garden", title: "Back", home: base + "/mac")
        #expect(back != id && back != old && meta("mac", back)?["workspacePaths"] as? [String] == ["/w/Garden"])
        #expect(sql("mac", back, "SELECT value FROM ItemTable")?.contains(back) == true)
        #expect(fm.fileExists(atPath: "\(base)/mac/\(host)/projects/w-Garden/agent-transcripts/\(back)/\(back).jsonl"))
    }

    @Test func anUnknownFormatIsNotCopied() throws {
        defer { try? FileManager.default.removeItem(atPath: base) }
        let said = try session("mac", folder: "/w/Garden", version: 2)
        #expect(throws: BringBack.Failure.self) { try CursorMove.pack(id: old, as: "x", said: said, title: "x", home: base + "/mac") }
        #expect(throws: BringBack.Failure.self) {
            try CursorMove.save(Data("no".utf8), there: .init(folder: "/x", file: "/x/\(old).jsonl"), project: "/w/Garden", title: "x", home: base + "/mac")
        }
        #expect(CursorMove.slug("/w/Investigacio\u{301}n b/.x") == "w-Investigacio-n-b-x")
    }
}
