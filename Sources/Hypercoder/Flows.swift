import AppKit
import SwiftUI
import UserNotifications

// Workflows (steps you draw) and swarms (a coordinator decides the steps as it goes). Each step runs an agent
// without a terminal, on this Mac, and hands its answer to the next ones.

struct FlowStep: Codable, Identifiable, Equatable {
    var id = UUID().uuidString.lowercased()
    var name: String
    var agent: AgentKind = .claude
    /// Empty: the one that agent uses by default.
    var model = ""
    /// May contain {{prompt}} (what you ask) and {{respuestas}} / {{answers}} (of the steps it receives from).
    var prompt = ""
    var canEdit = false
    /// Steps whose answers it receives; empty = it starts from your prompt.
    var inputs: [String] = []
    var x: Double = 0
    var y: Double = 0
    /// Turn of a swarm's coordinator (1, 2…).
    var turn: Int? = nil
}

struct Workflow: Codable, Identifiable, Equatable {
    var id = UUID().uuidString.lowercased()
    var name: String
    var steps: [FlowStep]

    func step(_ id: String) -> FlowStep? { steps.first { $0.id == id } }

    /// Every step that has to run before that one.
    func ancestors(of id: String) -> Set<String> {
        var out = Set<String>(), next = step(id)?.inputs ?? []
        while let n = next.popLast() { if out.insert(n).inserted { next += step(n)?.inputs ?? [] } }
        return out
    }

    /// Joining them may not close a circle.
    func canConnect(_ from: String, to: String) -> Bool {
        from != to && step(from) != nil && step(to)?.inputs.contains(from) == false && !ancestors(of: from).contains(to)
    }

    mutating func connect(_ from: String, to: String) {
        guard canConnect(from, to: to), let i = steps.firstIndex(where: { $0.id == to }) else { return }
        steps[i].inputs.append(from)
    }

    mutating func remove(_ id: String) {
        steps.removeAll { $0.id == id }
        for i in steps.indices { steps[i].inputs.removeAll { $0 == id } }
    }

    /// Steps nobody receives from: their answers are the result.
    static func last(_ steps: [FlowStep]) -> [FlowStep] {
        let used = Set(steps.flatMap(\.inputs))
        return steps.filter { !used.contains($0.id) }
    }
}

enum FlowText {
    /// The text a step gets. What its instructions don't mention is added at the end, so nothing is lost by forgetting it.
    static func fill(_ template: String, prompt: String, answers: [(name: String, text: String)]) -> String {
        let joined = answers.map { "### \($0.name)\n\n\($0.text)" }.joined(separator: "\n\n")
        // In one pass: an answer may contain the same marks.
        var out = "", rest = Substring(template), hasPrompt = false, hasAnswers = false
        while let r = rest.range(of: "\\{\\{ *(prompt|respuestas|answers) *\\}\\}", options: .regularExpression) {
            out += rest[..<r.lowerBound]
            if rest[r].contains("prompt") { out += prompt; hasPrompt = true } else { out += joined; hasAnswers = true }
            rest = rest[r.upperBound...]
        }
        out += rest
        if !hasPrompt, !prompt.isEmpty { out += (out.isEmpty ? "" : "\n\n" + tr("Petición original:") + "\n\n") + prompt }
        if !hasAnswers, !joined.isEmpty { out += "\n\n" + tr("Respuestas anteriores:") + "\n\n" + joined }
        return out
    }

    /// Added to every step: your own rules (saving the session, syncing the repository…) are for conversations.
    static var stepRules: String {
        tr("Eres un paso de un proceso automático: nadie puede contestarte. Responde solo con el resultado, completo, porque es lo único que recibe el paso siguiente, y en el idioma de la petición. No guardes la sesión, no escribas históricos y no hagas commit ni push.")
    }
}

// MARK: Templates

enum FlowTemplate: String, CaseIterable, Identifiable {
    case chain, consensus, review, build, blank
    var id: String { rawValue }

    var name: String {
        switch self {
        case .chain: return tr("Revisión en cadena")
        case .consensus: return tr("Consenso de tres")
        case .review: return tr("Revisar una respuesta")
        case .build: return tr("Planear, hacer y revisar")
        case .blank: return tr("Workflow vacío")
        }
    }

    func make() -> Workflow {
        func s(_ name: String, _ agent: AgentKind, _ prompt: String, _ col: Double, _ row: Double, from: [FlowStep] = [], edit: Bool = false) -> FlowStep {
            FlowStep(name: name, agent: agent, prompt: prompt, canEdit: edit, inputs: from.map(\.id), x: FlowLayout.x(col), y: FlowLayout.y(row))
        }
        let improve = tr("Revisa la respuesta anterior a esta petición. Corrige los errores, comprueba lo dudoso, añade lo que falte y devuelve la versión mejorada completa, no solo comentarios.") + "\n\n" + tr("Petición:") + "\n{{prompt}}\n\n{{respuestas}}"
        let critic = tr("Busca errores, huecos y afirmaciones sin apoyo en este texto. Di qué cambiarías y por qué, de lo más grave a lo menos.") + "\n\n{{prompt}}"
        switch self {
        case .chain:
            let a = s(tr("Claude responde"), .claude, "{{prompt}}", 0, 0)
            let b = s(tr("Codex revisa"), .codex, improve, 1, 0, from: [a])
            let c = s(tr("Cursor revisa"), .cursor, improve, 2, 0, from: [b])
            return Workflow(name: name, steps: [a, b, c])
        case .consensus:
            let all = [s("Claude", .claude, "{{prompt}}", 0, 0), s("Codex", .codex, "{{prompt}}", 0, 1), s("Cursor", .cursor, "{{prompt}}", 0, 2)]
            let end = s(tr("Consenso"), .claude, tr("Varios modelos han contestado por separado a la misma petición. Escribe la mejor respuesta única: quédate con lo que coincide, decide razonando donde discrepan y descarta lo que no se sostenga. Termina con una lista corta de las discrepancias importantes.") + "\n\n" + tr("Petición:") + "\n{{prompt}}\n\n{{respuestas}}", 1, 1, from: all)
            return Workflow(name: name, steps: all + [end])
        case .review:
            let a = s(tr("Codex critica"), .codex, critic, 0, 0), b = s(tr("Cursor critica"), .cursor, critic, 0, 1)
            let end = s(tr("Versión final"), .claude, tr("Este es un texto y las críticas de dos revisores. Comprueba qué críticas tienen razón y escribe la versión corregida. Al final, di en pocas líneas qué has cambiado y qué crítica has descartado.") + "\n\n" + tr("Texto:") + "\n{{prompt}}\n\n{{respuestas}}", 1, 0.5, from: [a, b])
            return Workflow(name: name, steps: [a, b, end])
        case .build:
            let a = s(tr("Claude planea"), .claude, tr("Mira el proyecto y escribe un plan concreto para esto, con los ficheros que hay que tocar. No cambies nada.") + "\n\n{{prompt}}", 0, 0)
            let b = s(tr("Codex lo hace"), .codex, tr("Haz en este proyecto lo que dice el plan. Al acabar, di qué ficheros has cambiado y qué has comprobado.") + "\n\n" + tr("Petición:") + "\n{{prompt}}\n\n{{respuestas}}", 1, 0, from: [a], edit: true)
            let c = s(tr("Claude revisa"), .claude, tr("Revisa los ficheros que se acaban de cambiar en este proyecto. Di si cumplen la petición y qué errores ves, con fichero y línea. No cambies nada.") + "\n\n" + tr("Petición:") + "\n{{prompt}}\n\n{{respuestas}}", 2, 0, from: [b])
            return Workflow(name: name, steps: [a, b, c])
        case .blank:
            return Workflow(name: name, steps: [s(tr("Paso \(1)"), .claude, "{{prompt}}", 0, 0)])
        }
    }
}

enum FlowLayout {
    static let node = CGSize(width: 158, height: 62)
    static let first = 122.0
    static func x(_ col: Double) -> Double { first + col * 188 }
    static func y(_ row: Double) -> Double { 18 + row * 82 }
}

// MARK: Swarm

struct SwarmSetup: Codable, Equatable {
    var coordinator: AgentKind = .claude
    var team: [AgentKind] = [.claude, .codex, .cursor]
    /// Agents at most in each round, and rounds of work at most: together they bound what it can spend.
    var agents = 3
    var rounds = 2
    var canEdit = false

    var mostRuns: Int { rounds * (agents + 1) + 1 }
}

/// What the coordinator decides after each round.
struct SwarmPlan: Equatable {
    struct Task: Equatable { let agent: AgentKind; let title: String; let instruction: String }
    var answer: String?
    var tasks: [Task] = []

    /// Reads its JSON, alone or inside other text. Without a usable one, the text itself is the answer.
    static func read(_ text: String, team: [AgentKind], agents: Int, mustEnd: Bool = false) -> SwarmPlan {
        guard let o = json(in: text) else { return SwarmPlan(answer: text) }
        let tasks = (o["tasks"] as? [[String: Any]] ?? []).prefix(max(1, agents)).enumerated().compactMap { i, t -> Task? in
            guard let what = (t["instruction"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !what.isEmpty else { return nil }
            let asked = (t["agent"] as? String).flatMap { AgentKind(rawValue: $0.lowercased()) }
            let agent = asked.flatMap { team.contains($0) ? $0 : nil } ?? (team.isEmpty ? .claude : team[i % team.count])
            return Task(agent: agent, title: (t["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? agent.label, instruction: what)
        }
        let answer = (o["answer"] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        if tasks.isEmpty || mustEnd { return SwarmPlan(answer: answer ?? text) }
        return SwarmPlan(answer: nil, tasks: tasks)
    }

    private static func json(in text: String) -> [String: Any]? {
        // The outermost braces, whatever is around them. Each «{» is tried because the text before may have its own.
        guard let end = text.lastIndex(of: "}") else { return nil }
        var from = text.startIndex
        while let start = text[from...].firstIndex(of: "{"), start < end {
            if let o = (try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8))) as? [String: Any], o["tasks"] != nil || o["answer"] != nil { return o }
            from = text.index(after: start)
        }
        return nil
    }

    /// `round` starts at 1; after the last round of work it can only answer.
    static func coordinatorPrompt(goal: String, setup: SwarmSetup, round: Int, reports: [(name: String, text: String)]) -> String {
        let mustEnd = round > setup.rounds
        var p = tr("Coordinas un equipo de agentes que trabaja para cumplir este objetivo:") + "\n\n\(goal)\n\n"
        if !reports.isEmpty { p += tr("Lo que han entregado hasta ahora:") + "\n\n" + reports.map { "### \($0.name)\n\n\($0.text)" }.joined(separator: "\n\n") + "\n\n" }
        if mustEnd {
            p += tr("Ya no quedan rondas. Escribe la respuesta final completa.")
        } else {
            p += tr("Ronda \(round) de \(setup.rounds). Reparte trabajo a \(setup.agents) agentes como mucho, con tareas que se puedan hacer a la vez y sin repetirse. Cada agente solo ve su instrucción y el objetivo, así que explícalo todo en ella. Si ya puedes cumplir el objetivo, no repartas más y escribe la respuesta final.")
            p += "\n" + tr("Agentes disponibles:") + " " + setup.team.map(\.rawValue).joined(separator: ", ")
        }
        p += "\n\n" + tr("Contesta solo con este JSON, sin nada más:") + "\n"
        p += mustEnd ? #"{"tasks": [], "answer": "…"}"# : #"{"tasks": [{"agent": "\#(setup.team.first?.rawValue ?? "claude")", "title": "…", "instruction": "…"}], "answer": ""}"#
        return p
    }

    static func workerPrompt(goal: String, instruction: String) -> String {
        tr("Formas parte de un equipo con este objetivo:") + "\n\n\(goal)\n\n" + tr("Tu tarea, y solo esa:") + "\n\n\(instruction)"
    }
}

// MARK: Running an agent without a terminal

enum HeadlessAgent {
    struct Answer { var text = ""; var session: String?; var error: String? }

    /// Program and arguments. The instructions go through `promptFile` (Cursor) or the standard input (the others).
    static func command(_ s: FlowStep, claude: String, env: [String: String], promptFile: String, answerFile: String, session: String? = nil) -> (path: String, args: [String])? {
        let model = s.model.trimmingCharacters(in: .whitespaces)
        switch s.agent {
        case .claude:
            guard !claude.isEmpty else { return nil }
            // Without your connectors (mail, calendar…): nobody is there to approve what it does with them.
            var a = ["-p", "--output-format", "json", "--strict-mcp-config", "--append-system-prompt", FlowText.stepRules]
            a += s.canEdit ? ["--permission-mode", "auto"] : ["--tools", "Read,Grep,Glob,WebSearch,WebFetch"]
            a += session.map { ["--session-id", $0] } ?? []
            return (claude, a + (model.isEmpty ? [] : ["--model", model]))
        case .codex:
            guard let c = AgentProgram.command(.codex, id: nil, env: env) else { return nil }
            return (c.path, ["exec", "--json", "--skip-git-repo-check", "-s", s.canEdit ? "workspace-write" : "read-only", "-o", answerFile]
                    + (model.isEmpty ? [] : ["-m", model]) + ["-"])
        case .cursor:
            guard let c = AgentProgram.command(.cursor, id: nil, env: env) else { return nil }
            return (c.path, ["--prompt-file", promptFile, "--output-format", "streaming-messages-json", "--rules", FlowText.stepRules]
                    // Reading, without a terminal or connectors: it cancels the whole answer if it asks for something it may not do.
                    + (s.canEdit ? ["--sandbox", "workspace", "--permission-mode", "auto"]
                       : ["--sandbox", "read-only", "--permission-mode", "dontAsk", "--tools", "read_file,list_dir,grep,glob,web_search,web_fetch", "--disallowed-tools", "search_tool,use_tool"])
                    + (session.map { ["--session-id", $0] } ?? [])
                    + (model.isEmpty ? [] : ["--model", model]))
        }
    }

    /// Runs it off the main thread. `started` gets the process, to be able to stop it.
    static func run(_ s: FlowStep, prompt: String, cwd: String, claude: String, started: @escaping (Process) -> Void, done: @escaping (Answer) -> Void) {
        // A thread of its own: it only waits, maybe for many minutes, and the shared ones are few.
        Thread.detachNewThread {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("hypercoder-flow-\(UUID().uuidString.prefix(8))")
            defer { try? fm.removeItem(at: dir) }
            let session = UUID().uuidString.lowercased()
            if s.agent == .cursor { FlowSessions.hide(session) }
            var env = ShellEnv.get().env
            for k in ["CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "CLAUDE_CODE_SESSION_ID"] { env[k] = nil }
            func file(_ n: String) -> URL { dir.appendingPathComponent(n) }
            let text = s.agent == .codex ? FlowText.stepRules + "\n\n" + prompt : prompt // it takes no separate rules
            guard let c = command(s, claude: claude, env: env, promptFile: file("prompt").path, answerFile: file("answer").path, session: s.agent == .codex ? nil : session) else {
                done(Answer(error: tr("\(s.agent.label) no está instalado en este Mac."))); return
            }
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                for n in ["out", "err", "answer"] { try Data().write(to: file(n)) }
                try Data(text.utf8).write(to: file("prompt"))
                let p = Process()
                p.executableURL = URL(fileURLWithPath: c.path)
                p.arguments = c.args
                p.environment = env
                p.currentDirectoryURL = URL(fileURLWithPath: cwd)
                p.standardInput = s.agent == .cursor ? FileHandle.nullDevice : try FileHandle(forReadingFrom: file("prompt"))
                p.standardOutput = try FileHandle(forWritingTo: file("out"))
                p.standardError = try FileHandle(forWritingTo: file("err"))
                try p.run()
                started(p)
                p.waitUntilExit()
                func read(_ n: String) -> String { String(decoding: (try? Data(contentsOf: file(n))) ?? Data(), as: UTF8.self) }
                done(answer(s.agent, out: read("out"), err: read("err"), file: read("answer"), code: p.terminationStatus))
            } catch {
                done(Answer(error: error.localizedDescription))
            }
        }
    }

    static func answer(_ kind: AgentKind, out: String, err: String, file: String, code: Int32) -> Answer {
        var a = Answer()
        func object(_ s: Substring) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] }
        switch kind {
        case .claude, .cursor:
            // The last line with a result, whatever else it prints.
            if let o = out.split(separator: "\n").reversed().lazy.compactMap({ object($0) }).first(where: { $0["type"] as? String == "result" }) {
                a.text = o["result"] as? String ?? ""
                a.session = o["session_id"] as? String
                if o["is_error"] as? Bool == true { a.error = [a.text, String(err.suffix(800))].filter { !$0.isEmpty }.joined(separator: "\n\n") }
            }
        case .codex:
            a.text = file
            for l in out.split(separator: "\n") {
                guard let o = object(l) else { continue }
                if o["type"] as? String == "thread.started" { a.session = o["thread_id"] as? String }
                if o["type"] as? String == "turn.failed" || o["type"] as? String == "error" {
                    a.error = (o["error"] as? [String: Any])?["message"] as? String ?? o["message"] as? String ?? a.error
                }
            }
            if code == 0, !file.isEmpty { a.error = nil } // errors it got over
        }
        a.text = a.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.error == nil, code != 0 || a.text.isEmpty {
            let why = (err.isEmpty ? out : err).trimmingCharacters(in: .whitespacesAndNewlines).suffix(800)
            a.error = why.isEmpty ? tr("Ha terminado sin contestar (código \(Int(code))).") : String(why)
        }
        return a
    }
}

/// The conversations of the steps don't belong in your lists, unless you open them.
enum FlowSessions {
    private static let lock = NSLock()

    static func hide(_ id: String) { change("flowSessions") { $0.append(id) } }
    static func show(_ id: String) { change("flowOpened") { if !$0.contains(id) { $0.append(id) } } }

    private static func change(_ key: String, _ f: (inout [String]) -> Void) {
        lock.lock(); defer { lock.unlock() }
        var l = UserDefaults.standard.stringArray(forKey: key) ?? []
        f(&l)
        UserDefaults.standard.set(Array(l.suffix(2000)), forKey: key)
    }

    static func visible(_ all: [ScannedSession]) -> [ScannedSession] {
        let hidden = Set(UserDefaults.standard.stringArray(forKey: "flowSessions") ?? []), opened = Set(UserDefaults.standard.stringArray(forKey: "flowOpened") ?? [])
        // Codex picks its own id: its sessions are known by how they begin.
        let mark = FlowText.stepRules.prefix(40)
        return all.filter { opened.contains($0.id) || !(hidden.contains($0.id) || $0.kind == .codex && $0.firstPrompt?.hasPrefix(mark) == true) }
    }
}

// MARK: A run

struct StepResult: Codable, Equatable {
    enum State: String, Codable { case pending, running, done, failed, stopped }
    var state = State.pending
    var text = ""
    var session: String?
    var started: Date?
    var ended: Date?
}

@MainActor @Observable
final class FlowRun: Identifiable {
    /// What is kept on disk.
    struct Saved: Codable {
        var id: String, title: String, project: String, prompt: String, steps: [FlowStep], results: [String: StepResult]
        var swarm: SwarmSetup? = nil, started: Date, ended: Date? = nil, origin: String? = nil
    }
    private(set) var data: Saved
    @ObservationIgnored private var processes: [String: Process] = [:]
    @ObservationIgnored private var stopped = false
    /// Runs a step; the tests put their own.
    @ObservationIgnored var execute: (FlowStep, String, String, @escaping (Process) -> Void, @escaping (HeadlessAgent.Answer) -> Void) -> Void = { s, prompt, cwd, started, done in
        HeadlessAgent.run(s, prompt: prompt, cwd: cwd, claude: MainActor.assumeIsolated { AppStore.shared.claudeProgram }, started: started, done: done)
    }
    @ObservationIgnored var onEnd: (FlowRun) -> Void = { _ in }

    nonisolated var id: String { idCopy }
    private let idCopy: String
    var isRunning: Bool { data.ended == nil }
    func result(_ id: String) -> StepResult { data.results[id] ?? StepResult() }

    init(_ saved: Saved) { data = saved; idCopy = saved.id }

    convenience init(_ w: Workflow, prompt: String, project: String, origin: String? = nil) {
        self.init(Saved(id: UUID().uuidString.lowercased(), title: w.name, project: project, prompt: prompt, steps: w.steps, results: [:], started: Date(), origin: origin))
    }

    convenience init(swarm: SwarmSetup, goal: String, project: String, origin: String? = nil) {
        let first = FlowStep(name: tr("Coordinador"), agent: swarm.coordinator, x: FlowLayout.x(0), y: FlowLayout.y(Double(swarm.agents - 1) / 2), turn: 1)
        self.init(Saved(id: UUID().uuidString.lowercased(), title: String(goal.replacingOccurrences(of: "\n", with: " ").prefix(60)), project: project, prompt: goal,
                        steps: [first], results: [:], swarm: swarm, started: Date(), origin: origin))
    }

    /// The answers nobody receives, which are the result.
    var final: String {
        let ends = Workflow.last(data.steps).filter { result($0.id).state == .done }
        return ends.count == 1 ? result(ends[0].id).text : ends.map { "## \($0.name)\n\n\(result($0.id).text)" }.joined(separator: "\n\n")
    }
    var wasStopped: Bool { !isRunning && data.results.values.contains { $0.state == .stopped && $0.started != nil } }
    var failed: Bool { data.results.values.contains { $0.state == .failed } }

    /// Starts every step whose inputs are ready. Those that can edit take turns, or they would step on each other.
    func advance() {
        guard isRunning else { return }
        var moved = true
        while moved, !stopped {
            moved = false
            for s in data.steps where result(s.id).state == .pending {
                let inputs = s.inputs.map { result($0).state }
                guard inputs.allSatisfy({ $0 != .pending && $0 != .running }) else { continue }
                // It goes on with whoever answered; without anyone, there is nothing to work on. A swarm's coordinator can still decide.
                if data.swarm == nil, !inputs.isEmpty, !inputs.contains(.done) {
                    data.results[s.id] = StepResult(state: .stopped); moved = true; continue
                }
                if s.canEdit, data.steps.contains(where: { $0.canEdit && result($0.id).state == .running }) { continue }
                start(s); moved = true
            }
        }
        if stopped { for s in data.steps where result(s.id).state == .pending { data.results[s.id] = StepResult(state: .stopped) } }
        if data.steps.allSatisfy({ ![.pending, .running].contains(result($0.id).state) }) {
            data.ended = Date()
            onEnd(self)
        }
    }

    private func start(_ s: FlowStep) {
        data.results[s.id] = StepResult(state: .running, started: Date())
        let prompt: String
        if let swarm = data.swarm, let turn = s.turn {
            let reports = data.steps.filter { $0.turn == nil && $0.id != s.id }.map { w in
                (name: "\(w.name) (\(w.agent.label))", text: (result(w.id).state == .done ? "" : tr("No lo ha terminado:") + " ") + result(w.id).text)
            }
            prompt = SwarmPlan.coordinatorPrompt(goal: data.prompt, setup: swarm, round: turn, reports: reports)
        } else if data.swarm != nil {
            prompt = s.prompt // already complete
        } else {
            prompt = FlowText.fill(s.prompt, prompt: data.prompt, answers: s.inputs.compactMap { i in
                data.steps.first { $0.id == i }.map { ($0.name, result(i).state == .done ? result(i).text : tr("(No ha contestado.)")) }
            })
        }
        if data.swarm != nil, let i = data.steps.firstIndex(where: { $0.id == s.id }) { data.steps[i].prompt = prompt } // to be able to read it
        execute(s, prompt, data.project, { p in
            DispatchQueue.main.async { MainActor.assumeIsolated { if self.stopped { Self.end(p) } else { self.processes[s.id] = p } } }
        }, { a in
            DispatchQueue.main.async { MainActor.assumeIsolated { self.finished(s, a) } }
        })
    }

    func finished(_ s: FlowStep, _ a: HeadlessAgent.Answer) {
        processes[s.id] = nil
        var r = result(s.id)
        r.ended = Date()
        r.session = a.session
        r.state = stopped ? .stopped : a.error == nil ? .done : .failed
        r.text = stopped ? "" : a.error ?? a.text
        data.results[s.id] = r
        if let swarm = data.swarm, r.state == .done, let turn = s.turn { plan(swarm, after: s, turn: turn, r.text) }
        advance()
    }

    /// Turns what the coordinator says into the next steps, or into the final answer.
    private func plan(_ swarm: SwarmSetup, after s: FlowStep, turn round: Int, _ text: String) {
        let p = SwarmPlan.read(text, team: swarm.team, agents: swarm.agents, mustEnd: round > swarm.rounds)
        guard p.answer == nil else {
            data.results[s.id]?.text = p.answer ?? text
            return
        }
        data.results[s.id]?.text = tr("Ha repartido:") + "\n\n" + p.tasks.map { "- **\($0.agent.label) · \($0.title):** \($0.instruction)" }.joined(separator: "\n")
        let col = Double(round - 1) * 2, middle = Double(swarm.agents - 1) / 2
        let workers = p.tasks.enumerated().map { i, t in
            FlowStep(name: t.title, agent: t.agent, prompt: SwarmPlan.workerPrompt(goal: data.prompt, instruction: t.instruction), canEdit: swarm.canEdit, inputs: [s.id],
                     x: FlowLayout.x(col + 1), y: FlowLayout.y(middle - Double(p.tasks.count - 1) / 2 + Double(i)))
        }
        let next = FlowStep(name: tr("Coordinador") + " \(round + 1)", agent: swarm.coordinator, inputs: workers.map(\.id), x: FlowLayout.x(col + 2), y: FlowLayout.y(middle), turn: round + 1)
        data.steps += workers + [next]
    }

    /// Claude takes seconds to close by itself.
    private static func end(_ p: Process) {
        guard p.isRunning else { return }
        p.terminate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
    }

    func stop() {
        guard isRunning else { return }
        stopped = true
        for p in processes.values { Self.end(p) }
        advance()
    }
}

// MARK: Store

enum FlowPanel: String { case workflows, swarms }

@MainActor @Observable
final class FlowStore {
    static let shared = FlowStore()
    @ObservationIgnored private let defaults = UserDefaults.standard

    /// Shown in the center, instead of the session.
    var panel: FlowPanel?
    var workflows: [Workflow] = [] { didSet { save(workflows, "workflows") } }
    var currentId: String? { didSet { defaults.set(currentId, forKey: "workflow") } }
    var swarm = SwarmSetup() { didSet { save(swarm, "swarm") } }
    /// What you are writing in each panel, and the session it comes from.
    var prompt = ""
    var goal = ""
    var origin: String?
    var originTitle = ""
    /// The most recent first.
    private(set) var runs: [FlowRun] = []
    /// Run on screen in each panel; nil = the design.
    var shownWorkflowRun: String?
    var shownSwarmRun: String?

    var current: Workflow? { workflows.first { $0.id == currentId } ?? workflows.first }
    var running: [FlowRun] { runs.filter(\.isRunning) }
    func run(_ id: String?) -> FlowRun? { id.flatMap { i in runs.first { $0.id == i } } }
    func isRunning(_ p: FlowPanel) -> Bool { running.contains { ($0.data.swarm != nil) == (p == .swarms) } }

    private init() {
        workflows = load("workflows") ?? [FlowTemplate.chain, .consensus, .review, .build].map { $0.make() }
        currentId = defaults.string(forKey: "workflow")
        swarm = load("swarm") ?? SwarmSetup()
        runs = Self.readRuns()
    }

    private func save<T: Encodable>(_ v: T, _ key: String) { if let d = try? JSONEncoder().encode(v) { defaults.set(d, forKey: key) } }
    private func load<T: Decodable>(_ key: String) -> T? { defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }

    func update(_ change: (inout Workflow) -> Void) {
        guard let c = current, let i = workflows.firstIndex(where: { $0.id == c.id }) else { return }
        var w = workflows[i]
        change(&w)
        if w != workflows[i] { workflows[i] = w }
    }

    func add(_ t: FlowTemplate) {
        var w = t.make()
        w.name = freeName(w.name)
        workflows.append(w); currentId = w.id; shownWorkflowRun = nil
    }

    func duplicate() {
        guard var w = current else { return }
        w.id = UUID().uuidString.lowercased()
        w.name = freeName(w.name)
        workflows.append(w); currentId = w.id; shownWorkflowRun = nil
    }

    private func freeName(_ n: String) -> String {
        guard workflows.contains(where: { $0.name == n }) else { return n }
        return (2...).lazy.map { "\(n) \($0)" }.first { x in !self.workflows.contains { $0.name == x } }!
    }

    func rename() {
        guard let w = current else { return }
        let a = NSAlert()
        a.messageText = tr("Nombre del workflow")
        let f = NSTextField(string: w.name)
        f.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        a.accessoryView = f
        a.addButton(withTitle: tr("Guardar")); a.addButton(withTitle: tr("Cancelar"))
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let n = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { update { $0.name = n } }
    }

    func deleteCurrent() {
        guard let w = current else { return }
        let a = NSAlert()
        a.messageText = tr("¿Borrar el workflow «\(w.name)»?")
        a.informativeText = tr("Los resultados que ya ha dado se conservan.")
        a.addButton(withTitle: tr("Borrar")); a.addButton(withTitle: tr("Cancelar"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        workflows.removeAll { $0.id == w.id }
        if workflows.isEmpty { workflows = [FlowTemplate.chain.make()] }
        currentId = workflows.first?.id; shownWorkflowRun = nil
    }

    // MARK: Runs

    func start(_ p: FlowPanel, project: String) {
        let run: FlowRun
        switch p {
        case .workflows:
            guard let w = current, !w.steps.isEmpty else { return }
            run = FlowRun(w, prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines), project: project, origin: origin)
            shownWorkflowRun = run.id
        case .swarms:
            run = FlowRun(swarm: swarm, goal: goal.trimmingCharacters(in: .whitespacesAndNewlines), project: project, origin: origin)
            shownSwarmRun = run.id
        }
        run.onEnd = { r in FlowStore.shared.ended(r) }
        runs.insert(run, at: 0)
        run.advance()
    }

    private func ended(_ r: FlowRun) {
        let dir = Self.folder
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let d = try? JSONEncoder().encode(r.data) { try? d.write(to: dir.appendingPathComponent(r.id + ".json"), options: .atomic) }
        for old in runs.filter({ !$0.isRunning }).dropFirst(Self.kept) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(old.id + ".json"))
            runs.removeAll { $0.id == old.id }
        }
        guard Bundle.main.bundleIdentifier != nil, !r.wasStopped, !AppStore.shared.isHidden(r.data.project) else { return }
        let c = UNMutableNotificationContent()
        c.title = r.data.title
        c.subtitle = ProjectNames.shown(r.data.project)
        c.body = r.failed ? tr("Ha terminado con errores.") : tr("Ha terminado.")
        c.sound = .default
        c.userInfo = ["flowRun": r.id]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: r.id, content: c, trigger: nil))
    }

    func show(_ id: String) {
        guard let r = run(id) else { return }
        if r.data.swarm != nil { shownSwarmRun = id; panel = .swarms } else { shownWorkflowRun = id; panel = .workflows }
    }

    func stopAll() { for r in running { r.stop() } }

    /// Asks before cutting what is running; true = go on.
    func confirmStop() -> Bool {
        guard !running.isEmpty else { return true }
        let a = NSAlert()
        a.messageText = tr("Hay un workflow o un swarm en marcha")
        a.informativeText = tr("Si sigues, se corta y se pierde lo que estaba haciendo:") + "\n" + running.map { "• " + $0.data.title }.joined(separator: "\n")
        a.addButton(withTitle: tr("Cancelar")); a.addButton(withTitle: tr("Continuar"))
        return a.runModal() == .alertSecondButtonReturn
    }

    private static let kept = 30
    private static var folder: URL { Paths.home.appendingPathComponent("Library/Application Support/Hypercoder/flows") }

    private static func readRuns() -> [FlowRun] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONDecoder().decode(FlowRun.Saved.self, from: $0) } }
            .sorted { $0.started > $1.started }.map { FlowRun($0) }
    }

    // MARK: From and to a session

    /// Opens the panel with the session's last question and answer as the starting text.
    func open(_ p: FlowPanel, workflow: String? = nil, from id: String, title: String, kind: AgentKind, project: String) {
        let store = AppStore.shared
        var last: [PreviewMessage] = store.conversations[id] ?? []
        if last.isEmpty, let file = store.file(of: id, in: project) {
            last = store.scanner.queue.sync {
                switch kind {
                case .claude: return store.scanner.preview(file: file)
                case .codex: return CodexSessions.preview(file: file)
                case .cursor: return CursorCLISessions.preview(db: file)
                }
            }
        }
        origin = id; originTitle = title
        let text = Self.starting(last)
        if p == .workflows { prompt = text; if let workflow { currentId = workflow }; shownWorkflowRun = nil } else { goal = text; shownSwarmRun = nil }
        panel = p
    }

    nonisolated static func starting(_ messages: [PreviewMessage]) -> String {
        guard let i = messages.lastIndex(where: { $0.kind == .assistant }) else { return "" }
        // The whole last answer: its texts since your last message.
        let from = messages[..<i].lastIndex { $0.kind == .user }
        let answer = messages[((from ?? -1) + 1)...i].filter { $0.kind == .assistant }.map(\.text).joined(separator: "\n\n")
        return (from.map { tr("Había pedido:") + "\n" + messages[$0].text + "\n\n" } ?? "") + tr("Y la respuesta fue:") + "\n" + answer
    }

    /// Writes a result in the session's input, without sending it.
    func insert(_ text: String, into id: String) {
        let store = AppStore.shared
        guard let t = store.terminals[id], t.running else { NSSound.beep(); return }
        store.setChatMode(false) // the chat has its own text box and wouldn't show it
        store.select(project: t.project, via: "flow")
        store.select(session: id, in: t.project)
        panel = nil
        t.view.send(txt: t.view.getTerminal().bracketedPasteMode ? "\u{1b}[200~" + text + "\u{1b}[201~" : text.replacingOccurrences(of: "\n", with: " "))
    }

    /// Opens the conversation a step had, to go on with it.
    func openSession(_ s: FlowStep, _ r: StepResult, project: String) {
        guard let id = r.session else { return }
        FlowSessions.show(id)
        let store = AppStore.shared
        store.select(project: project, via: "flow")
        store.select(session: id, in: project)
        if store.terminals[id]?.running != true { store.launch(id: id, project: project, cwd: project, resume: true, kind: s.agent) }
        panel = nil
    }
}
