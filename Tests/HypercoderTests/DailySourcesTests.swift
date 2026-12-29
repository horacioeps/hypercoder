import Foundation
import Testing
@testable import Hypercoder

@Suite struct DailySourcesTests {
    private let day = "2026-12-21"
    private func at(_ day: Int, _ hour: Int = 10) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))! }
    private func iso(_ d: Date) -> String { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f.string(from: d) }

    @Test func whenCursorSentIt() {
        func utc(_ s: String) -> String? { CursorCLISessions.sent(s).map { iso($0) } }
        #expect(utc("<timestamp>Monday, Dec 28, 2026, 7:33 PM (UTC+1)</timestamp>\n<user_query>go</user_query>") == "2026-12-28T18:33:00.000Z")
        #expect(utc("<timestamp>Tuesday, Dec 29, 2026, 12:05 AM (UTC-3:30)</timestamp>") == "2026-12-29T03:35:00.000Z")
        #expect(utc("<timestamp>Tuesday, Dec 29, 2026, 12:05 PM (UTC)</timestamp>") == "2026-12-29T12:05:00.000Z")
        #expect(utc("<timestamp>x</timestamp>") == nil && utc("hello") == nil)
        let l = #"{"role":"user","message":{"content":[{"type":"text","text":"<timestamp>Monday, Dec 28, 2026, 7:33 PM (UTC+1)</timestamp>\n<user_query>\nPlant\n</user_query>"}]}}"#
        let m = CursorCLISessions.newMessages(Data(l.utf8))
        #expect(m.first?.text == "Plant" && m.first?.at != nil)
    }

    @Test func aServerGivesOnlyThatDay() throws {
        let base = MacFiles.realPath(NSTemporaryDirectory())! + "/hc-day-" + UUID().uuidString.prefix(8)
        defer { try? FileManager.default.removeItem(atPath: base) }
        func put(_ p: String, _ t: String) throws {
            let f = base + "/" + p
            try FileManager.default.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try t.write(toFile: f, atomically: true, encoding: .utf8)
        }
        func line(_ o: [String: Any]) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: o, options: .withoutEscapingSlashes), as: UTF8.self) }
        func asks(_ id: String, _ text: String, _ d: Date) -> String { line(["type": "user", "uuid": id, "timestamp": iso(d), "message": ["role": "user", "content": text]]) }
        func says(_ text: String, _ d: Date) -> String { line(["type": "assistant", "timestamp": iso(d), "message": ["role": "assistant", "content": [["type": "text", "text": text]]]]) }
        let ids = ["11111111-2222-4333-8444-555555555555", "22222222-2222-4333-8444-555555555555", "33333333-2222-4333-8444-555555555555"]
        let dirs = ["work/Garden/one", "work/Garden/two", "work/Garden/three"]
        for d in dirs { try put(d + "/a.txt", "a") }
        let slug = ServerFiles.slug(base + "/" + dirs[0])
        try put(".claude/projects/\(slug)/\(ids[0]).jsonl", [asks("a", "Plant", at(20)), says("Planted", at(20)), asks("b", "Water", at(21)), says("Watered", at(21))].joined(separator: "\n") + "\n")
        // The conversation it went on in after /clear.
        try put(".claude/projects/\(slug)/other.jsonl", [asks("c", "Prune", at(21, 12)), says("Pruned", at(21, 12))].joined(separator: "\n") + "\n")
        func codex(_ role: String, _ t: String, _ d: Date) -> String { line(["type": "response_item", "timestamp": iso(d), "payload": ["type": "message", "role": role, "content": [["type": "input_text", "text": t]]]]) }
        try put(".codex/sessions/2026/12/20/rollout-x.jsonl", [line(["type": "session_meta", "timestamp": iso(at(20)), "payload": ["cwd": base + "/" + dirs[1]]]), codex("user", "Dig", at(20)), codex("user", "Rake", at(21)), codex("assistant", "Raked", at(21))].joined(separator: "\n") + "\n")
        try put(".grok/agent-host/sessions/g/meta.json", line(["workspacePaths": [base + "/" + dirs[2]]]))
        try put(".grok/agent-host/projects/p/agent-transcripts/g/g.jsonl", #"{"role":"user","message":{"content":[{"type":"text","text":"<timestamp>Monday, Dec 21, 2026, 11:00 AM (UTC)</timestamp>\n<user_query>Mow</user_query>"}]}}"# + "\n" + #"{"role":"tool","message":{"content":[{"type":"text","text":"grass"}]}}"# + "\n")

        let list = zip(ids, zip(dirs, [AgentKind.claude, .codex, .cursor])).map { RemoteSession(id: $0, project: "/Users/x/Garden", host: "labserver", kind: $1.1, light: false, folder: $1.0) }
        let words = try #require(DailySources.arguments(day, list))
        #expect(words.count == 2 + 3 * 3)
        let d = try #require(ServerFiles.program("/usr/bin/env", ["HOME=" + base, "bash", "-s", "--"] + words, Data(DailySources.script.utf8)))
        let got = try #require(DailySources.parse(d))
        #expect(Set(got.map(\.name)) == ["\(ids[0]).jsonl", "other.jsonl", "rollout-x.jsonl", "g.jsonl"])
        func asked(_ name: String) -> [String]? { got.first { $0.name == name }.flatMap { DailyWriter.only(day, DailySources.read($0.kind, $0.data), born: nil, modified: .distantFuture) }?.map(\.asked) }
        #expect(asked("\(ids[0]).jsonl") == ["Water"] && asked("other.jsonl") == ["Prune"] && asked("rollout-x.jsonl") == ["Rake"] && asked("g.jsonl") == ["Mow"])
        #expect(!String(decoding: d, as: UTF8.self).contains("grass"))
        // Cut halfway.
        #expect(DailySources.parse(d.dropLast(20)) == nil && DailySources.parse(Data()) == nil)
    }

    @Test func theCloudOfCursor() throws {
        let l = #"{"bcId":"bc-1a","name":"Beds","repoUrl":"https://github.com/Alma/Garden","createdAtMs":1797841269050,"updatedAtMs":1797842029662}"# + "\n" + #"{"bcId":"bc-1; ls","createdAtMs":1}"# + "\nnot json\n"
        let a = DailySources.agents(Data(l.utf8))
        #expect(a.map(\.id) == ["bc-1a"] && a.first?.repo == "alma/garden" && a.first?.name == "Beds")
        #expect(DailySources.repository("git@github.com:Alma/Garden.git\n") == "alma/garden" && DailySources.repository("github.com/alma/garden") == "alma/garden")
    }

    @MainActor @Test func oneProjectFromSeveralPlaces() {
        func turn(_ k: String, _ d: Date?) -> SessionTurn { SessionTurn(key: k, asked: "ask " + k, date: d) }
        let w = DailyNotes.join([
            .init(project: "/Users/x/Garden", id: "s1", kind: .claude, title: "Beds", turns: [turn("a", at(21))]),
            // Taken to a server with what had been said before.
            .init(project: "/Users/x/Garden", id: "s2", kind: .claude, title: "Beds", place: "labserver", owner: "r", turns: [turn("a", at(21)), turn("b", at(21, 9))]),
            .init(project: "/Users/x/Meadow", id: "s3", kind: .claude, title: "Map", place: "Cloud", turns: nil),
            .init(project: "/Users/x/Pond", id: "s4", kind: .cursor, title: "Fish", turns: []),
        ], nil)
        #expect(w.map(\.project) == ["/Users/x/Garden", "/Users/x/Meadow"] && w[1].unread == ["Map · Cloud"])
        #expect(w[0].sessions.map(\.id) == ["s2", "s1"] && w[0].sessions[0].turns.map(\.turn.key) == ["b"] && w[0].sessions[0].place == "labserver")
    }
}
