import SwiftUI

/// Beside the name of a session, for good: it was started from Goals or from Night.
struct OriginTag: View {
    let id: String
    var body: some View {
        if let o = NightStore.shared.origin(id) {
            let color = o == .goals ? Color.teal : .indigo
            HStack(spacing: sp(3)) {
                Image(systemName: o == .goals ? "target" : "moon.stars.fill").font(.system(size: fs(9), weight: .semibold))
                Text(o == .goals ? "Goals" : "Night").font(.system(size: fs(10), weight: .semibold))
            }
            .foregroundStyle(.white).lineLimit(1).fixedSize()
            .padding(.horizontal, sp(6)).padding(.vertical, sp(1.5))
            .background(Capsule().fill(color))
            .help(o == .goals ? "Started from Goals" : "Started from Night").explains(o == .goals ? "goals" : "night")
        }
    }
}

/// Which agent, and on which machine.
struct NightWayMenu: View {
    @Environment(AppStore.self) private var store
    let way: NightWay
    /// The one for all the tasks; nil when this menu is the one that chooses it.
    var usual: NightWay?
    var isOwn = true
    let choose: (NightWay?) -> Void

    var body: some View {
        Menu {
            if let usual { Toggle(tr("Like the rest: \(usual.label)"), isOn: Binding(get: { !isOwn }, set: { _ in choose(nil) })); Divider() }
            ForEach([""] + store.remoteHosts, id: \.self) { h in
                Section(h.isEmpty ? tr("This Mac") : h) {
                    ForEach([AgentKind.claude, .codex, .cursor], id: \.self) { k in
                        let w = NightWay(agent: k, host: h)
                        Toggle(isOn: Binding(get: { isOwn && way == w }, set: { _ in choose(w) })) { Text(verbatim: w.label) }
                    }
                }
            }
        } label: { Label { Text(verbatim: way.label) } icon: { Image(systemName: way.host.isEmpty ? "laptopcomputer" : "server.rack") } }
            .controlSize(.regular).fixedSize().help("Which agent does it, and where").explains("night")
    }
}

/// The queue of long tasks, when it runs, what was found in your projects and the last results.
struct NightPane: View {
    @Environment(FlowStore.self) private var flows
    @State private var open: Set<String> = []
    private var night: NightStore { .shared }

    static func clock(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

    var body: some View {
        VStack(spacing: 0) {
            CenterHeader(icon: "moon.stars", title: "Night") { EmptyView() }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: sp(20)) {
                    status
                    settings
                    queue
                    ideas
                    results
                }
                .font(.system(size: fs(12))).padding(sp(16)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(readingSurface)
        .onDisappear { night.seen() }
    }

    // MARK: Now

    private var status: some View {
        VStack(alignment: .leading, spacing: sp(8)) {
            if let w = night.work {
                HStack(spacing: sp(10)) {
                    ProgressView().controlSize(.small)
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        if let t = night.current { Text(verbatim: "\(t.name) · \(FlowPane.time(t.started, nil))").font(.system(size: fs(14), weight: .semibold)) } else {
                            Text("Waiting to begin the next one").font(.system(size: fs(14), weight: .semibold))
                        }
                    }
                    if let t = night.current { goTo(t) }
                    if !w.last { Button("Stop After This One") { night.stopAfterThis() } }
                    Button("Stop Now") { night.stopNow() }
                }
                if w.last { Text("It ends this one and begins no other.").foregroundStyle(.secondary) }
            } else {
                HStack(spacing: sp(12)) {
                    Button { night.startNow() } label: { Label("Start Now", systemImage: "play.fill") }.buttonStyle(.borderedProminent).disabled(night.queued.isEmpty)
                    Group {
                        if night.queued.isEmpty { Text("The queue is empty.") } else if night.settings.isOn, let d = NightRules.next(night.settings, now: Date()) {
                            Text("By itself, \(d.formatted(.relative(presentation: .named))) (\(Self.clock(night.settings.from))).")
                        } else { Text("It won't begin by itself: turn it on below, or start it now.") }
                    }
                    .foregroundStyle(.secondary)
                }
                if let n = night.note { Label { Text(verbatim: tr("The last time it stopped before the end:") + " " + n) } icon: { Image(systemName: "exclamationmark.triangle") }.foregroundStyle(.orange) }
            }
        }
    }

    // MARK: Settings

    private var settings: some View {
        @Bindable var n = night
        return VStack(alignment: .leading, spacing: sp(8)) {
            HStack(spacing: sp(8)) {
                Toggle("Every night, from", isOn: $n.settings.isOn)
                hour($n.settings.from)
                Text("to")
                hour($n.settings.to)
            }
            HStack(spacing: sp(8)) {
                Text("Begin no other task above")
                Picker("", selection: $n.settings.most) { ForEach([50, 60, 70, 80, 90, 100], id: \.self) { Text(verbatim: "\($0) %").tag($0) } }.labelsHidden().fixedSize()
                Text("of a plan's limit")
            }
            HStack(spacing: sp(8)) {
                Text("Done by")
                NightWayMenu(way: night.usual) { night.settings.way = $0 }
                Text("unless a task says otherwise").foregroundStyle(.secondary)
            }
            Toggle("By itself, only if the Mac is plugged in", isOn: $n.settings.onlyPlugged)
            HStack(spacing: sp(8)) {
                Toggle("Remind me at", isOn: $n.settings.reminds)
                hour($n.settings.remindAt)
            }
            Text("The Mac doesn't go to sleep while it works, nor in the four hours before it begins by itself. With the lid closed it does sleep, and the work stops until you open it.")
                .font(.system(size: fs(11))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(sp(12)).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: rad(10)).fill(Color.primary.opacity(0.04)))
    }

    private func hour(_ m: Binding<Int>) -> some View {
        let c = Calendar.current
        return DatePicker("", selection: Binding(get: { NightRules.at(m.wrappedValue, Date(), c) ?? Date() }, set: { d in
            m.wrappedValue = c.component(.hour, from: d) * 60 + c.component(.minute, from: d)
        }), displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.stepperField).fixedSize()
    }

    // MARK: Lists

    private var queue: some View {
        let q = night.queued, past = flows.pastSteps, costs = q.map { GoalCost.of($0.setup, past: past) }
        return VStack(alignment: .leading, spacing: sp(8)) {
            head("Queue", q.isEmpty ? nil : total(costs))
            if q.isEmpty { Text("Write a goal and, in the option you like, press “Leave It for the Night”; or look for long tasks in your projects.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            ForEach(Array(q.enumerated()), id: \.element.id) { i, t in
                card(t.option, goal: t.goal, project: t.project, canEdit: t.setup.canEdit, cost: costs[i]) {
                    NightWayMenu(way: night.way(t), usual: night.usual, isOwn: t.way != nil) { night.setWay($0, for: t) }
                    Button("Run Only This One") { night.startNow(only: t.id) }.disabled(night.work != nil)
                    Button { night.move(t, -1) } label: { Image(systemName: "arrow.up") }.disabled(i == 0).help("Before")
                    Button { night.move(t, 1) } label: { Image(systemName: "arrow.down") }.disabled(i == q.count - 1).help("After")
                    Button { night.remove(t) } label: { Image(systemName: "trash") }.help("Take it out of the queue")
                }
            }
            HStack {
                Button { flows.shownGoalRun = nil; flows.panel = .goals } label: { Label("Write a Goal…", systemImage: "target") }
                if let s = night.searching {
                    ProgressView().controlSize(.small)
                    TimelineView(.periodic(from: .now, by: 1)) { _ in Text(verbatim: tr("Reading what is left to do in your projects…") + " " + FlowPane.time(s, nil)).foregroundStyle(.secondary) }
                    Button("Cancel") { night.cancelSearch() }
                } else {
                    Button { night.search() } label: { Label("Look for Long Tasks in My Projects", systemImage: "sparkle.magnifyingglass") }
                        .help("An agent reads the lists of things to do of your projects and proposes the long ones. Nothing starts: you choose.")
                }
            }
            if let s = night.searchNote { Text(verbatim: s).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }

    @ViewBuilder private var ideas: some View {
        let list = night.ideas.filter { !AppStore.shared.isHidden($0.project) }
        if !list.isEmpty {
            let past = flows.pastSteps
            VStack(alignment: .leading, spacing: sp(8)) {
                HStack {
                    head("Found in your projects", nil)
                    if list.count > 1 { Button("Add All to the Queue") { list.forEach(night.add) }.controlSize(.small) }
                }
                ForEach(list) { i in
                    card(i.option, goal: i.goal, project: i.project, canEdit: i.canEdit, cost: .of(night.setup(i.option, i.canEdit), past: past), why: i.why) {
                        Button("Add to the Queue") { night.add(i) }
                        Button("Discard") { night.discard(i) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var results: some View {
        let list = night.past.filter { !AppStore.shared.isHidden($0.project) }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: sp(8)) {
                head("Results", nil)
                ForEach(list) { result($0) }
            }
        }
    }

    private func result(_ t: NightTask) -> some View {
        let isOpen = open.contains(t.id)
        return VStack(alignment: .leading, spacing: sp(8)) {
            Button { if isOpen { open.remove(t.id) } else { open.insert(t.id) } } label: {
                HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.system(size: fs(10))).foregroundStyle(.secondary).frame(width: 12)
                    Image(systemName: t.state == .done ? "checkmark.circle.fill" : t.state == .failed ? "xmark.circle.fill" : "stop.circle.fill").foregroundStyle(t.state == .done ? .green : t.state == .failed ? .red : .secondary)
                    Text(verbatim: t.name).fontWeight(.semibold)
                    Text(verbatim: ProjectNames.shown(t.project) + (t.session == nil ? "" : t.way.map { " · " + $0.label } ?? "")).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(verbatim: [t.ended?.formatted(date: .abbreviated, time: .shortened), t.started == nil ? nil : FlowPane.time(t.started, t.ended), t.tokens.flatMap { $0 > 0 ? formatTokens($0) + " tokens" : nil }].compactMap { $0 }.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen {
                if t.shortened { Text("It ended with fewer rounds, because of the time or your limits.").foregroundStyle(.orange) }
                MarkdownView(blocks: parseMarkdown(t.result.isEmpty ? tr("It gave no result.") : t.result))
                HStack {
                    goTo(t)
                    if let r = t.run, flows.run(r) != nil { Button("See How It Was Done") { flows.show(r) } }
                    Button("Put It Back in the Queue") { night.putBack(t) }
                    Button("Delete") { night.remove(t) }
                }
                .controlSize(.small)
            }
        }
        .padding(sp(10)).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(0.04)))
    }

    // MARK: Pieces

    @ViewBuilder private func goTo(_ t: NightTask) -> some View {
        if let id = t.session {
            Button("Open Its Session") { flows.panel = nil; AppStore.shared.jump(to: id, cwd: t.project) }
        }
    }

    private func head(_ name: LocalizedStringKey, _ about: String?) -> some View {
        HStack(spacing: sp(8)) {
            Text(name).font(.system(size: fs(13), weight: .semibold))
            if let about { Text(verbatim: about).foregroundStyle(.secondary) }
        }
    }

    private func total(_ c: [GoalCost]) -> String { Self.cost(GoalCost(runs: c.map(\.runs).reduce(0, +), minutes: c.map(\.minutes).reduce(0, +), tokens: c.allSatisfy { $0.tokens != nil } ? c.compactMap(\.tokens).reduce(0, +) : nil)) }
    static func cost(_ c: GoalCost) -> String {
        ([tr("About \(spell(Double(c.minutes) * 60))"), tr("Up to \(c.runs) runs")] + (c.tokens.map { [tr("Up to about \(formatTokens($0)) tokens")] } ?? [])).joined(separator: " · ")
    }

    private func card<B: View>(_ o: GoalOption, goal: String, project: String, canEdit: Bool, cost: GoalCost, why: String = "", @ViewBuilder _ buttons: () -> B) -> some View {
        VStack(alignment: .leading, spacing: sp(6)) {
            HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
                Text(verbatim: o.name).font(.system(size: fs(13), weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Text(verbatim: ProjectNames.shown(project)).foregroundStyle(.secondary)
                if canEdit { Label("Changes files", systemImage: "pencil").foregroundStyle(.orange) }
            }
            Text(verbatim: goal).lineLimit(4).fixedSize(horizontal: false, vertical: true).help(goal)
            if !o.delivers.isEmpty { Text(verbatim: "→ " + o.delivers).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if !why.isEmpty { Text(verbatim: why).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            HStack { Text(verbatim: Self.cost(cost)).foregroundStyle(.secondary); Spacer(minLength: 0); buttons() }.controlSize(.small)
        }
        .padding(sp(12)).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: rad(10)).fill(Color.primary.opacity(0.04)))
    }
}
