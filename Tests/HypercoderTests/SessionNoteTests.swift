import Foundation
import Testing
@testable import Hypercoder

@Suite struct SessionNoteTests {
    private func line(_ o: [String: Any]) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self) }
    private func user(_ id: String, _ text: String) -> String { line(["type": "user", "uuid": id, "timestamp": "2026-12-20T10:00:00.000Z", "message": ["role": "user", "content": text]]) }
    private func says(_ text: String) -> String { line(["type": "assistant", "message": ["role": "assistant", "content": [["type": "text", "text": text]]]]) }

    @Test func claudeTurns() {
        let file = [
            user("a", "Plant the tomatoes"), says("Looking at the bed"),
            line(["type": "user", "uuid": "x", "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": "1", "content": "\"type\":\"text\""]]]]),
            line(["type": "attachment", "attachment": ["type": "queued_command", "commandMode": "prompt", "prompt": "and the peppers", "origin": ["kind": "human"]]]),
            line(["type": "attachment", "attachment": ["type": "queued_command", "commandMode": "task-notification", "prompt": "a task ended"]]),
            says("Planted"),
            line(["type": "user", "uuid": "i", "message": ["role": "user", "content": "[Image: original 10x10]"]]),
            line(["type": "assistant", "isSidechain": true, "message": ["role": "assistant", "content": [["type": "text", "text": "a helper"]]]]),
            user("b", "Thanks"),
        ].joined(separator: "\n")
        let t = TurnReader.claude(Data(file.utf8))
        #expect(t.map(\.key) == ["a", "b"])
        #expect(t[0].asked == "Plant the tomatoes\n\nand the peppers")
        #expect(t[0].said == ["Looking at the bed", "Planted"] && t[0].date != nil && t[1].said.isEmpty)
    }

    @Test func otherAgentsTurns() {
        let m = [PreviewMessage(id: 1, kind: .assistant, text: "hello"), PreviewMessage(id: 2, kind: .user, text: "go on"), PreviewMessage(id: 3, kind: .tools, text: "Used 1 tool"),
                 PreviewMessage(id: 4, kind: .assistant, text: "done"), PreviewMessage(id: 5, kind: .user, text: "go on")]
        let t = TurnReader.others(m)
        #expect(t.count == 2 && t[0].said == ["done"] && t[0].key != t[1].key)
    }

    private let turns = (1...4).map { SessionTurn(key: "k\($0)", asked: "ask \($0)", said: ["answer \($0)"]) }
    private func note() -> SessionNote {
        var n = SessionNote(id: "s", project: "/Users/x/Garden")
        n.add(NoteWriter.read(#"Here: {"requests":[{"n":2,"asked":"Two","done":"Did two","state":"part"},{"n":1,"asked":"One","done":"Did one","state":"done"},{"n":3,"asked":"Three","done":"","state":"odd"},{"n":9,"asked":"None","done":""}]}"#, for: Array(turns.prefix(3)))!, order: turns)
        return n
    }

    @Test func readsAndKeepsOrder() {
        var n = note()
        #expect(n.requests.map(\.key) == ["k1", "k2", "k3"] && n.requests.map(\.state) == [.done, .part, .talk] && !n.isWhole)
        #expect(n.missing(turns).map(\.key) == ["k4"])
        // The second answer went on, and the first message is no longer there.
        var later = turns; later[1].said.append("and more"); later.removeFirst()
        #expect(n.missing(later).map(\.key) == ["k2", "k4"])
        n.add([], order: later)
        #expect(n.requests.map(\.key) == ["k2", "k3"])
        #expect(NoteWriter.read("no JSON", for: turns) == nil && NoteWriter.read(#"{"requests":[]}"#, for: turns) == nil)
    }

    @Test func levels() throws {
        // The third is in no subject; the second, repeated, only in the first one that names it.
        let n = try #require(NoteWriter.read(#"{"line":"A garden","points":[{"title":"Beds","text":"Ready","requests":[1,2]},{"title":"Water","text":"","requests":[2,7]}],"left":["Buy a hose",""]}"#, into: note()))
        #expect(n.points.map(\.requests) == [["k1", "k2"], []] && n.left == ["Buy a hose"] && n.isWhole)
        func ids(_ l: NoteLevel, _ f: Set<String> = []) -> [String] { NoteRow.make(n, turns: turns, level: l, flipped: f).map(\.id) }
        #expect(ids(.line).isEmpty)
        #expect(ids(.points) == ["p0", "p1", "others"])
        #expect(ids(.points, ["p0", "rk2"]) == ["p0", "rk1", "rk2", "tk2", "p1", "others"])
        #expect(ids(.requests, ["p0"]) == ["p0", "p1", "others", "rk3", "rk4"])
        #expect(ids(.everything).filter { $0.hasPrefix("t") }.count == 4)
        // Without a note, the requests as they are.
        #expect(NoteRow.make(nil, turns: turns, level: .points, flipped: []).map(\.id) == ["rk1", "rk2", "rk3", "rk4"])
        #expect(NoteWriter.read(#"{"line":""}"#, into: note()) == nil)

        let short = NoteText.markdown(n, title: "Garden", turns: turns, level: .line), all = NoteText.markdown(n, title: "Garden", turns: turns, level: .everything)
        #expect(short == "# Garden\n\nA garden\n")
        #expect(all.contains("## Beds\n\nReady\n\n- ✓ **One** Did one\n\n> ask 1\n\nanswer 1") && all.contains("- Buy a hose"))
        #expect(try JSONDecoder().decode(SessionNote.self, from: JSONEncoder().encode(n)).points == n.points)
    }

    @Test func languageAndEmptyResults() {
        func asks(_ t: [String]) -> [SessionTurn] { t.enumerated().map { SessionTurn(key: "\($0)", asked: $1, said: ["The beds are ready"]) } }
        #expect(NoteWriter.language(asks(["Can people book a plot from the page?", "make the green a bit darker"])) == "English")
        #expect(NoteWriter.language(asks(["¿Se puede reservar una parcela desde la página?", "pon el verde un poco más oscuro"])) == "Spanish")
        // Without a result, what the agent said.
        #expect(NoteWriter.read(#"{"requests":[{"n":1,"asked":"One","done":"","state":"done"}]}"#, for: asks(["one"]))?.first?.done == "The beds are ready")
    }

    @Test func batches() {
        #expect(NoteWriter.batches([]).isEmpty)
        let many = (0..<60).map { SessionTurn(key: "\($0)", asked: "a", said: ["b"]) }
        #expect(NoteWriter.batches(many).map(\.count) == [25, 25, 10])
        let long = (0..<4).map { SessionTurn(key: "\($0)", asked: String(repeating: "a", count: 9000), said: [String(repeating: "b", count: 9000)]) }
        #expect(NoteWriter.batches(long, characters: 12_000).map(\.count) == [2, 2])
        #expect(NoteWriter.question(long).contains("## Request 4"))
    }
}
