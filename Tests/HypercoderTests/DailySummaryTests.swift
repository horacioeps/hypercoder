import Foundation
import Testing
@testable import Hypercoder

@Suite struct DailySummaryTests {
    private func at(_ day: Int, _ hour: Int = 10) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))! }

    @Test func onlyThatDay() {
        let t = [SessionTurn(key: "a", asked: "Plant", date: at(20, 23)), SessionTurn(key: "b", asked: "Water", date: at(21, 0)), SessionTurn(key: "c", asked: "Prune", date: at(22))]
        #expect(DailyWriter.only("2026-12-21", t, born: nil, modified: at(22))?.map(\.key) == ["b"])
        #expect(DailyWriter.only("2026-12-25", t, born: nil, modified: at(22)) == [])
        // Without dates: only a session that began and ended that day.
        let c = [SessionTurn(key: "0", asked: "Plant"), SessionTurn(key: "1", asked: "Water")]
        #expect(DailyWriter.only("2026-12-21", c, born: at(21, 9), modified: at(21, 12))?.map(\.key) == ["0", "1"])
        #expect(DailyWriter.only("2026-12-21", c, born: at(20), modified: at(21)) == nil)
        #expect(DailyWriter.only("2026-12-21", c, born: at(21), modified: at(22)) == nil)
        #expect(DailyWriter.only("2026-12-21", [], born: at(21), modified: at(21)) == [])
        #expect(DailyWriter.only("2026-12-25", c, born: at(21), modified: at(22)) == [])
        // Its only message is from when it began, though the answer took until the next day.
        #expect(DailyWriter.only("2026-12-21", [c[0]], born: at(21), modified: at(22))?.count == 1 && DailyWriter.only("2026-12-22", [c[0]], born: at(21), modified: at(22)) == [])
    }

    private func turn(_ s: String, _ k: String, _ kind: AgentKind = .claude) -> DailyTurn { .init(session: s, kind: kind, turn: SessionTurn(key: k, asked: "ask " + k, said: ["did " + k])) }
    private var work: [DailyWork] {
        [.init(project: "/Users/x/Garden", seconds: 600, sessions: [.init(id: "s1", title: "Beds", turns: [turn("s1", "a"), turn("s1", "b")])]),
         .init(project: "/Users/x/Meadow", sessions: [.init(id: "s2", title: "Map", turns: [turn("s2", "0-go", .codex)]), .init(id: "s3", title: "Paths", turns: [turn("s3", "0-go", .codex)])])]
    }
    private func name(_ p: String) -> String { (p as NSString).lastPathComponent }
    private func note() -> DailyNote {
        var n = DailyNote(day: "2026-12-21")
        for t in work.flatMap(\.turns) where t.key != "b" { n.requests[t.key] = .init(key: t.turn.key, size: t.turn.size, date: nil, asked: "Asked " + t.key, done: "Done", state: .done) }
        return n
    }

    @Test func whatIsNew() {
        // Two Codex sessions that begin the same are two.
        #expect(note().requests.count == 3 && note().missing(work).map(\.key) == ["b"])
        var later = work; later[0].sessions[0].turns[0] = .init(session: "s1", kind: .claude, turn: SessionTurn(key: "a", asked: "ask a", said: ["did a and more"]))
        #expect(note().missing(later).map(\.key) == ["a", "b"])
    }

    @Test func asksByProject() {
        let q = DailyWriter.question(note(), work, name: name)
        #expect(q.contains("# Project 1: Garden\nSession: Beds\n- [done] Asked a → Done") && q.contains("# Project 2: Meadow\nSession: Map\n- [done] Asked s2/0-go → Done\nSession: Paths"))
    }

    @Test func readsAndWrites() throws {
        let n = try #require(DailyWriter.read(#"{"line":"A day of garden.","projects":[{"n":2,"text":"A map.","done":[],"left":["Print it",""]},{"n":1,"text":"The beds.","done":["Tomatoes in"],"left":[]}]}"#, into: note(), work, name: name))
        #expect(n.projects.map(\.name) == ["Garden", "Meadow"] && n.projects[0].seconds == 600 && n.projects[1].left == ["Print it"] && n.isWhole)
        #expect(DailyWriter.markdown(n, title: "Monday") == "# Monday\n\nA day of garden.\n\n## Garden\n\nThe beds.\n\n- Tomatoes in\n\n## Meadow\n\nA map.\n\n**Left to do**\n\n- [ ] Print it\n")
        // With a project hidden, the sentence that names it goes too.
        #expect(DailyWriter.markdown(n, title: "Monday", hidden: { $0.hasSuffix("Meadow") }) == "# Monday\n\n## Garden\n\nThe beds.\n\n- Tomatoes in\n")
        // One project missing isn't a whole day.
        #expect(DailyWriter.read(#"{"line":"A day.","projects":[{"n":1,"text":"The beds."}]}"#, into: note(), work, name: name) == nil)
        #expect(DailyWriter.read("nothing", into: note(), work, name: name) == nil)
    }
}
