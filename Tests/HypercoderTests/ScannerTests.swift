import Foundation
import Testing
@testable import Hypercoder

/// A temporary home folder with its own ~/.claude, so the tests never touch yours.
final class FakeHome {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("hypercoder-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        Paths.home = url
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    var scanner: Hypercoder.Scanner { .init(cacheFile: url.appendingPathComponent("cache.json")) }

    @discardableResult
    func session(_ id: String, folder: String, _ records: [[String: Any]]) throws -> URL {
        let dir = Paths.projects.appendingPathComponent(folder)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent(id + ".jsonl")
        try jsonl(records).write(to: f)
        return f
    }
}

func codexCount(_ at: Date, total: Int, last: Int, pct: Double) -> [String: Any] {
    ["timestamp": at.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)), "type": "event_msg",
     "payload": ["type": "token_count",
                 "info": ["total_token_usage": ["total_tokens": total, "output_tokens": total / 10],
                          "last_token_usage": ["total_tokens": last, "output_tokens": last / 10], "model_context_window": 1000],
                 "rate_limits": ["primary": ["used_percent": pct, "window_minutes": 300, "resets_at": 5_000_000_000],
                                 "secondary": ["used_percent": 12, "window_minutes": 10_080, "resets_at": 5_000_000_000]]] as [String: Any]]
}

func jsonl(_ records: [[String: Any]]) throws -> Data {
    var d = Data()
    for r in records { d.append(try JSONSerialization.data(withJSONObject: r, options: [.withoutEscapingSlashes])); d.append(10) }
    return d
}

func user(_ text: String, cwd: String, at: String, uuid: String = UUID().uuidString, id: String = "s") -> [String: Any] {
    ["type": "user", "cwd": cwd, "timestamp": at, "uuid": uuid, "sessionId": id, "message": ["role": "user", "content": text]]
}

func assistant(_ text: String, cwd: String, at: String, id: String = "s") -> [String: Any] {
    ["type": "assistant", "cwd": cwd, "timestamp": at, "sessionId": id, "message": ["role": "assistant", "content": [["type": "text", "text": text]]]]
}

func append(_ records: [[String: Any]], to f: URL) throws {
    let h = try FileHandle(forWritingTo: f)
    defer { try? h.close() }
    try h.seekToEnd()
    try h.write(contentsOf: jsonl(records))
}

// Paths.home is shared: one test at a time.
@Suite(.serialized) struct ScannerTests {
    let home: FakeHome
    init() throws { home = try FakeHome() }

    @Test func readsOnlyTheSessionsOfTheProject() throws {
        try home.session("a", folder: "p", [user("hola", cwd: "/w/Año", at: "2026-01-01T10:00:00.000Z")])
        try home.session("b", folder: "sub", [user("dentro", cwd: "/w/Año/sub", at: "2026-01-02T10:00:00.000Z")])
        try home.session("c", folder: "q", [user("otro", cwd: "/w/Año 2", at: "2026-01-03T10:00:00.000Z")])
        // The same path with the accent in decomposed form, as macOS sometimes writes it.
        #expect(home.scanner.sessions(for: "/w/An\u{303}o/").map(\.id) == ["b", "a"])
    }

    @Test func hidesScriptRuns() throws {
        var r = user("x", cwd: "/w/p", at: "2026-01-01T10:00:00.000Z")
        r["entrypoint"] = "sdk-cli"
        try home.session("script", folder: "p", [r])
        #expect(home.scanner.sessions(for: "/w/p").isEmpty)
    }

    @Test func picksUpWhatIsAppendedLater() throws {
        let f = try home.session("a", folder: "p", [user("primero", cwd: "/w/p", at: "2026-01-01T10:00:00.000Z")])
        let scanner = home.scanner
        let first = try #require(scanner.sessions(for: "/w/p").first)
        #expect(first.firstPrompt == "primero")
        #expect(first.customTitle == nil)
        try append([assistant("vale", cwd: "/w/p", at: "2026-01-05T10:00:00.000Z")], to: f)
        try Scanner.appendTitle("Nombre \"nuevo\"", sessionId: "a", file: f)
        let later = try #require(scanner.sessions(for: "/w/p").first)
        #expect(later.customTitle == "Nombre \"nuevo\"")
        #expect(later.modified > first.modified)
    }

    @Test func titleGoesOnItsOwnLineEvenIfTheFileLacksTheLastNewline() throws {
        let f = home.url.appendingPathComponent("x.jsonl")
        try Data("{\"a\":1}".utf8).write(to: f)
        try Scanner.appendTitle("T", sessionId: "x", file: f)
        let lines = try String(contentsOf: f, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lastRecordValue(try Data(contentsOf: f), type: "custom-title", key: "customTitle") == "T")
    }

    @Test func theLastTitleWinsWhateverTheSpacing() {
        let d = Data("""
        {"type":"custom-title","customTitle":"uno"}
        {"type": "custom-title", "customTitle": "dos"}
        {"type":"user","message":{"content":"\\"type\\":\\"custom-title\\""}}

        """.utf8)
        #expect(lastRecordValue(d, type: "custom-title", key: "customTitle") == "dos")
    }

    @Test func forkCopiesUpToTheChosenMessage() throws {
        let f = try home.session("old", folder: "p", [
            user("uno", cwd: "/w/p", at: "2026-01-01T10:00:00.000Z", uuid: "u1", id: "old"),
            assistant("respuesta uno", cwd: "/w/p", at: "2026-01-01T10:01:00.000Z", id: "old"),
            user("dos", cwd: "/w/p", at: "2026-01-01T10:02:00.000Z", uuid: "u2", id: "old"),
        ])
        let before = try Data(contentsOf: f)
        let id = try Scanner.fork(file: f, atUserUuid: "u1", title: "Fork")
        let copy = try String(contentsOf: f.deletingLastPathComponent().appendingPathComponent(id + ".jsonl"), encoding: .utf8)
        #expect(copy.contains("respuesta uno"))
        #expect(!copy.contains("\"dos\""))
        #expect(!copy.contains("\"old\""))
        #expect(try Data(contentsOf: f) == before)
        #expect(throws: (any Error).self) { try Scanner.fork(file: f, atUserUuid: "no", title: "Fork") }
    }

    @Test func liveSessionsSkipDeadProcesses() throws {
        try FileManager.default.createDirectory(at: Paths.liveSessions, withIntermediateDirectories: true)
        for (pid, id) in [(getpid(), "viva"), (Int32(99_999_999), "muerta")] {
            try JSONSerialization.data(withJSONObject: ["pid": pid, "sessionId": id, "cwd": "/w/p", "status": "idle", "name": "n", "nameSource": "auto"])
                .write(to: Paths.liveSessions.appendingPathComponent("\(pid).json"))
        }
        #expect(home.scanner.liveSessions().map(\.sessionId) == ["viva"])
        // Written before that process existed: the number belonged to another one, before a restart of the Mac.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: Paths.liveSessions.appendingPathComponent("\(getpid()).json").path)
        #expect(home.scanner.liveSessions().isEmpty)
    }

    @Test func previewGroupsToolsAndHidesInternalNotices() throws {
        let tool: [String: Any] = ["type": "assistant", "message": ["content": [["type": "tool_use", "name": "Bash"], ["type": "tool_use", "name": "Bash"]]]]
        let f = try home.session("a", folder: "p", [
            user("hola", cwd: "/w/p", at: "2026-01-01T10:00:00.000Z"),
            user("<system-reminder>x</system-reminder>", cwd: "/w/p", at: "2026-01-01T10:00:01.000Z"),
            tool, assistant("listo", cwd: "/w/p", at: "2026-01-01T10:00:02.000Z"),
        ])
        #expect(home.scanner.preview(file: f).map(\.kind) == [.user, .tools, .assistant])
    }

    @Test func previewTellsWhatEachToolDid() throws {
        let use: [String: Any] = ["type": "assistant", "message": ["content": [["type": "tool_use", "id": "t1", "name": "Bash", "input": ["command": "ls -la", "description": "List the garden"]]]]]
        let result: [String: Any] = ["type": "user", "message": ["content": [["type": "tool_result", "tool_use_id": "t1", "content": "roses"]]]]
        let f = try home.session("a", folder: "p", [user("hola", cwd: "/w/p", at: "2026-01-01T10:00:00.000Z"), use, result])
        let t = try #require(home.scanner.preview(file: f).last?.tools.first)
        #expect(t.name == "Bash" && t.what == "List the garden" && t.detail == "ls -la" && t.output == "roses")
        #expect(ToolUse("shell", input: "{\"cmd\":\"pwd\"}").detail == "pwd" && ToolUse("mcp__maps__find", input: nil).name == "maps · find")
    }

    @Test func whatYouSendWhileItWorksIsSeen() throws {
        func queue(_ op: String, _ text: String? = nil) -> [String: Any] {
            var o: [String: Any] = ["type": "queue-operation", "operation": op]; o["content"] = text; return o
        }
        func read(_ text: String, _ mode: String = "prompt") -> [String: Any] {
            ["type": "attachment", "attachment": ["type": "queued_command", "commandMode": mode, "prompt": [["type": "text", "text": text]]]]
        }
        let first = user("hola", cwd: "/w/p", at: "2026-01-01T10:00:00.000Z"), tool: [String: Any] = ["type": "assistant", "message": ["content": [["type": "tool_use", "name": "Bash"]]]]
        func seen(_ rest: [[String: Any]]) throws -> [String] {
            home.scanner.preview(file: try home.session("a", folder: "p", [first, tool] + rest)).filter { $0.kind == .user }.map { ($0.unread ? "?" : "") + $0.text }
        }
        #expect(try seen([queue("enqueue", "and this")]) == ["hola", "?and this"])
        #expect(try seen([queue("enqueue", "and this"), queue("remove", "and this"), read("and this"), tool]) == ["hola", "and this"])
        #expect(try seen([queue("enqueue", "<task-notification>x"), read("<task-notification>x", "task-notification")]) == ["hola"])
        let next = user("one", cwd: "/w/p", at: "2026-01-01T10:01:00.000Z")
        #expect(try seen([queue("enqueue", "one"), queue("enqueue", "two"), queue("dequeue"), next]) == ["hola", "one", "?two"])
        // The session was closed with something in its queue.
        #expect(try seen([queue("enqueue", "lost"), next]) == ["hola", "one"])
    }

    // MARK: Delete

    @Test func deletingTakesTheConversationAndItsFolderOnly() throws {
        let f = try home.session("a", folder: "p", [user("hola", cwd: "/w/p", at: "2026-01-01T10:00:00.000Z")])
        try home.session("b", folder: "p", [user("otra", cwd: "/w/p", at: "2026-01-01T10:00:00.000Z")])
        try FileManager.default.createDirectory(at: f.deletingPathExtension(), withIntermediateDirectories: true)
        var gone: [String] = []
        try AppStore.discard(f) { gone.append($0.lastPathComponent) }
        #expect(gone == ["a.jsonl", "a"])
    }

    @Test func ifTheTrashFailsNothingElseIsTouched() throws {
        let f = try home.session("a", folder: "p", [user("hola", cwd: "/w/p", at: "2026-01-01T10:00:00.000Z")])
        try FileManager.default.createDirectory(at: f.deletingPathExtension(), withIntermediateDirectories: true)
        var tries = 0
        #expect(throws: CocoaError.self) { try AppStore.discard(f) { _ in tries += 1; throw CocoaError(.fileWriteNoPermission) } }
        #expect(tries == 1)
    }

    // MARK: Scheduled work

    @Test func timersCountOnlyIfThisProcessSetThem() throws {
        func call(_ at: String) -> [String: Any] {
            ["type": "assistant", "timestamp": at, "message": ["content": [["type": "tool_use", "name": "ScheduleWakeup"]]]]
        }
        let start = try #require(parseISODate("2026-01-02T00:00:00.000Z"))
        let old = try home.session("a", folder: "p", [call("2026-01-01T00:00:00.000Z")])
        let new = try home.session("b", folder: "p", [call("2026-01-01T00:00:00.000Z"), call("2026-01-03T00:00:00.000Z")])
        let talk = try home.session("c", folder: "p", [user("usa \"name\":\"ScheduleWakeup\"", cwd: "/w/p", at: "2026-01-03T00:00:00.000Z")])
        #expect(!SessionInspection.hasScheduledWork(in: old, since: start))
        #expect(SessionInspection.hasScheduledWork(in: new, since: start))
        #expect(!SessionInspection.hasScheduledWork(in: talk, since: start))
        // The list of tools Claude writes down isn't using them, and doesn't hide a real use before it.
        let list: [String: Any] = ["type": "attachment", "timestamp": "2026-01-04T00:00:00.000Z", "attachment": ["tools": [["name": "ScheduleWakeup"]]]]
        #expect(!SessionInspection.hasScheduledWork(in: try home.session("d", folder: "p", [list]), since: start))
        #expect(SessionInspection.hasScheduledWork(in: try home.session("e", folder: "p", [call("2026-01-03T00:00:00.000Z"), list]), since: start))
    }

    @Test func aSubagentWritingCountsAsActivity() throws {
        let f = try home.session("a", folder: "p", [user("hola", cwd: "/w/p", at: "2026-01-01T10:00:00.000Z")])
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1000)], ofItemAtPath: f.path)
        #expect(SessionInspection.lastWrite(of: f) == Date(timeIntervalSince1970: 1000))
        let sub = f.deletingPathExtension().appendingPathComponent("subagents")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: sub.appendingPathComponent("agent.jsonl"))
        #expect(SessionInspection.lastWrite(of: f) > Date().addingTimeInterval(-60))
    }

    @Test func codexMessagesWithAnImageAreShown() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("codex-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: f) }
        func said(_ content: [[String: Any]]) -> [String: Any] { ["type": "response_item", "payload": ["type": "message", "role": "user", "content": content]] }
        func text(_ t: String) -> [String: Any] { ["type": "input_text", "text": t] }
        try jsonl([said([text("<environment_context>…")]),
                   said([text("<image name=[Image #1]>"), ["type": "input_image", "image_url": "data:"], text("</image>"), text("[Image #1] What is this?")])]).write(to: f)
        #expect(CodexSessions.preview(file: f).map(\.text) == ["[Image #1] What is this?"])
    }

    @Test func codexCountsItsTokensAndLimits() throws {
        let home = try FakeHome(), now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        let dir = CodexSessions.root.appendingPathComponent("2026/01/01")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent("rollout-a.jsonl"), counter = CodexCounter()
        // One from yesterday, one from today, and the same one written again with newer limits.
        try jsonl([codexCount(now.addingTimeInterval(-86_400), total: 100, last: 100, pct: 1), codexCount(now, total: 300, last: 200, pct: 2),
                   codexCount(now.addingTimeInterval(1), total: 300, last: 200, pct: 3)]).write(to: f)
        #expect(counter.session(f) == TokenUsage(context: 200, total: 300, output: 30, messages: 2, window: 1000))
        var u = counter.overview(now: now)
        #expect(u.today.total == 200 && u.today.messages == 1)
        #expect(u.limits.map(\.minutes) == [300, 10_080] && u.limits.map(\.percent) == [3, 12])
        // What is added later counts on top, and the limits come from the latest answer of any session.
        let h = try FileHandle(forWritingTo: f); try h.seekToEnd()
        try h.write(contentsOf: jsonl([codexCount(now.addingTimeInterval(9), total: 350, last: 50, pct: 4)])); try h.close()
        try jsonl([codexCount(now.addingTimeInterval(5), total: 70, last: 70, pct: 9)]).write(to: dir.appendingPathComponent("rollout-b.jsonl"))
        u = counter.overview(now: now)
        #expect(u.today.total == 320 && u.today.messages == 3 && u.limits.first?.percent == 4)
        _ = home
    }

    @Test func aCodexLimitPastItsTimeStartsAgain() {
        let l = CodexLimit(minutes: 300, percent: 80, reset: Date(timeIntervalSince1970: 100))
        #expect(l.current(Date(timeIntervalSince1970: 99)).percent == 80)
        #expect(l.current(Date(timeIntervalSince1970: 100)).percent == 0)
    }
}
