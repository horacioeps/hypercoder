import SwiftUI
import UserNotifications

// Goals: you say what you want to achieve; an agent looks at the project and proposes three ways of different extent,
// you choose one, and a coordinator launches the agents and coordinates them until it is done.
// What runs in the end is a session of the project (Night.swift), of the size you chose.

/// One of the three ways to reach a goal.
struct GoalOption: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var name: String
    var delivers: String
    var leavesOut = ""
    var agents: Int
    var rounds: Int

    func setup(coordinator: AgentKind, team: [AgentKind], canEdit: Bool) -> SwarmSetup {
        SwarmSetup(coordinator: coordinator, team: team, agents: agents, rounds: rounds, canEdit: canEdit)
    }
}

struct GoalPlan: Equatable {
    /// From the shortest to the longest.
    var options: [GoalOption]
    var recommended: Int
    var why: String

    static func prompt(goal: String, done: String, canEdit: Bool, waiting: [String] = []) -> String {
        var p = tr("Someone wants to reach this goal in the project of this folder:") + "\n\n\(goal)\n\n"
        if !done.isEmpty { p += tr("This was already done towards it:") + "\n\n\(done.prefix(12_000))\n\n" }
        if !waiting.isEmpty {
            p += tr("These other tasks of the same project are already waiting in the night queue. Take them into account: do not propose again what they will do, and say so if the goal repeats one or needs its result:") + "\n\n"
                + waiting.map { "- " + $0.prefix(600).replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n") + "\n\n"
        }
        p += tr("Do not start the work. Look at the project just enough to estimate it, and propose three ways of doing it, of clearly different extent: a short one, a medium one and a long one. A coordinator will carry out the chosen one: in each round it gives work to several agents at the same time, and at the end it writes the result.")
        p += "\n\n" + (canEdit ? tr("The agents may change the files of the project; then they work one at a time.") : tr("The agents can only read the files and search the web: what they deliver is text."))
        p += "\n\n" + tr("For each way say what the person will have at the end, what is left out, how many agents work in each round (1 to 6) and how many rounds are needed (1 to 5). Do not make any bigger than the goal needs. Recommend one and say why. Short, plain sentences, in the language of the goal.")
        p += "\n\n" + tr("Reply only with this JSON, nothing else:") + "\n"
        p += #"{"options": [{"name": "…", "delivers": "…", "leavesOut": "…", "agents": 2, "rounds": 1}, {…}, {…}], "recommended": 2, "why": "…"}"#
        return p
    }

    /// nil when it doesn't bring three usable options.
    static func read(_ text: String) -> GoalPlan? {
        guard let end = text.lastIndex(of: "}") else { return nil }
        var from = text.startIndex
        while let start = text[from...].firstIndex(of: "{"), start < end {
            from = text.index(after: start)
            guard let o = (try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8))) as? [String: Any], let list = o["options"] as? [[String: Any]] else { continue }
            func words(_ d: [String: Any], _ k: String) -> String { (d[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            func number(_ d: [String: Any], _ k: String, _ most: Int) -> Int { min(most, max(1, (d[k] as? NSNumber)?.intValue ?? 1)) }
            let read = list.map { GoalOption(name: words($0, "name"), delivers: words($0, "delivers"), leavesOut: words($0, "leavesOut"), agents: number($0, "agents", 6), rounds: number($0, "rounds", 5)) }
            guard read.count == 3, read.allSatisfy({ !$0.name.isEmpty && !$0.delivers.isEmpty }) else { return nil }
            let best = read[min(3, max(1, (o["recommended"] as? NSNumber)?.intValue ?? 2)) - 1].id
            let sorted = read.enumerated().sorted { (cost($0.element), $0.offset) < (cost($1.element), $1.offset) }.map(\.element)
            return GoalPlan(options: sorted, recommended: sorted.firstIndex { $0.id == best } ?? 1, why: words(o, "why"))
        }
        return nil
    }
    private static func cost(_ o: GoalOption) -> Int { o.rounds * (o.agents + 1) + 1 }

    /// When nobody could look at the project: only the sizes.
    static var standard: GoalPlan {
        GoalPlan(options: [GoalOption(name: tr("Short"), delivers: tr("A first version, with the most important part."), agents: 2, rounds: 1),
                           GoalOption(name: tr("Medium"), delivers: tr("The goal done and reviewed once."), agents: 3, rounds: 2),
                           GoalOption(name: tr("Long"), delivers: tr("The goal in depth, with several reviews."), agents: 4, rounds: 4)], recommended: 1, why: "")
    }

    /// What the coordinator gets: the goal and how far to go.
    static func agreed(goal: String, done: String, _ o: GoalOption) -> String {
        var p = goal
        if !done.isEmpty { p += "\n\n" + tr("This was already done towards it:") + "\n\n\(done.prefix(12_000))" }
        p += "\n\n" + tr("Agreed extent:") + " \(o.name). \(o.delivers)"
        if !o.leavesOut.isEmpty { p += "\n" + tr("Left out:") + " \(o.leavesOut)" }
        return p + "\n\n" + tr("In the final answer say what is done, what is left and what the person has to decide.")
    }
}

/// How long an option may take and how much it may use, from what your last steps took.
struct GoalCost: Equatable {
    var runs: Int
    var minutes: Int
    /// nil while there are too few past steps to tell.
    var tokens: Int?

    static let usualSeconds = 180.0

    static func of(_ s: SwarmSetup, past: [StepResult]) -> GoalCost {
        let done = past.filter { $0.state == .done }
        let times = done.compactMap { r in r.started.flatMap { a in r.ended.map { $0.timeIntervalSince(a) } } }.sorted()
        let used = done.compactMap(\.tokens).sorted()
        let each = times.count >= 5 ? times[times.count / 2] : usualSeconds
        // Those of a round go at the same time, unless they change files; the coordinator, before and after each.
        let inARow = s.canEdit ? s.mostRuns : 2 * s.rounds + 1
        return GoalCost(runs: s.mostRuns, minutes: max(1, Int((each * Double(inARow) / 60).rounded())), tokens: used.count >= 5 ? used[used.count / 2] * s.mostRuns : nil)
    }
}

/// The options of a goal, while they are thought and until you choose.
@MainActor @Observable final class GoalStore {
    static let shared = GoalStore()
    struct Asked: Equatable { let goal: String, done: String, project: String, canEdit: Bool, at = Date() }

    var text = ""
    /// Result of the goal it goes on from.
    var done = ""
    var canEdit = false
    private(set) var asked: Asked?
    private(set) var plan: GoalPlan?
    /// Why there are only the usual sizes.
    private(set) var failure: String?
    @ObservationIgnored private var process: Process?

    var isThinking: Bool { asked != nil && plan == nil }
    static let notice = "goal-options"

    @ObservationIgnored var execute: (FlowStep, String, String, @escaping (Process) -> Void, @escaping (HeadlessAgent.Answer) -> Void) -> Void = { s, prompt, cwd, started, done in
        HeadlessAgent.run(s, prompt: prompt, cwd: cwd, claude: MainActor.assumeIsolated { AppStore.shared.claudeProgram }, started: started, done: done)
    }

    func estimate(project: String) {
        let goal = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !goal.isEmpty, !isThinking else { return }
        let a = Asked(goal: goal, done: done, project: project, canEdit: canEdit)
        asked = a; plan = nil; failure = nil
        let step = FlowStep(name: tr("Goals"), agent: NightStore.shared.goalWay.agent)
        execute(step, GoalPlan.prompt(goal: goal, done: a.done, canEdit: a.canEdit, waiting: NightStore.shared.waiting(in: project)), project, { p in
            DispatchQueue.main.async { MainActor.assumeIsolated { if self.asked == a { self.process = p } else { p.terminate() } } }
        }, { answer in
            DispatchQueue.main.async { MainActor.assumeIsolated { self.answered(a, answer) } }
        })
    }

    func answered(_ a: Asked, _ answer: HeadlessAgent.Answer) {
        guard asked == a else { return } // cancelled
        process = nil
        if answer.error == nil, let p = GoalPlan.read(answer.text) { plan = p } else {
            plan = .standard
            failure = answer.error ?? tr("The agent did not answer with three options.")
        }
        notify(a)
    }

    func cancel() {
        process?.terminate()
        process = nil; asked = nil; plan = nil; failure = nil
    }

    func choose(_ o: GoalOption) {
        guard let a = asked, plan != nil else { return }
        asked = nil; plan = nil; failure = nil; text = ""; done = ""
        // You see it work in its session.
        if let id = NightStore.shared.startGoal(a, o) {
            FlowStore.shared.panel = nil
            AppStore.shared.jump(to: id, cwd: a.project)
        }
    }

    /// To the queue of long tasks.
    func leave(_ o: GoalOption) {
        guard let a = asked, plan != nil else { return }
        asked = nil; plan = nil; failure = nil; text = ""; done = ""
        NightStore.shared.add(a, o)
        FlowStore.shared.panel = .night
    }

    /// Goes on from what a finished goal left.
    func goOn(_ r: FlowRun) {
        cancel()
        text = r.data.goal ?? ""; done = r.final; canEdit = r.data.swarm?.canEdit ?? false
        FlowStore.shared.shownGoalRun = nil
    }

    func goOn(_ t: NightTask) {
        cancel()
        text = t.goal; done = t.result; canEdit = t.setup.canEdit
        FlowStore.shared.shownGoalRun = nil
    }

    private func notify(_ a: Asked) {
        let seen = NSApp?.isActive == true && FlowStore.shared.panel == .goals && FlowStore.shared.shownGoalRun == nil
        guard Bundle.main.bundleIdentifier != nil, !seen, !AppStore.shared.isHidden(a.project) else { return }
        let c = UNMutableNotificationContent()
        c.title = tr("Your goal has three options"); c.subtitle = ProjectNames.shown(a.project)
        c.body = tr("Choose one to start."); c.sound = .default
        c.userInfo = ["flowRun": Self.notice]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.notice, content: c, trigger: nil))
    }
}

/// The goal and, once estimated, its three options.
struct GoalPane: View {
    @Environment(FlowStore.self) private var flows
    let project: Project
    @FocusState private var focused: Bool

    var body: some View {
        let g = GoalStore.shared
        ScrollView {
            VStack(alignment: .leading, spacing: sp(16)) {
                if let a = g.asked, !AppStore.shared.isHidden(a.project) {
                    if let p = g.plan { options(a, p) } else { thinking(a) }
                } else { form(g) }
            }
            .padding(sp(16)).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
    }

    private func form(_ g: GoalStore) -> some View {
        @Bindable var g = g
        return VStack(alignment: .leading, spacing: sp(12)) {
            Text("What do you want to achieve?").font(.system(size: fs(13), weight: .semibold))
            if !g.done.isEmpty {
                HStack(spacing: sp(6)) {
                    Text("It goes on from the result of the last time.").font(.system(size: fs(12))).foregroundStyle(.secondary)
                    Button("Start from nothing") { g.done = "" }.buttonStyle(.link).font(.system(size: fs(12)))
                }
            }
            TextEditor(text: $g.text)
                .font(.system(size: fc(13))).frame(height: 110).focused($focused).takesKeyboard($focused)
                .scrollContentBackground(.hidden).padding(sp(6))
                .background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(0.06)))
            Toggle("It can change the files of the project", isOn: $g.canEdit)
            HStack(spacing: sp(8)) {
                Text("Who does it")
                NightWayMenu(way: NightStore.shared.goalWay) { NightStore.shared.goalWay = $0 ?? NightWay() }
                Text("in a new session of “\(project.name)”").foregroundStyle(.secondary)
            }
            HStack(spacing: sp(12)) {
                Button { g.estimate(project: project.path) } label: { Label("See Three Options", systemImage: "list.number") }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
                    .disabled(g.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Text("Nothing starts yet: an agent looks at “\(project.name)” and estimates it. You choose.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            started
            night
        }
        .font(.system(size: fs(12)))
    }

    /// The goals that were started, each with its session.
    @ViewBuilder private var started: some View {
        let list = NightStore.shared.goals.filter { !AppStore.shared.isHidden($0.project) }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: sp(8)) {
                Text("Your goals").font(.system(size: fs(13), weight: .semibold))
                ForEach(list.prefix(12)) { t in
                    HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
                        Image(systemName: t.state == .done ? "checkmark.circle.fill" : t.state == .failed ? "xmark.circle.fill" : t.state == .stopped ? "stop.circle.fill" : "play.circle.fill")
                            .foregroundStyle(t.state == .failed ? .red : t.state == .stopped ? .secondary : Color.green)
                        VStack(alignment: .leading, spacing: sp(2)) {
                            Text(verbatim: t.name).fontWeight(.medium).lineLimit(2).help(t.goal)
                            Text(verbatim: [ProjectNames.shown(t.project), t.way?.label, t.option.name, t.started?.formatted(date: .abbreviated, time: .shortened)].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
                            if t.session == nil, !t.result.isEmpty { Text(verbatim: t.result).foregroundStyle(.orange) }
                        }
                        Spacer(minLength: 0)
                        if let id = t.session { Button("Open Its Session") { flows.panel = nil; AppStore.shared.jump(to: id, cwd: t.project) } }
                        if t.state == .running { Button("Stop") { NightStore.shared.stopGoal(t) } } else {
                            if t.state == .done { Button("Go On With It") { GoalStore.shared.goOn(t) }.help("Estimates three ways to go on from this result") }
                            Button { NightStore.shared.removeGoal(t) } label: { Image(systemName: "xmark") }.help("Remove it from this list; its session stays").accessibilityLabel(Text("Remove it from this list; its session stays"))
                        }
                    }
                    .controlSize(.small)
                    .padding(sp(8)).background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(0.04)))
                }
            }
            .padding(.top, sp(8)).explains("goals")
        }
    }

    /// What waits for the night, which the estimate also takes into account.
    @ViewBuilder private var night: some View {
        let list = (NightStore.shared.current.map { [$0] } ?? []) + NightStore.shared.queued
        let shown = list.filter { !AppStore.shared.isHidden($0.project) }
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: sp(6)) {
                HStack(spacing: sp(8)) {
                    Label("For the night", systemImage: "moon.stars").font(.system(size: fs(13), weight: .semibold))
                    Button("Open the Queue") { flows.panel = .night }.buttonStyle(.link)
                }
                ForEach(shown.prefix(6)) { t in
                    HStack(spacing: sp(6)) {
                        Image(systemName: t.state == .running ? "play.circle.fill" : "clock").foregroundStyle(t.state == .running ? Color.green : .secondary)
                        Text(verbatim: t.name).lineLimit(1)
                        Text(verbatim: ProjectNames.shown(t.project)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .help(t.goal)
                }
                if shown.count > 6 { Text("and \(shown.count - 6) more").foregroundStyle(.secondary) }
                Text("The estimate takes into account those of this project, so as not to repeat them.").font(.system(size: fs(11))).foregroundStyle(.secondary)
            }
            .padding(.top, sp(8)).explains("night")
        }
    }

    private func thinking(_ a: GoalStore.Asked) -> some View {
        VStack(alignment: .leading, spacing: sp(12)) {
            goal(a)
            HStack(spacing: sp(10)) {
                ProgressView().controlSize(.small)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(verbatim: tr("Looking at the project to estimate it…") + " " + FlowPane.time(a.at, nil)).font(.system(size: fs(12))).foregroundStyle(.secondary)
                }
                Button("Cancel") { GoalStore.shared.cancel() }.controlSize(.small)
            }
            Text("You can go on with something else: a notification tells you when the options are ready.").font(.system(size: fs(12))).foregroundStyle(.secondary)
        }
    }

    private func goal(_ a: GoalStore.Asked) -> some View {
        VStack(alignment: .leading, spacing: sp(4)) {
            Text(verbatim: ProjectNames.shown(a.project)).font(.system(size: fs(11), weight: .semibold)).foregroundStyle(.secondary)
            Text(verbatim: a.goal).font(.system(size: fs(14), weight: .semibold)).lineLimit(5).textSelection(.enabled)
        }
    }

    private func options(_ a: GoalStore.Asked, _ p: GoalPlan) -> some View {
        let past = flows.pastSteps
        return VStack(alignment: .leading, spacing: sp(14)) {
            goal(a)
            if let f = GoalStore.shared.failure {
                Text("It could not be estimated, so these are the usual sizes.").font(.system(size: fs(12))).foregroundStyle(.orange).help(f)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: sp(12)) { cards(a, p, past) }.frame(minWidth: 660 * CGFloat(AppStore.shared.panelScale))
                VStack(spacing: sp(12)) { cards(a, p, past) }
            }
            if !p.why.isEmpty { Text(verbatim: p.why).font(.system(size: fs(12))).fixedSize(horizontal: false, vertical: true) }
            Text(past.count >= 5 ? "The time and the tokens come from what your last steps took. The runs are the most it can use, and count towards your plans' limits."
                 : "The time is a rough figure until there are more past runs to compare with. The runs are the most it can use, and count towards your plans' limits.")
                .font(.system(size: fs(11))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Change the Goal") { GoalStore.shared.cancel() }
                Button("Estimate Again") { let g = GoalStore.shared; g.cancel(); g.text = a.goal; g.estimate(project: a.project) }
            }
            .controlSize(.small)
        }
    }

    private func cards(_ a: GoalStore.Asked, _ p: GoalPlan, _ past: [StepResult]) -> some View {
        ForEach(Array(p.options.enumerated()), id: \.element.id) { i, o in
            GoalCard(option: o, best: i == p.recommended, canEdit: a.canEdit,
                     cost: .of(o.setup(coordinator: NightStore.shared.goalWay.agent, team: [NightStore.shared.goalWay.agent], canEdit: a.canEdit), past: past))
        }
    }
}

private struct GoalCard: View {
    let option: GoalOption
    let best: Bool
    let canEdit: Bool
    let cost: GoalCost

    var body: some View {
        VStack(alignment: .leading, spacing: sp(10)) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: option.name).font(.system(size: fs(14), weight: .bold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if best {
                    Text("Recommended").font(.system(size: fs(10), weight: .semibold)).foregroundStyle(.white).fixedSize()
                        .padding(.horizontal, sp(6)).padding(.vertical, sp(2)).background(Capsule().fill(Color.accentColor))
                }
            }
            Text(verbatim: option.delivers).fixedSize(horizontal: false, vertical: true)
            if !option.leavesOut.isEmpty {
                Text(verbatim: tr("Left out:") + " " + option.leavesOut).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: sp(3)) {
                Label("About \(cost.minutes) min", systemImage: "clock")
                Label("Up to \(cost.runs) runs", systemImage: "circle.hexagongrid")
                if let t = cost.tokens { Label { Text("Up to about \(formatTokens(t)) tokens") } icon: { Image(systemName: "number") } }
            }
            .foregroundStyle(.secondary)
            if best { button.buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command) } else { button.buttonStyle(.bordered) }
            later
        }
        .font(.system(size: fs(12)))
        .padding(sp(14)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: rad(10)).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: rad(10)).strokeBorder(best ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: best ? 2 : 1))
    }

    private var button: some View {
        Button { GoalStore.shared.choose(option) } label: { Text("Start This One").frame(maxWidth: .infinity) }
    }
    private var later: some View {
        Button { GoalStore.shared.leave(option) } label: { Label("Leave It for the Night", systemImage: "moon.stars").frame(maxWidth: .infinity) }
            .buttonStyle(.bordered).help("It goes to the queue of long tasks, and you see it there").explains("night")
    }
}
