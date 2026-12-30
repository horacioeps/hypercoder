import AppKit
import SwiftUI

extension AgentKind {
    var short: String { self == .cursor ? "Cursor" : label }
    var color: Color {
        switch self {
        case .claude: return .orange
        case .codex: return .teal
        case .cursor: return .indigo
        case .local: return .green
        }
    }
}

/// «Workflows» and «Agentic Swarms» in the top bar.
struct FlowButtons: View {
    @Environment(FlowStore.self) private var flows
    var body: some View {
        // With little room, only the icons; the mouse over one says its name.
        ViewThatFits(in: .horizontal) { row.environment(\.namesInBar, true); row.environment(\.namesInBar, false) }
    }

    private var row: some View {
        HStack(spacing: 6) {
            HomeButton()
            Button { AppStore.shared.openQuickChat() } label: { TopTab(icon: "bubble.left.and.bubble.right", name: "Quick Chat") }
                .buttonStyle(.plain).help("New chat for a question of no project (⌥⌘C)").explains("quick-chat")
            button(.goals, "Goals", "target", tr("Goals: say what you want to achieve, choose how far to go, and the agents do it"))
            button(.night, "Night", "moon.stars", tr("Night: long tasks in a queue, for while you sleep or whenever you say"), news: NightStore.shared.news)
            if FaenaStore.shared.isOn { button(.plan, "Plan", "list.bullet.indent", tr("Plan: the tasks of this project in the order they can be done, the same as in Faena"), news: PlanStore.shared.proposal != nil && flows.panel != .plan) }
            button(.workflows, "Workflows", "point.3.connected.trianglepath.dotted", tr("Workflows: run a prompt through several agents, one after another or in parallel"))
            button(.swarms, "Agentic Swarms", "circle.hexagongrid.fill", tr("Agentic Swarms: a coordinator divides the work among several agents"))
            button(.helpers, "Helpers", "person.wave.2", tr("Helpers: projects with a name that any agent can ask for things"))
            button(.usage, "Usage", "chart.bar.xaxis", tr("Usage: the tokens of each agent, by day, model, project and session"))
            button(.daily, "Daily Summary", "sun.horizon", tr("Daily Summary: what was done each day in all your projects (⇧⌘Y)"))
            button(.changelog, "Changelog", "list.bullet.clipboard", tr("What each version of Hypercoder brought"), about: "version")
            ManualButton()
        }
        .fixedSize()
    }

    private func button(_ p: FlowPanel, _ name: LocalizedStringKey, _ icon: String, _ help: String, about: String? = nil, news: Bool = false) -> some View {
        // The manual, while open, is over the panel: only its button is lit.
        let on = flows.panel == p && AppStore.shared.manualAt == nil
        return Button { flows.panel = on ? nil : p } label: { TopTab(icon: icon, name: name, on: on, busy: flows.isRunning(p), news: news) }
            .buttonStyle(.plain)
            .help(help).explains(about ?? p.rawValue)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The first of the top bar: back to the sessions from any other screen.
struct HomeButton: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Button { store.goHome() } label: { TopTab(icon: "house", name: "Home", on: store.isHome) }
            .buttonStyle(.plain).help("Home: your sessions (⇧⌘H)").explains("home").accessibilityAddTraits(store.isHome ? .isSelected : [])
    }
}

extension AppStore {
    /// The session is in the center, and nothing else.
    var isHome: Bool { FlowStore.shared.panel == nil && manualAt == nil && !showThreads }
    func goHome() {
        hideCards()
        if showThreads { toggleThreads() }
        FlowStore.shared.panel = nil
        closeManual()
    }
}

private struct NamesInBar: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues { var namesInBar: Bool { get { self[NamesInBar.self] } set { self[NamesInBar.self] = newValue } } }

/// What takes the place of the session, in the center.
struct CenterPane: View {
    let panel: FlowPanel
    let project: Project
    var body: some View {
        switch panel {
        case .helpers: HelpersPane(project: project)
        case .night: NightPane()
        case .plan: PlanPane(project: project)
        case .usage: UsagePane()
        case .changelog: ChangelogView()
        case .summary: SummaryPane(project: project)
        case .daily: DailyPane()
        case .goals, .workflows, .swarms: FlowPane(panel: panel, project: project)
        }
    }
}

/// In the bar of a session: takes its last answer to a workflow or a swarm.
struct FlowSessionMenu: View {
    @Environment(FlowStore.self) private var flows
    let id: String
    let title: String
    let kind: AgentKind
    let project: String
    var body: some View {
        Menu {
            Section("Run the Last Answer Through…") {
                ForEach(flows.workflows) { w in
                    Button { flows.open(.workflows, workflow: w.id, from: id, title: title, kind: kind, project: project) } label: { Text(verbatim: w.name) }
                }
            }
            Divider()
            Button { flows.open(.swarms, from: id, title: title, kind: kind, project: project) } label: { Text(verbatim: "Agentic Swarm") }
        } label: {
            Label { Text(verbatim: "Workflow") } icon: { Image(systemName: "point.3.connected.trianglepath.dotted") }.font(.system(size: fs(11)))
        }
        .menuStyle(.button).buttonStyle(.bordered).controlSize(.small).fixedSize()
        .help("Runs this session's last answer through a workflow or a swarm").explains("workflow-button")
    }
}

struct FlowPane: View {
    @Environment(FlowStore.self) private var flows
    let panel: FlowPanel
    let project: Project
    @State private var selected: String?

    private var run: FlowRun? {
        flows.run(flows.shown(panel)).flatMap { AppStore.shared.isHidden($0.data.project) ? nil : $0 }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if panel == .goals, run == nil { GoalPane(project: project) } else {
                if let run { runInfo(run) } else { input }
                Divider()
                canvas
                Divider()
                detail
            }
        }
        .background(readingSurface)
        .onChange(of: panel) { selected = nil }
        .onChange(of: flows.currentId) { selected = nil }
        .onChange(of: run?.id) { selected = nil }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: sp(10)) {
            Image(systemName: panel == .goals ? "target" : panel == .swarms ? "circle.hexagongrid.fill" : "point.3.connected.trianglepath.dotted").foregroundStyle(Color.accentColor)
            if panel == .workflows {
                Menu {
                    ForEach(flows.workflows) { w in
                        Button { flows.currentId = w.id; flows.shownWorkflowRun = nil } label: { Text(verbatim: w.name) }
                    }
                } label: { Text(verbatim: run?.data.title ?? flows.current?.name ?? "Workflow").font(.system(size: fs(14), weight: .bold)) }
                    .menuStyle(.button).buttonStyle(.borderless).fixedSize()
                    .help("Choose another workflow")
                Menu {
                    Section("New From…") {
                        ForEach(FlowTemplate.allCases) { t in Button { flows.add(t) } label: { Text(verbatim: t.name) } }
                    }
                    Divider()
                    Button("Duplicate") { flows.duplicate() }
                    Button("Rename…") { flows.rename() }
                    Button("Delete…") { flows.deleteCurrent() }
                } label: { Label("New workflow", systemImage: "plus").font(.system(size: fs(12))) }
                    .menuStyle(.button).buttonStyle(.borderless).fixedSize()
            } else if panel == .goals {
                Text("Goals").font(.system(size: fs(14), weight: .bold))
            } else {
                Text(verbatim: "Agentic Swarm").font(.system(size: fs(14), weight: .bold))
            }
            Spacer(minLength: 0)
            let past = flows.runs.filter { $0.data.panel == panel && !AppStore.shared.isHidden($0.data.project) }
            if !past.isEmpty {
                Menu {
                    ForEach(past) { r in
                        Button { flows.show(r.id) } label: {
                            Text(verbatim: "\(r.data.title) — \(ProjectNames.shown(r.data.project)) · " + (r.isRunning ? tr("running") : r.data.started.formatted(date: .abbreviated, time: .shortened)))
                        }
                    }
                } label: { Label("Results · \(past.count)", systemImage: "clock.arrow.circlepath").font(.system(size: fs(12))) }
                    .menuStyle(.button).buttonStyle(.borderless).fixedSize()
            }
            Button { flows.panel = nil } label: { Image(systemName: "xmark").font(.system(size: fs(11), weight: .semibold)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Back to the session")
        }
        .padding(.horizontal, sp(16)).frame(height: PanelRows.top + PanelRows.title + PanelRows.boxInset + PanelRows.header)
    }

    // MARK: What you ask

    private var input: some View {
        @Bindable var f = flows
        let text = panel == .swarms ? flows.goal : flows.prompt
        let runs = panel == .swarms ? flows.swarm.mostRuns : flows.current?.steps.count ?? 0
        return VStack(alignment: .leading, spacing: sp(8)) {
            HStack {
                Text(panel == .swarms ? "Goal" : "Prompt").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary)
                if flows.origin != nil {
                    Text("From the session “\(flows.originTitle)”").font(.system(size: fs(11))).foregroundStyle(.secondary).lineLimit(1)
                    Button { flows.origin = nil } label: { Image(systemName: "xmark.circle.fill").font(.system(size: fs(10))) }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Unlink it from that session")
                }
                Spacer()
                if panel == .swarms { examples }
            }
            TextEditor(text: panel == .swarms ? $f.goal : $f.prompt)
                .font(.system(size: fc(13))).frame(height: 84)
                .scrollContentBackground(.hidden).padding(sp(6))
                .background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(0.06)))
            HStack(spacing: sp(12)) {
                Button { flows.start(panel, project: project.path) } label: { Label("Run", systemImage: "play.fill") }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || runs == 0)
                Text(panel == .swarms ? "Up to \(runs) runs in “\(project.name)”. They count towards your plans' limits." : "\(runs) runs in “\(project.name)”. They count towards your plans' limits.")
                    .font(.system(size: fs(11))).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(sp(16))
    }

    private var examples: some View {
        Menu("Examples") {
            Button("Research a topic in depth") { flows.goal = tr("Research this topic in depth, cross-check the sources and deliver a report with links: ") }
            Button("Find bugs in this project") { flows.goal = tr("Find the most serious bugs in this project. Verify each one in the code before accepting it and sort them by importance, with file and line.") }
            Button("Ideas and filter") { flows.goal = tr("Propose many different ideas, criticize them harshly and keep the best three, explaining why, for: ") }
        }
        .menuStyle(.button).buttonStyle(.borderless).fixedSize().font(.system(size: fs(11)))
    }

    private func runInfo(_ r: FlowRun) -> some View {
        HStack(spacing: sp(10)) {
            if r.isRunning { ProgressView().controlSize(.small) } else {
                Image(systemName: r.wasStopped ? "stop.circle.fill" : r.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(r.wasStopped ? Color.secondary : r.failed ? .orange : .green)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: r.data.goal ?? r.data.prompt).font(.system(size: fs(12))).lineLimit(2).help(r.data.prompt)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(verbatim: ProjectNames.shown(r.data.project) + " · " + (r.isRunning ? tr("running") : r.wasStopped ? tr("stopped") : tr("finished")) + " · " + Self.time(r.data.started, r.data.ended))
                        .font(.system(size: fs(11))).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if r.isRunning { Button("Stop") { r.stop() } }
            if panel == .goals, !r.isRunning, !r.final.isEmpty {
                Button("Go On With It") { GoalStore.shared.goOn(r) }.help("Estimates three ways to go on from this result")
            }
            Button(panel == .workflows ? "Back to the Design" : "New Goal") { flows.setShown(nil, panel) }
        }
        .padding(sp(16))
    }

    static func time(_ from: Date?, _ to: Date?) -> String {
        guard let from else { return "" }
        let s = Int((to ?? Date()).timeIntervalSince(from))
        return s < 60 ? "\(s) s" : "\(s / 60) min \(s % 60) s"
    }

    // MARK: Drawing

    @ViewBuilder private var canvas: some View {
        if let run {
            FlowCanvas(steps: run.data.steps, results: run.data.results, start: panel == .workflows ? "Prompt" : tr("Goal"), editable: false, selected: $selected)
        } else if panel == .workflows {
            FlowCanvas(steps: flows.current?.steps ?? [], results: nil, start: "Prompt", editable: true, selected: $selected)
        } else {
            FlowCanvas(steps: Self.sketch(flows.swarm), results: nil, start: tr("Goal"), editable: false, selected: .constant(nil))
        }
    }

    /// How a swarm would look if it used everything it is allowed to.
    static func sketch(_ s: SwarmSetup) -> [FlowStep] {
        let mid = Double(s.agents - 1) / 2
        var out = [FlowStep(id: "c1", name: tr("Coordinator"), agent: s.coordinator, x: FlowLayout.x(0), y: FlowLayout.y(mid))]
        for r in 1...max(1, s.rounds) {
            let col = Double(r) * 2
            let w = (0..<s.agents).map { i in
                FlowStep(id: "w\(r)-\(i)", name: tr("Agent \(i + 1)"), agent: s.team.isEmpty ? .claude : s.team[i % s.team.count], canEdit: s.canEdit, inputs: ["c\(r)"], x: FlowLayout.x(col - 1), y: FlowLayout.y(Double(i)))
            }
            out += w + [FlowStep(id: "c\(r + 1)", name: tr("Coordinator") + " \(r + 1)", agent: s.coordinator, inputs: w.map(\.id), x: FlowLayout.x(col), y: FlowLayout.y(mid))]
        }
        return out
    }

    // MARK: Below the drawing

    @ViewBuilder private var detail: some View {
        if let run {
            let step = selected.flatMap { s in run.data.steps.first { $0.id == s } }
            FlowAnswer(run: run, step: step).id(step?.id ?? "final")
        } else if panel == .swarms {
            ScrollView { SwarmForm().padding(sp(16)).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: .infinity)
        } else if let w = flows.current, let s = selected.flatMap({ w.step($0) }) {
            ScrollView { StepForm(workflow: w, step: s, selected: $selected).padding(sp(16)) }.frame(maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: sp(10)) {
                AddStepButton(selected: $selected)
                Text("Click a box to change its agent, model or instructions. Drag it to move it. To join two, drag from the dot on its right to the other one.")
                    .font(.system(size: fs(12))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("Boxes that receive from no other start at the same time, with your prompt. The result is what the ones that pass to no other answer.")
                    .font(.system(size: fs(12))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(sp(16)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

private struct AddStepButton: View {
    @Environment(FlowStore.self) private var flows
    @Binding var selected: String?
    var body: some View {
        Button {
            flows.update { w in
                // To the right of the selected one, or of the last, and receiving from it.
                let from = selected.flatMap { w.step($0) } ?? w.steps.max { $0.x < $1.x }
                var s = FlowStep(name: tr("Step \(w.steps.count + 1)"), prompt: from == nil ? "{{prompt}}" : tr("Request:") + "\n{{prompt}}\n\n{{respuestas}}",
                                 inputs: from.map { [$0.id] } ?? [], x: (from?.x ?? FlowLayout.x(-1)) + 188, y: from?.y ?? FlowLayout.y(0))
                while w.steps.contains(where: { abs($0.x - s.x) < 150 && abs($0.y - s.y) < 60 }) { s.y += 82 }
                w.steps.append(s)
                selected = s.id
            }
        } label: { Label("Add Step", systemImage: "plus.rectangle") }
    }
}

// MARK: Canvas

struct FlowCanvas: View {
    @Environment(FlowStore.self) private var flows
    let steps: [FlowStep]
    let results: [String: StepResult]?
    let start: String
    let editable: Bool
    @Binding var selected: String?
    @State private var link: (from: String, to: CGPoint)?
    @State private var grab: (id: String, x: Double, y: Double)?

    private let node = FlowLayout.node
    private let end = CGSize(width: 86, height: 34)

    static func hit(_ p: CGPoint, _ steps: [FlowStep]) -> String? {
        steps.last { CGRect(origin: CGPoint(x: $0.x, y: $0.y), size: FlowLayout.node).insetBy(dx: -8, dy: -8).contains(p) }?.id
    }

    var body: some View {
        let right = (steps.map(\.x).max() ?? FlowLayout.first) + node.width
        let bottom = (steps.map(\.y).max() ?? 0) + node.height
        let top = steps.map(\.y).min() ?? 0
        let mid = (top + bottom) / 2
        let from = CGPoint(x: 12 + end.width, y: mid), to = CGPoint(x: right + 30, y: mid)
        let size = CGSize(width: to.x + end.width + 12, height: bottom + 18)
        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle()).onTapGesture { selected = nil }
                Canvas { ctx, _ in
                    for s in steps {
                        if s.inputs.isEmpty { draw(ctx, from, input(s), s) }
                        for i in s.inputs { if let a = steps.first(where: { $0.id == i }) { draw(ctx, output(a), input(s), s) } }
                    }
                    for s in Workflow.last(steps) { draw(ctx, output(s), to, s) }
                    if let l = link, let a = steps.first(where: { $0.id == l.from }) {
                        ctx.stroke(curve(output(a), l.to), with: .color(.accentColor), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    }
                }
                .allowsHitTesting(false)
                pill(start, "text.cursor").position(x: 12 + end.width / 2, y: mid)
                pill(tr("Result"), "flag.checkered").position(x: to.x + end.width / 2, y: mid).onTapGesture { selected = nil }
                ForEach(steps) { s in
                    box(s).position(x: s.x + node.width / 2, y: s.y + node.height / 2)
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "flow")
        }
        .frame(height: min(max(size.height, 120), 330))
        .background(Color.primary.opacity(0.03))
    }

    private func input(_ s: FlowStep) -> CGPoint { CGPoint(x: s.x, y: s.y + node.height / 2) }
    private func output(_ s: FlowStep) -> CGPoint { CGPoint(x: s.x + node.width, y: s.y + node.height / 2) }

    private func curve(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { p in
            let d = max(18, abs(b.x - a.x) / 2)
            p.move(to: a)
            p.addCurve(to: b, control1: CGPoint(x: a.x + d, y: a.y), control2: CGPoint(x: b.x - d, y: b.y))
        }
    }

    private func draw(_ ctx: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ step: FlowStep) {
        let state = results?[step.id]?.state
        let color: Color = state == .running ? .green : state == .done ? .green.opacity(0.55) : .secondary.opacity(0.6)
        ctx.stroke(curve(a, b), with: .color(color), lineWidth: state == .running ? 2.5 : 1.5)
        ctx.fill(Path { p in p.move(to: b); p.addLine(to: CGPoint(x: b.x - 7, y: b.y - 4)); p.addLine(to: CGPoint(x: b.x - 7, y: b.y + 4)); p.closeSubpath() }, with: .color(color))
    }

    private func pill(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 10)); Text(verbatim: text).font(.system(size: 11.5, weight: .semibold)).lineLimit(1) }
            .frame(width: end.width, height: end.height)
            .background(Capsule().fill(Color.accentColor.opacity(0.2)))
            .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.6)))
    }

    private func box(_ s: FlowStep) -> some View {
        let r = results?[s.id]
        let on = selected == s.id
        return HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(s.agent.color).frame(width: 4).padding(.vertical, 8)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: s.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                HStack(spacing: 4) {
                    Text(verbatim: s.agent.short + (s.model.isEmpty ? "" : " · " + s.model)).lineLimit(1)
                    if s.canEdit { Image(systemName: "pencil").help("Can change files") }
                }
                .font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if results != nil { status(r) }
        }
        .padding(.horizontal, 7)
        .frame(width: node.width, height: node.height)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Color.accentColor : tint(r) ?? Color.primary.opacity(0.18), lineWidth: on ? 2 : 1.2))
        .contentShape(Rectangle())
        .help(s.name)
        .onTapGesture { selected = s.id }
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("flow")).onChanged { v in
            guard editable else { return }
            if grab?.id != s.id { grab = (s.id, s.x, s.y); selected = s.id }
            guard let g = grab else { return }
            flows.update { w in
                guard let i = w.steps.firstIndex(where: { $0.id == s.id }) else { return }
                w.steps[i].x = max(FlowLayout.first, g.x + v.translation.width)
                w.steps[i].y = max(8, g.y + v.translation.height)
            }
        }.onEnded { _ in grab = nil })
        .overlay(alignment: .trailing) {
            if editable {
                Circle().fill(Color.accentColor).frame(width: 11, height: 11)
                    .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1))
                    .padding(7).contentShape(Circle()).offset(x: 12.5)
                    .help("Drag to another box to pass it the answer")
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("flow"))
                        .onChanged { link = (s.id, $0.location) }
                        .onEnded { v in
                            link = nil
                            guard let to = Self.hit(v.location, steps), to != s.id else { return }
                            if flows.current?.canConnect(s.id, to: to) == true { flows.update { $0.connect(s.id, to: to) } } else { NSSound.beep() }
                        })
            }
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    private func tint(_ r: StepResult?) -> Color? {
        switch r?.state {
        case .running, .done: return .green
        case .failed: return .red
        default: return nil
        }
    }

    @ViewBuilder private func status(_ r: StepResult?) -> some View {
        switch r?.state ?? .pending {
        case .pending: Image(systemName: "circle.dotted").foregroundStyle(.tertiary)
        case .running: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        case .stopped: Image(systemName: "minus.circle").foregroundStyle(.secondary)
        }
    }
}

// MARK: Forms

private struct FieldLabel: View {
    let text: LocalizedStringKey
    init(_ t: LocalizedStringKey) { text = t }
    var body: some View { Text(text).font(.system(size: fs(11), weight: .semibold)).foregroundStyle(.secondary) }
}

private struct AgentPicker: View {
    @Binding var agent: AgentKind
    var body: some View {
        Picker("", selection: $agent) {
            ForEach([AgentKind.claude, .codex, .cursor], id: \.self) { Text(verbatim: $0.short).tag($0) }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }
}

struct StepForm: View {
    @Environment(FlowStore.self) private var flows
    let workflow: Workflow
    let step: FlowStep
    @Binding var selected: String?

    private func bind<T>(_ k: WritableKeyPath<FlowStep, T>) -> Binding<T> {
        Binding(get: { flows.current?.step(step.id)?[keyPath: k] ?? step[keyPath: k] },
                set: { v in flows.update { w in if let i = w.steps.firstIndex(where: { $0.id == step.id }) { w.steps[i][keyPath: k] = v } } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: sp(10)) {
            HStack(spacing: sp(10)) {
                TextField("Name", text: bind(\.name)).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                AgentPicker(agent: bind(\.agent))
                Spacer(minLength: 0)
                AddStepButton(selected: $selected)
                Button(role: .destructive) { flows.update { $0.remove(step.id) }; selected = nil } label: { Image(systemName: "trash") }
                    .help("Delete this step")
            }
            HStack(spacing: sp(10)) {
                TextField("Model: the usual one", text: bind(\.model)).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                    .help("Empty: the one that agent always uses")
                Toggle("Can change files", isOn: bind(\.canEdit))
                    .help("Otherwise it only reads. Steps that change files take turns so they don't clash")
                Spacer(minLength: 0)
            }
            let others = workflow.steps.filter { $0.id != step.id }
            if !others.isEmpty {
                HStack(spacing: sp(10)) {
                    FieldLabel("Receives from")
                    ForEach(others) { o in
                        let on = step.inputs.contains(o.id)
                        Toggle(isOn: Binding(get: { on }, set: { v in
                            flows.update { w in
                                if v { w.connect(o.id, to: step.id) } else if let i = w.steps.firstIndex(where: { $0.id == step.id }) { w.steps[i].inputs.removeAll { $0 == o.id } }
                            }
                        })) { Text(verbatim: o.name).lineLimit(1) }
                            .toggleStyle(.checkbox).disabled(!on && !workflow.canConnect(o.id, to: step.id))
                    }
                }
            }
            FieldLabel("Instructions")
            TextEditor(text: bind(\.prompt)).font(.system(size: fc(12.5))).frame(minHeight: 110)
                .scrollContentBackground(.hidden).padding(sp(6))
                .background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(0.06)))
            Text("“{{prompt}}” is what you ask and “{{answers}}”, what the previous steps answered. If you leave them out, they are added at the end.")
                .font(.system(size: fs(11))).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: fs(12)))
    }
}

/// Who coordinates and who works: the same for the swarms and the goals.
struct SwarmTeam: View {
    @Environment(FlowStore.self) private var flows
    var body: some View {
        @Bindable var f = flows
        HStack(spacing: sp(10)) { FieldLabel("Coordinator"); AgentPicker(agent: $f.swarm.coordinator) }
        HStack(spacing: sp(10)) {
            FieldLabel("Team")
            ForEach([AgentKind.claude, .codex, .cursor], id: \.self) { k in
                let on = flows.swarm.team.contains(k)
                Toggle(isOn: Binding(get: { on }, set: { v in
                    let team = [AgentKind.claude, .codex, .cursor].filter { $0 == k ? v : flows.swarm.team.contains($0) }
                    if !team.isEmpty { flows.swarm.team = team }
                })) { Text(verbatim: k.short) }.toggleStyle(.checkbox)
            }
        }
    }
}

struct SwarmForm: View {
    @Environment(FlowStore.self) private var flows
    var body: some View {
        @Bindable var f = flows
        VStack(alignment: .leading, spacing: sp(12)) {
            SwarmTeam()
            Stepper("Agents at once: \(flows.swarm.agents)", value: $f.swarm.agents, in: 1...6)
            Stepper("Rounds at most: \(flows.swarm.rounds)", value: $f.swarm.rounds, in: 1...5)
            Toggle("They can change files (then they work one at a time)", isOn: $f.swarm.canEdit)
            Text("The coordinator decides which tasks are needed, gives them out and, with what it gets back, starts another round or writes the answer. The drawing is the most it can use.")
                .font(.system(size: fs(12))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: fs(12)))
    }
}

// MARK: Answers

/// Answer of a step or, without one, the result of the run.
struct FlowAnswer: View {
    @Environment(FlowStore.self) private var flows
    @Environment(AppStore.self) private var store
    let run: FlowRun
    let step: FlowStep?
    @State private var showPrompt = false

    var body: some View {
        let r = step.map { run.result($0.id) }
        let text = r?.text ?? run.final
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: sp(10)) {
                Text(verbatim: step?.name ?? tr("Result")).font(.system(size: fs(13), weight: .bold)).lineLimit(1)
                if let step { Text(verbatim: step.agent.short + (r?.started == nil ? "" : " · " + FlowPane.time(r?.started, r?.ended))).font(.system(size: fs(11))).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
                if let step, !step.prompt.isEmpty { Button("Instructions") { showPrompt.toggle() }.popover(isPresented: $showPrompt) { prompt(step.prompt) } }
                if let step, let r, r.session != nil, r.state == .done {
                    Button("Open Its Session") { flows.openSession(step, r, project: run.data.project) }.help("Go on with the conversation with this agent")
                }
                if !text.isEmpty {
                    if let o = run.data.origin, store.terminals[o]?.running == true {
                        Button("Take to the Session") { flows.insert(text, into: o) }
                            .help("Writes it in “\(store.scannedTitle(o) ?? tr("Session"))” without sending it")
                    }
                    Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) } label: { Label("Copy", systemImage: "doc.on.doc") }
                }
            }
            .controlSize(.small)
            .padding(.horizontal, sp(16)).padding(.vertical, sp(8))
            ScrollView {
                Group {
                    if text.isEmpty { Text(waiting(r)).font(.system(size: fc(13))).foregroundStyle(.secondary) }
                    else if r?.state == .failed { Text(verbatim: text).font(.system(size: fc(12), design: .monospaced)).foregroundStyle(.red).textSelection(.enabled) }
                    else { MarkdownView(text) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, sp(16)).padding(.bottom, sp(16))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func waiting(_ r: StepResult?) -> LocalizedStringKey {
        if let r {
            switch r.state {
            case .running: return "Working…"
            case .stopped: return r.started == nil ? "It didn't run." : "Stopped before finishing."
            default: return "Waiting for the previous steps."
            }
        }
        return run.isRunning ? "The result will show here. Click a box to see what it answers." : "It gave no result. Click the boxes to see why."
    }

    private func prompt(_ t: String) -> some View {
        ScrollView { Text(verbatim: t).font(.system(size: fc(12))).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(sp(16)) }
            .frame(width: 460, height: 320)
    }
}
