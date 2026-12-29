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
        if !hasPrompt, !prompt.isEmpty { out += (out.isEmpty ? "" : "\n\n" + tr("Original request:") + "\n\n") + prompt }
        if !hasAnswers, !joined.isEmpty { out += "\n\n" + tr("Previous answers:") + "\n\n" + joined }
        return out
    }

    /// Added to every step: your own rules (saving the session, syncing the repository…) are for conversations.
    static var stepRules: String {
        tr("You are a step in an automated process: nobody can answer you. Reply only with the result, complete, because it is all the next step gets, and in the language of the request. Don't save the session, don't write logs or histories, and don't commit or push.")
    }
}

// MARK: Templates

enum FlowTemplate: String, CaseIterable, Identifiable {
    case chain, consensus, review, build, blank
    var id: String { rawValue }

    var name: String {
        switch self {
        case .chain: return tr("Chain Review")
        case .consensus: return tr("Consensus of Three")
        case .review: return tr("Review an Answer")
        case .build: return tr("Plan, Build and Review")
        case .blank: return tr("Empty Workflow")
        }
    }

    func make() -> Workflow {
        func s(_ name: String, _ agent: AgentKind, _ prompt: String, _ col: Double, _ row: Double, from: [FlowStep] = [], edit: Bool = false) -> FlowStep {
            FlowStep(name: name, agent: agent, prompt: prompt, canEdit: edit, inputs: from.map(\.id), x: FlowLayout.x(col), y: FlowLayout.y(row))
        }
        let improve = tr("Review the previous answer to this request. Fix its mistakes, check what is doubtful, add what is missing, and return the whole improved version, not just comments.") + "\n\n" + tr("Request:") + "\n{{prompt}}\n\n{{respuestas}}"
        let critic = tr("Look for mistakes, gaps and unsupported claims in this text. Say what you would change and why, from most to least serious.") + "\n\n{{prompt}}"
        switch self {
        case .chain:
            let a = s(tr("Claude answers"), .claude, "{{prompt}}", 0, 0)
            let b = s(tr("Codex reviews"), .codex, improve, 1, 0, from: [a])
            let c = s(tr("Cursor reviews"), .cursor, improve, 2, 0, from: [b])
            return Workflow(name: name, steps: [a, b, c])
        case .consensus:
            let all = [s("Claude", .claude, "{{prompt}}", 0, 0), s("Codex", .codex, "{{prompt}}", 0, 1), s("Cursor", .cursor, "{{prompt}}", 0, 2)]
            let end = s(tr("Consensus"), .claude, tr("Several models have answered the same request separately. Write the single best answer: keep what they agree on, decide with reasons where they differ, and drop what doesn't hold up. End with a short list of the important disagreements.") + "\n\n" + tr("Request:") + "\n{{prompt}}\n\n{{respuestas}}", 1, 1, from: all)
            return Workflow(name: name, steps: all + [end])
        case .review:
            let a = s(tr("Codex criticizes"), .codex, critic, 0, 0), b = s(tr("Cursor criticizes"), .cursor, critic, 0, 1)
            let end = s(tr("Final version"), .claude, tr("This is a text and the criticism of two reviewers. Check which points are right and write the corrected version. At the end, say in a few lines what you changed and which criticism you dismissed.") + "\n\n" + tr("Text:") + "\n{{prompt}}\n\n{{respuestas}}", 1, 0.5, from: [a, b])
            return Workflow(name: name, steps: [a, b, end])
        case .build:
            let a = s(tr("Claude plans"), .claude, tr("Look at the project and write a concrete plan for this, with the files to touch. Don't change anything.") + "\n\n{{prompt}}", 0, 0)
            let b = s(tr("Codex builds it"), .codex, tr("Do in this project what the plan says. When you finish, say which files you changed and what you checked.") + "\n\n" + tr("Request:") + "\n{{prompt}}\n\n{{respuestas}}", 1, 0, from: [a], edit: true)
            let c = s(tr("Claude reviews"), .claude, tr("Review the files just changed in this project. Say whether they fulfil the request and what mistakes you see, with file and line. Don't change anything.") + "\n\n" + tr("Request:") + "\n{{prompt}}\n\n{{respuestas}}", 2, 0, from: [b])
            return Workflow(name: name, steps: [a, b, c])
        case .blank:
            return Workflow(name: name, steps: [s(tr("Step \(1)"), .claude, "{{prompt}}", 0, 0)])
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
        var p = tr("You coordinate a team of agents working towards this goal:") + "\n\n\(goal)\n\n"
        if !reports.isEmpty { p += tr("What they have delivered so far:") + "\n\n" + reports.map { "### \($0.name)\n\n\($0.text)" }.joined(separator: "\n\n") + "\n\n" }
        if mustEnd {
            p += tr("There are no rounds left. Write the complete final answer.")
        } else {
            p += tr("Round \(round) of \(setup.rounds). Give work to \(setup.agents) agents at most, with tasks that can be done at the same time and don't overlap. Each agent only sees its instruction and the goal, so explain everything in it. If you can already fulfil the goal, give out no more work and write the final answer.")
            p += "\n" + tr("Available agents:") + " " + setup.team.map(\.rawValue).joined(separator: ", ")
        }
        p += "\n\n" + tr("Reply only with this JSON, nothing else:") + "\n"
        p += mustEnd ? #"{"tasks": [], "answer": "…"}"# : #"{"tasks": [{"agent": "\#(setup.team.first?.rawValue ?? "claude")", "title": "…", "instruction": "…"}], "answer": ""}"#
        return p
    }

    static func workerPrompt(goal: String, instruction: String) -> String {
        tr("You are part of a team with this goal:") + "\n\n\(goal)\n\n" + tr("Your task, and only this one:") + "\n\n\(instruction)"
    }
}

// MARK: Running an agent without a terminal

enum HeadlessAgent {
    struct Answer { var text = ""; var session: String?; var error: String?; var tokens: Int? }

    /// Program and arguments. The instructions go through `promptFile` (Cursor) or the standard input (the others).
    static func command(_ s: FlowStep, claude: String, env: [String: String], promptFile: String, answerFile: String, session: String? = nil, only: String? = nil) -> (path: String, args: [String])? {
        let model = s.model.trimmingCharacters(in: .whitespaces)
        switch s.agent {
        case .claude:
            guard !claude.isEmpty else { return nil }
            if let only { // just an answer: no tools, instructions of yours or conversation left behind
                return (claude, ["-p", "--output-format", "json", "--strict-mcp-config", "--setting-sources", "", "--tools", "", "--no-session-persistence",
                                 "--effort", "low", "--system-prompt", only] + (model.isEmpty ? [] : ["--model", model]))
            }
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

    /// Runs it off the main thread. `started` gets the process, to be able to stop it. `only` (Claude): these instructions and nothing else.
    static func run(_ s: FlowStep, prompt: String, cwd: String, claude: String, only: String? = nil, started: @escaping (Process) -> Void, done: @escaping (Answer) -> Void) {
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
            guard let c = command(s, claude: claude, env: env, promptFile: file("prompt").path, answerFile: file("answer").path, session: s.agent == .codex ? nil : session, only: only) else {
                done(Answer(error: tr("\(s.agent.label) isn't installed on this Mac."))); return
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

    /// Codex counts what it kept from before inside the input; Claude, apart.
    private static func tokens(_ usage: Any?) -> Int? {
        guard let u = usage as? [String: Any] else { return nil }
        func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
        let t = n("input_tokens") - n("cached_input_tokens") + n("cache_creation_input_tokens") + n("output_tokens")
        return t > 0 ? t : nil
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
                a.tokens = tokens(o["usage"])
                if o["is_error"] as? Bool == true { a.error = [a.text, String(err.suffix(800))].filter { !$0.isEmpty }.joined(separator: "\n\n") }
            }
        case .codex:
            a.text = file
            for l in out.split(separator: "\n") {
                guard let o = object(l) else { continue }
                if o["type"] as? String == "thread.started" { a.session = o["thread_id"] as? String }
                if o["type"] as? String == "turn.completed" { a.tokens = tokens(o["usage"]) }
                if o["type"] as? String == "turn.failed" || o["type"] as? String == "error" {
                    a.error = (o["error"] as? [String: Any])?["message"] as? String ?? o["message"] as? String ?? a.error
                }
            }
            if code == 0, !file.isEmpty { a.error = nil } // errors it got over
        }
        a.text = a.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.error == nil, code != 0 || a.text.isEmpty {
            let why = (err.isEmpty ? out : err).trimmingCharacters(in: .whitespacesAndNewlines).suffix(800)
            a.error = why.isEmpty ? tr("It ended without an answer (code \(Int(code))).") : String(why)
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
    /// Read and written, without what it kept from before.
    var tokens: Int?
}

@MainActor @Observable
final class FlowRun: Identifiable {
    /// What is kept on disk.
    struct Saved: Codable {
        var id: String, title: String, project: String, prompt: String, steps: [FlowStep], results: [String: StepResult]
        var swarm: SwarmSetup? = nil, started: Date, ended: Date? = nil, origin: String? = nil
        /// One of those of `CrossReview`: they end many at once, so they send no notification each.
        var review: Bool? = nil
        /// What you wrote in Goals; `prompt` also has the extent you chose.
        var goal: String? = nil
        /// One of the queue of long tasks, which gives its own notice at the end.
        var night: Bool? = nil
        var panel: FlowPanel { goal != nil ? .goals : swarm != nil ? .swarms : .workflows }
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
        let first = FlowStep(name: tr("Coordinator"), agent: swarm.coordinator, x: FlowLayout.x(0), y: FlowLayout.y(Double(swarm.agents - 1) / 2), turn: 1)
        self.init(Saved(id: UUID().uuidString.lowercased(), title: String(goal.replacingOccurrences(of: "\n", with: " ").prefix(60)), project: project, prompt: goal,
                        steps: [first], results: [:], swarm: swarm, started: Date(), origin: origin))
    }

    func markAsReview() { data.review = true }
    func markAsNight() { data.night = true }
    func markAsGoal(_ text: String) { data.goal = text; data.title = String(text.replacingOccurrences(of: "\n", with: " ").prefix(60)) }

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
                (name: "\(w.name) (\(w.agent.label))", text: (result(w.id).state == .done ? "" : tr("Didn't finish it:") + " ") + result(w.id).text)
            }
            prompt = SwarmPlan.coordinatorPrompt(goal: data.prompt, setup: swarm, round: turn, reports: reports)
        } else if data.swarm != nil {
            prompt = s.prompt // already complete
        } else {
            prompt = FlowText.fill(s.prompt, prompt: data.prompt, answers: s.inputs.compactMap { i in
                data.steps.first { $0.id == i }.map { ($0.name, result(i).state == .done ? result(i).text : tr("(Did not answer.)")) }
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
        r.tokens = a.tokens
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
        data.results[s.id]?.text = tr("It has given out:") + "\n\n" + p.tasks.map { "- **\($0.agent.label) · \($0.title):** \($0.instruction)" }.joined(separator: "\n")
        let col = Double(round - 1) * 2, middle = Double(swarm.agents - 1) / 2
        let workers = p.tasks.enumerated().map { i, t in
            FlowStep(name: t.title, agent: t.agent, prompt: SwarmPlan.workerPrompt(goal: data.prompt, instruction: t.instruction), canEdit: swarm.canEdit, inputs: [s.id],
                     x: FlowLayout.x(col + 1), y: FlowLayout.y(middle - Double(p.tasks.count - 1) / 2 + Double(i)))
        }
        let next = FlowStep(name: tr("Coordinator") + " \(round + 1)", agent: swarm.coordinator, inputs: workers.map(\.id), x: FlowLayout.x(col + 2), y: FlowLayout.y(middle), turn: round + 1)
        data.steps += workers + [next]
    }

    /// Claude takes seconds to close by itself.
    private static func end(_ p: Process) {
        guard p.isRunning else { return }
        p.terminate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
    }

    /// A swarm ends its round, if one has begun, and the coordinator answers with what there is.
    func wrapUp() {
        guard isRunning, let s = data.swarm, let turn = data.steps.filter({ $0.turn != nil }).max(by: { $0.turn! < $1.turn! }) else { return }
        // Waiting for its workers, or not begun: its next words are the last ones.
        let most = result(turn.id).state == .pending ? turn.turn! - 1 : turn.turn!
        data.swarm?.rounds = min(s.rounds, max(most, 1))
    }

    func stop() {
        guard isRunning else { return }
        stopped = true
        for p in processes.values { Self.end(p) }
        advance()
    }
}

// MARK: Store

enum FlowPanel: String { case goals, workflows, swarms, helpers, night, plan, usage, changelog, summary, daily }

@MainActor @Observable
final class FlowStore {
    static let shared = FlowStore()
    @ObservationIgnored private let defaults = UserDefaults.standard

    /// Shown in the center, instead of the session.
    var panel: FlowPanel? { didSet { AppStore.shared.manualAt = nil } }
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
    var shownGoalRun: String?
    func shown(_ p: FlowPanel) -> String? {
        switch p { case .goals: shownGoalRun; case .swarms: shownSwarmRun; case .workflows: shownWorkflowRun; case .helpers, .night, .plan, .usage, .changelog, .summary, .daily: nil }
    }
    func setShown(_ id: String?, _ p: FlowPanel) {
        switch p { case .goals: shownGoalRun = id; case .swarms: shownSwarmRun = id; case .workflows: shownWorkflowRun = id; case .helpers, .night, .plan, .usage, .changelog, .summary, .daily: break }
    }
    var pastSteps: [StepResult] { runs.prefix(20).flatMap { $0.data.results.values } }

    var current: Workflow? { workflows.first { $0.id == currentId } ?? workflows.first }
    var running: [FlowRun] { runs.filter(\.isRunning) }
    func run(_ id: String?) -> FlowRun? { id.flatMap { i in runs.first { $0.id == i } } }
    func isRunning(_ p: FlowPanel) -> Bool { running.contains { $0.data.panel == p } || p == .goals && GoalStore.shared.isThinking || p == .helpers && HelperStore.shared.calls.contains(where: \.isRunning) || p == .daily && DailyNotes.shared.work != nil
        || p == .night && (NightStore.shared.work != nil || NightStore.shared.searching != nil) || p == .plan && PlanStore.shared.asking != nil }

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
        a.messageText = tr("Workflow name")
        let f = NSTextField(string: w.name)
        f.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        a.accessoryView = f
        a.addButton(withTitle: tr("Save")); a.addButton(withTitle: tr("Cancel"))
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let n = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { update { $0.name = n } }
    }

    func deleteCurrent() {
        guard let w = current else { return }
        let a = NSAlert()
        a.messageText = tr("Delete the workflow “\(w.name)”?")
        a.informativeText = tr("The results it has already given are kept.")
        a.addButton(withTitle: tr("Delete")); a.addButton(withTitle: tr("Cancel"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        workflows.removeAll { $0.id == w.id }
        if workflows.isEmpty { workflows = [FlowTemplate.chain.make()] }
        currentId = workflows.first?.id; shownWorkflowRun = nil
    }

    // MARK: Runs

    func start(_ p: FlowPanel, project: String) {
        let run: FlowRun
        switch p {
        case .goals, .helpers, .night, .plan, .usage, .changelog, .summary, .daily: return // a goal starts when you choose an option
        case .workflows:
            guard let w = current, !w.steps.isEmpty else { return }
            run = FlowRun(w, prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines), project: project, origin: origin)
            shownWorkflowRun = run.id
        case .swarms:
            run = FlowRun(swarm: swarm, goal: goal.trimmingCharacters(in: .whitespacesAndNewlines), project: project, origin: origin)
            shownSwarmRun = run.id
        }
        launch(run)
    }

    func startGoal(_ a: GoalStore.Asked, _ o: GoalOption) {
        let run = FlowRun(swarm: o.setup(coordinator: swarm.coordinator, team: swarm.team, canEdit: a.canEdit), goal: GoalPlan.agreed(goal: a.goal, done: a.done, o), project: a.project)
        run.markAsGoal(a.goal)
        shownGoalRun = run.id
        launch(run)
    }

    private func launch(_ run: FlowRun) {
        run.onEnd = { r in FlowStore.shared.ended(r) }
        runs.insert(run, at: 0)
        run.advance()
    }

    /// Runs it without showing it; `done` is called however it ends.
    func startReview(_ r: FlowRun, done: @escaping () -> Void) {
        r.markAsReview()
        r.onEnd = { r in FlowStore.shared.ended(r); done() }
        runs.insert(r, at: 0)
        r.advance()
    }

    func startNight(_ r: FlowRun, done: @escaping () -> Void) {
        r.markAsNight()
        r.onEnd = { r in FlowStore.shared.ended(r); done() }
        runs.insert(r, at: 0)
        r.advance()
    }

    private func ended(_ r: FlowRun) {
        let dir = Self.folder
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let d = try? JSONEncoder().encode(r.data) { try? d.write(to: dir.appendingPathComponent(r.id + ".json"), options: .atomic) }
        for old in runs.filter({ !$0.isRunning }).dropFirst(Self.kept) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(old.id + ".json"))
            runs.removeAll { $0.id == old.id }
        }
        let review = r.data.review == true
        guard Bundle.main.bundleIdentifier != nil, !r.wasStopped, r.data.night != true, !AppStore.shared.isHidden(r.data.project),
              !review || !ReviewStore.shared.isWorking && !ReviewStore.shared.isShown else { return }
        let c = UNMutableNotificationContent()
        c.title = review ? tr("The reviews have finished") : r.data.title
        if !review { c.subtitle = ProjectNames.shown(r.data.project) }
        c.body = review ? tr("Click to see the faults found.") : r.failed ? tr("Finished with errors.") : tr("Finished.")
        c.sound = .default
        c.userInfo = ["flowRun": r.id]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: r.id, content: c, trigger: nil))
    }

    func show(_ id: String) {
        if id == GoalStore.notice { shownGoalRun = nil; panel = .goals; return }
        if id == NightStore.notice { panel = .night; return }
        guard let r = run(id) else { return }
        if r.data.review == true { ReviewStore.shared.open(); return }
        setShown(id, r.data.panel); panel = r.data.panel
    }

    func stopAll() { for r in running { r.stop() }; if GoalStore.shared.isThinking { GoalStore.shared.cancel() } }

    /// Asks before cutting what is running; true = go on.
    func confirmStop() -> Bool {
        guard !running.isEmpty else { return true }
        let a = NSAlert()
        a.messageText = tr("A workflow or a swarm is running")
        a.informativeText = tr("If you go on, it stops and loses what it was doing:") + "\n" + running.map { "• " + $0.data.title }.joined(separator: "\n")
        a.addButton(withTitle: tr("Cancel")); a.addButton(withTitle: tr("Continue"))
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
            last = store.messages(of: kind, file: file)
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
        return (from.map { tr("I had asked:") + "\n" + messages[$0].text + "\n\n" } ?? "") + tr("And the answer was:") + "\n" + answer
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
