import Foundation
import Testing
@testable import Hypercoder

@MainActor @Suite struct FlowTests {
    private func step(_ id: String, _ inputs: [String] = [], edit: Bool = false) -> FlowStep { FlowStep(id: id, name: id, prompt: "{{prompt}}", canEdit: edit, inputs: inputs) }

    /// Answers when told to, noting the order.
    final class Fake {
        var started: [String] = []
        var prompts: [String: String] = [:]
        var pending: [String: FlowStep] = [:]
        @MainActor func attach(_ r: FlowRun) { r.execute = { s, p, _, _, _ in self.started.append(s.id); self.prompts[s.id] = p; self.pending[s.id] = s } }
        @MainActor func finish(_ r: FlowRun, _ id: String, _ text: String, error: String? = nil) { r.finished(pending[id]!, .init(text: text, session: nil, error: error)) }
    }

    @Test func parallelStepsStartTogetherAndTheLastOneGetsAllAnswers() {
        let r = FlowRun(Workflow(name: "w", steps: [step("a"), step("b"), step("c", ["a", "b"])]), prompt: "hola", project: "/")
        let f = Fake(); f.attach(r); r.advance()
        #expect(f.started == ["a", "b"])
        f.finish(r, "b", "dos")
        #expect(f.started == ["a", "b"] && r.isRunning)
        f.finish(r, "a", "uno")
        #expect(f.started == ["a", "b", "c"] && f.prompts["c"]!.contains("uno") && f.prompts["c"]!.contains("dos"))
        f.finish(r, "c", "tres")
        #expect(!r.isRunning && r.final == "tres" && !r.failed)
    }

    @Test func aFailureStopsOnlyWhatDependsOnIt() {
        let r = FlowRun(Workflow(name: "w", steps: [step("a"), step("b"), step("c", ["a"])]), prompt: "x", project: "/")
        let f = Fake(); f.attach(r); r.advance()
        f.finish(r, "a", "", error: "mal"); f.finish(r, "b", "bien")
        #expect(r.result("c").state == .stopped && !r.isRunning && r.failed && r.final == "bien")
    }

    @Test func aJoinGoesOnWithWhoeverAnswered() {
        let r = FlowRun(Workflow(name: "w", steps: [step("a"), step("b"), step("c", ["a", "b"])]), prompt: "x", project: "/")
        let f = Fake(); f.attach(r); r.advance()
        f.finish(r, "a", "", error: "detalle interno"); f.finish(r, "b", "bien")
        #expect(f.prompts["c"]!.contains("bien") && !f.prompts["c"]!.contains("detalle interno"))
        f.finish(r, "c", "final")
        #expect(r.final == "final" && r.failed)
    }

    @Test func stepsOfARunStayOutOfTheLists() {
        func s(_ id: String, _ first: String) -> ScannedSession { ScannedSession(id: id, cwd: "/", file: URL(fileURLWithPath: "/x"), modified: Date(), customTitle: nil, aiTitle: nil, firstPrompt: first, kind: .codex) }
        #expect(FlowSessions.visible([s("a", String(FlowText.stepRules.prefix(90))), s("b", "hola")]).map(\.id) == ["b"])
    }

    @Test func stepsThatEditTakeTurns() {
        let r = FlowRun(Workflow(name: "w", steps: [step("a", edit: true), step("b", edit: true), step("c")]), prompt: "x", project: "/")
        let f = Fake(); f.attach(r); r.advance()
        #expect(f.started == ["a", "c"])
        f.finish(r, "a", "ya")
        #expect(f.started == ["a", "c", "b"])
    }

    @Test func stoppingLeavesNothingWaiting() {
        let r = FlowRun(Workflow(name: "w", steps: [step("a"), step("b", ["a"])]), prompt: "x", project: "/")
        let f = Fake(); f.attach(r); r.advance(); r.stop()
        #expect(r.result("b").state == .stopped && r.isRunning)
        f.finish(r, "a", "", error: "cortado")
        #expect(!r.isRunning && f.started == ["a"] && r.result("a").state == .stopped)
    }

    @Test func boxesCannotFormACircle() {
        var w = Workflow(name: "w", steps: [step("a"), step("b", ["a"]), step("c", ["b"])])
        #expect(!w.canConnect("c", to: "a") && !w.canConnect("a", to: "a") && !w.canConnect("a", to: "b") && w.canConnect("a", to: "c"))
        w.remove("b")
        #expect(w.step("c")?.inputs == [] && Workflow.last(w.steps).map(\.id) == ["a", "c"])
    }

    @Test func instructionsAreFilledInOnePass() {
        let t = FlowText.fill("A {{prompt}} B {{ respuestas }}", prompt: "usa {{answers}}", answers: [("x", "ver {{prompt}}")])
        #expect(t == "A usa {{answers}} B ### x\n\nver {{prompt}}")
        let missing = FlowText.fill("Resume", prompt: "tema", answers: [("x", "dato")])
        #expect(missing.hasPrefix("Resume") && missing.contains("tema") && missing.contains("dato"))
    }

    @Test func templatesAreValid() {
        for t in FlowTemplate.allCases {
            let w = t.make(), ids = Set(w.steps.map(\.id))
            #expect(!w.steps.isEmpty && w.steps.allSatisfy { !$0.prompt.isEmpty && $0.inputs.allSatisfy(ids.contains) && !w.ancestors(of: $0.id).contains($0.id) })
            #expect(Workflow.last(w.steps).count == 1)
        }
    }

    @Test func swarmDividesWorkAndEndsWithinItsRounds() {
        var setup = SwarmSetup(); setup.agents = 2; setup.rounds = 1; setup.team = [.codex, .cursor]
        let r = FlowRun(swarm: setup, goal: "meta", project: "/")
        let f = Fake(); f.attach(r); r.advance()
        let first = f.started[0]
        f.finish(r, first, #"Claro: {"tasks":[{"agent":"codex","title":"T1","instruction":"haz 1"},{"agent":"claude","title":"T2","instruction":"haz 2"},{"agent":"codex","title":"T3","instruction":"sobra"}],"answer":""}"#)
        #expect(f.started.count == 3 && r.data.steps.count == 4)
        #expect(r.data.steps[2].agent == .cursor) // Claude isn't in the team
        #expect(f.prompts[f.started[1]]!.contains("haz 1"))
        f.finish(r, f.started[1], "hecho 1"); f.finish(r, f.started[2], "", error: "roto")
        let last = f.started[3]
        #expect(f.prompts[last]!.contains("hecho 1") && f.prompts[last]!.contains("roto"))
        f.finish(r, last, #"{"tasks":[{"agent":"codex","title":"más","instruction":"más"}],"answer":"fin"}"#) // no rounds left
        #expect(!r.isRunning && r.final == "fin" && r.data.steps.count == 4 && f.started.count <= setup.mostRuns)
    }

    @Test func plansAreReadLeniently() {
        #expect(SwarmPlan.read("Sin JSON", team: [.claude], agents: 3) == SwarmPlan(answer: "Sin JSON"))
        #expect(SwarmPlan.read("```json\n{\"tasks\": [], \"answer\": \"ya {está}\"}\n```", team: [.claude], agents: 3).answer == "ya {está}")
        #expect(SwarmPlan.read("uso {llaves} y {\"tasks\":[{\"instruction\":\"x\"}]}", team: [.codex], agents: 3).tasks.first?.agent == .codex)
    }

    @Test func answersOfEachProgram() {
        let c = HeadlessAgent.answer(.claude, out: #"{"type":"result","result":"ok","session_id":"s1","is_error":false}"#, err: "", file: "", code: 0)
        #expect(c.text == "ok" && c.session == "s1" && c.error == nil)
        let x = HeadlessAgent.answer(.codex, out: "{\"type\":\"thread.started\",\"thread_id\":\"t1\"}\n{\"type\":\"turn.started\"}", err: "ruido", file: "hola\n", code: 0)
        #expect(x.text == "hola" && x.session == "t1" && x.error == nil)
        let g = HeadlessAgent.answer(.cursor, out: "{\"type\":\"assistant\"}\n{\"type\":\"result\",\"result\":\"sí\",\"session_id\":\"g1\"}\n", err: "", file: "", code: 0)
        #expect(g.text == "sí" && g.session == "g1")
        #expect(HeadlessAgent.answer(.cursor, out: "", err: "no hay sesión", file: "", code: 1).error == "no hay sesión")
        #expect(HeadlessAgent.answer(.claude, out: #"{"type":"result","result":"límite","is_error":true}"#, err: "", file: "", code: 1).error == "límite")
    }

    @Test func onlyStepsAllowedToCanEdit() {
        for k in [AgentKind.claude] {
            var s = FlowStep(name: "a", agent: k)
            let read = HeadlessAgent.command(s, claude: "/c", env: [:], promptFile: "p", answerFile: "a")!.args
            #expect(read.contains("--tools") && !read.contains { $0.contains("Edit") || $0.contains("Bash") })
            s.canEdit = true
            #expect(!HeadlessAgent.command(s, claude: "/c", env: [:], promptFile: "p", answerFile: "a")!.args.contains("--tools"))
        }
    }

    @Test func aSessionsLastAnswerIsTheStartingText() {
        let m = [PreviewMessage(id: 0, kind: .user, text: "vieja"), PreviewMessage(id: 1, kind: .assistant, text: "no"), PreviewMessage(id: 2, kind: .user, text: "pregunta"),
                 PreviewMessage(id: 3, kind: .assistant, text: "parte 1"), PreviewMessage(id: 4, kind: .tools, text: "Read"), PreviewMessage(id: 5, kind: .assistant, text: "parte 2")]
        let t = FlowStore.starting(m)
        #expect(t.contains("pregunta") && t.contains("parte 1") && t.contains("parte 2") && !t.contains("vieja") && !t.contains("Read"))
        #expect(FlowStore.starting([]) == "")
    }
}
