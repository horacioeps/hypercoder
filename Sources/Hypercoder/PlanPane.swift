import SwiftUI

// «Plan»: the open tasks of a project in the order they can be done, as a tree or as a calendar. The order is written in
// the notes themselves (TaskTree.swift), so Faena and Obsidian show the same one.

/// A note with tasks, as Faena counts projects: three open tasks or more, plus the loose ones that belong to it.
struct PlanNote: Equatable, Identifiable {
    var id: String { path }
    let path: String
    let name: String
    let tasks: Int
}

enum PlanRules {
    static let atLeast = 3
    /// More than these don't fit in a question to an agent.
    static let most = 150

    static func isLoose(_ path: String) -> Bool { path.hasPrefix("Inbox/") || NoteRules.isDaily((path as NSString).lastPathComponent) }

    static func notes(_ tasks: [FaenaTask], given: String?) -> [PlanNote] {
        var n: [String: Int] = [:], loose: [String: Int] = [:]
        for t in tasks {
            if isLoose(t.path) { if let p = t.proj, !p.isEmpty { loose[p, default: 0] += 1 } } else { n[t.path, default: 0] += 1 }
        }
        return n.filter { $0.value >= atLeast || $0.key == given }
            .map { PlanNote(path: $0.key, name: TaskMatch.noteName($0.key), tasks: $0.value + (loose[$0.key] ?? 0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// In the order of the note; at the end, those of the daily notes and the inbox that belong to it.
    static func tasks(_ all: [FaenaTask], of note: String) -> [FaenaTask] {
        let loose = all.filter { $0.path != note && isLoose($0.path) }, byID = Dictionary(loose.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // A subtask goes with its parent.
        func root(_ t: FaenaTask) -> FaenaTask { var r = t, n = 0; while n < 20, let up = r.parent.flatMap({ byID[$0] }) { r = up; n += 1 }; return r }
        return all.filter { $0.path == note }.sorted { $0.line < $1.line } + loose.filter { root($0).proj == note }.sorted { ($0.path, $0.line) < ($1.path, $1.line) }
    }

    static func item(_ t: FaenaTask) -> TaskTree.Item {
        .init(id: t.id, uid: t.uid, waits: t.depends_on ?? [], parent: t.parent, start: [t.start, t.scheduled].compactMap { $0 }.min(), due: t.due)
    }

    /// The whole plan, for a session: by steps.
    static func text(_ name: String, note: String, tree: TaskTree, title: (String) -> String) -> String {
        var l = [tr("Plan of “\(name)” (Obsidian note: \(note)). Begin with what can be done now:")]
        let last = tree.step.values.max() ?? 0
        for s in 0...last {
            let ids = tree.order.filter { tree.step[$0] == s }
            guard !ids.isEmpty else { continue }
            l.append(s == 0 ? tr("Now:") : tr("Step \(s + 1):"))
            l += ids.map { id in
                let b = (tree.before[id] ?? []).map(title)
                return "- " + title(id) + (b.isEmpty ? "" : " (" + tr("after:") + " " + b.joined(separator: "; ") + ")")
            }
        }
        return l.joined(separator: "\n")
    }
}

@MainActor @Observable
final class PlanStore {
    static let shared = PlanStore()
    struct Proposal: Equatable { let note: String; var idea: TreeIdea; var off: Set<String> = []; var writesDates = false; let left: Int
        var links: [TreeIdea.Link] { idea.links.filter { !off.contains($0.id) } }
    }
    @ObservationIgnored private let defaults = UserDefaults.standard
    /// Note chosen for each project.
    private var chosen: [String: String] { didSet { defaults.set(chosen, forKey: "planNotes") } }
    var asCalendar: Bool { didSet { defaults.set(asCalendar, forKey: "planCalendar") } }
    var proposal: Proposal?
    private(set) var asking: (note: String, since: Date)?
    private(set) var message: String?
    private(set) var isSaving = false
    @ObservationIgnored private var process: Process?

    private init() {
        chosen = defaults.dictionary(forKey: "planNotes") as? [String: String] ?? [:]
        asCalendar = defaults.bool(forKey: "planCalendar")
    }

    /// The one you chose; if not, the project's own note.
    func note(for project: String) -> String? {
        if let n = chosen[normPath(project)] { return n }
        if case .note(let n, _, _) = ProjectNotes.shared.state(project) { return n }
        return nil
    }
    func choose(_ note: String, for project: String) { chosen[normPath(project)] = note; message = nil }

    // MARK: Changes

    func wait(_ t: FaenaTask, for other: FaenaTask) { save([ref(t).merging(["add": [ref(other)]]) { a, _ in a }]) }
    func stop(_ t: FaenaTask, waitingFor uid: String) { save([ref(t).merging(["remove": [uid]]) { a, _ in a }]) }

    func accept(_ items: [TaskTree.Item], tasks: [String: FaenaTask]) {
        guard let p = proposal else { return }
        var out: [String: [String: Any]] = [:]
        for l in p.links {
            guard let t = tasks[l.task], let b = tasks[l.before] else { continue }
            var d = out[t.id] ?? ref(t)
            d["add"] = (d["add"] as? [[String: Any]] ?? []) + [ref(b)]
            out[t.id] = d
        }
        if p.writesDates {
            for (id, when) in TreeIdea.dates(TreeIdea.applied(p.links, to: items), days: p.idea.days, today: FaenaRules.day(Date())) {
                guard let t = tasks[id] else { continue }
                var d = out[id] ?? ref(t)
                if let s = when.start { d["start"] = s }
                if let s = when.due { d["due"] = s }
                out[id] = d
            }
        }
        save(Array(out.values)) { self.proposal = nil }
    }

    private func ref(_ t: FaenaTask) -> [String: Any] { ["path": t.path, "line": t.line, "raw": t.raw] }

    private func save(_ items: [[String: Any]], then: @escaping () -> Void = {}) {
        guard !items.isEmpty, !isSaving else { return }
        isSaving = true; message = nil
        Task {
            do { try await FaenaStore.shared.plan(items); then() } catch { message = error.localizedDescription }
            isSaving = false
        }
    }

    // MARK: An agent's proposal

    func ask(_ note: String, name: String, tasks: [FaenaTask], tree: TaskTree) {
        guard asking == nil else { return }
        let some = Array(tasks.prefix(PlanRules.most)), now = Date()
        asking = (note, now); message = nil; proposal = nil
        let text = TreeIdea.prompt(some.map { t in
            (title: String(t.title.prefix(400)), notes: String((t.notes ?? "").prefix(400)),
             more: [t.start.map { "start \($0)" }, t.due.map { "due \($0)" }].compactMap { $0 }.joined(separator: ", "))
        }, project: name, today: FaenaRules.day(now), language: AppLanguage.isSpanish ? "Spanish" : "English")
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Hypercoder/plan")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        HeadlessAgent.run(FlowStep(name: "plan", agent: FlowStore.shared.swarm.coordinator), prompt: text, cwd: dir.path, claude: AppStore.shared.claudeProgram, started: { p in
            DispatchQueue.main.async { MainActor.assumeIsolated { if self.asking?.since == now { self.process = p } else { p.terminate() } } }
        }, done: { a in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard self.asking?.since == now else { return }
                self.asking = nil; self.process = nil
                guard a.error == nil else { self.message = a.error; return }
                guard let idea = TreeIdea.read(a.text, ids: some.map(\.id), tree: tree) else { self.message = tr("The answer could not be read. Try again."); return }
                if idea.links.isEmpty { self.message = tr("It found no task that has to wait for another one.") } else { self.proposal = Proposal(note: note, idea: idea, left: tasks.count - some.count) }
            } }
        })
    }
    func cancel() { process?.terminate(); process = nil; asking = nil }
}

struct PlanPane: View {
    let project: Project
    @Environment(AppStore.self) private var store
    @State private var picking = false
    @State private var query = ""
    /// Task whose «waits for» is being chosen.
    @State private var linking: String?
    private var plan: PlanStore { .shared }
    private var faena: FaenaStore { .shared }

    private func wide(_ v: CGFloat) -> CGFloat { v * CGFloat(store.panelScale) }

    var body: some View {
        @Bindable var p = plan
        let note = plan.note(for: project.path)
        VStack(spacing: 0) {
            CenterHeader(icon: "list.bullet.indent", title: "Plan") {
                Button { picking.toggle() } label: {
                    HStack(spacing: 4) { Text(verbatim: note.map(TaskMatch.noteName) ?? tr("Choose a note…")).lineLimit(1); Image(systemName: "chevron.up.chevron.down").font(.system(size: fs(9))) }.frame(maxWidth: wide(260))
                }
                .help("The note whose tasks are drawn").popover(isPresented: $picking, arrowEdge: .bottom) { picker(note) }
                Picker("", selection: $p.asCalendar) { Text("Tree").tag(false); Text("Calendar").tag(true) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Button { faena.refresh() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless).help("Read again")
            }
            Divider()
            if let e = faena.problem { said(e, .orange) }
            if !faena.loaded { if faena.problem == nil { ProgressView().controlSize(.small).padding(sp(30)) }; Spacer(minLength: 0) }
            else if let note { content(note) }
            else { said(tr("Choose the note with the tasks of this project, with the button above."), .secondary); Spacer(minLength: 0) }
        }
        .background(readingSurface)
        .onAppear { faena.refresh() }
    }

    private func said(_ t: String, _ c: Color) -> some View {
        Text(verbatim: t).font(.system(size: fs(12))).foregroundStyle(c).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(sp(16))
    }

    private func picker(_ note: String?) -> some View {
        let words = TaskMatch.words(query), list = PlanRules.notes(faena.tasks, given: note).filter { n in words.allSatisfy { TaskMatch.plain(n.path).contains($0) } }
        return VStack(spacing: sp(6)) {
            TextField("Search for a note", text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(list) { n in
                        Button { plan.choose(n.path, for: project.path); picking = false; query = "" } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: n.name).font(.system(size: fs(12.5))).lineLimit(1)
                                    Text(verbatim: (n.path as NSString).deletingLastPathComponent).font(.system(size: fs(10.5))).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: sp(8))
                                Text(verbatim: "\(n.tasks)").font(.system(size: fs(11)).monospacedDigit()).foregroundStyle(.secondary)
                                Image(systemName: "checkmark").opacity(n.path == note ? 1 : 0)
                            }
                            .padding(.vertical, sp(4)).padding(.horizontal, sp(6)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(sp(10)).frame(width: wide(380), height: 420)
    }

    // MARK: The plan

    private struct Shown {
        let note: String, name: String, today: String
        /// The project's own.
        let mine: [FaenaTask]
        /// Also those of other notes that hold them.
        let tasks: [String: FaenaTask]
        /// As they are written, and with the proposal you are looking at.
        let items: [TaskTree.Item], seen: [TaskTree.Item]
        let now: TaskTree, tree: TaskTree
        let proposal: PlanStore.Proposal?
        func title(_ id: String) -> String { tasks[id]?.title ?? "" }
    }

    private func shown(_ note: String) -> Shown {
        let all = faena.tasks, mine = PlanRules.tasks(all, of: note), allItems = all.map(PlanRules.item)
        let items = TaskTree.gather(mine.map(PlanRules.item), among: allItems)
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let p = plan.proposal?.note == note ? plan.proposal : nil
        let seen = p.map { TreeIdea.applied($0.links, to: items) } ?? items
        return Shown(note: note, name: TaskMatch.noteName(note), today: FaenaRules.day(Date()), mine: mine, tasks: byID, items: items, seen: seen, now: TaskTree(items), tree: TaskTree(seen), proposal: p)
    }

    @ViewBuilder private func content(_ note: String) -> some View {
        let s = shown(note)
        if s.mine.isEmpty { said(tr("This note has no open tasks."), .secondary); Spacer(minLength: 0) } else {
            ScrollView {
                VStack(alignment: .leading, spacing: sp(16)) {
                    top(s)
                    if let p = s.proposal { proposal(s, p) }
                    if plan.asCalendar { PlanCalendar(tree: s.tree, items: s.seen, days: s.proposal?.idea.days ?? [:], today: s.today, title: s.title) } else { tree(s) }
                }
                .font(.system(size: fs(12.5))).padding(sp(16)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func top(_ s: Shown) -> some View {
        let waiting = s.mine.filter { s.now.before[$0.id] != nil }.count
        return VStack(alignment: .leading, spacing: sp(8)) {
            Text(waiting == 0 ? tr("\(s.mine.count) open tasks. None waits for another one yet.") : tr("\(s.mine.count) open tasks: \(s.mine.count - waiting) can be done now, \(waiting) waiting for others."))
                .foregroundStyle(.secondary)
            HStack(spacing: sp(10)) {
                if let a = plan.asking {
                    ProgressView().controlSize(.small)
                    TimelineView(.periodic(from: .now, by: 1)) { _ in Text(verbatim: tr("Looking for what goes before what…") + " " + FlowPane.time(a.since, nil)).foregroundStyle(.secondary) }
                    Button("Cancel") { plan.cancel() }
                } else {
                    Button { plan.ask(s.note, name: s.name, tasks: s.mine, tree: s.now) } label: { Label("Suggest the Order", systemImage: "sparkles") }
                        .disabled(s.mine.count < 2).help("An agent reads these tasks and proposes which ones wait for others, and how long each takes. Nothing is written until you accept.")
                }
                Button { open(text: PlanRules.text(s.name, note: s.note, tree: s.now, title: s.title), task: nil) } label: { Label("Session with the Whole Plan", systemImage: "terminal") }
                    .help("Opens a Claude session in this project with the plan written, not sent")
                Button { ProjectNotes.shared.open(s.note) } label: { Label("Open the Note", systemImage: "doc.text") }
                if plan.isSaving { ProgressView().controlSize(.small) }
            }
            if let m = plan.message { Text(verbatim: m).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func open(text: String, task: FaenaTask?) { store.start(text: text, task: task, in: project.path) }

    // MARK: Proposal

    private func proposal(_ s: Shown, _ p: PlanStore.Proposal) -> some View {
        VStack(alignment: .leading, spacing: sp(10)) {
            Text("Proposed order").font(.system(size: fs(13.5), weight: .semibold))
            Text("Take off what you don't agree with. The drawing below already shows it, with the new links in blue.").foregroundStyle(.secondary)
            ForEach(p.idea.links) { l in
                Toggle(isOn: Binding(get: { !p.off.contains(l.id) }, set: { on in if on { plan.proposal?.off.remove(l.id) } else { plan.proposal?.off.insert(l.id) } })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: s.title(l.task)).fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: tr("after:") + " " + s.title(l.before)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if !l.why.isEmpty { Text(verbatim: l.why).font(.system(size: fs(11.5)).italic()).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    }
                }
                .toggleStyle(.checkbox)
            }
            if p.left > 0 { Text("\(p.left) tasks were not looked at: there are too many for one question.").foregroundStyle(.orange) }
            Divider()
            Toggle(isOn: Binding(get: { p.writesDates }, set: { plan.proposal?.writesDates = $0 })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Write the dates too")
                    Text("The start and due dates of the calendar, only where there is none. In Faena, a task that starts later is out of sight until that day.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.checkbox)
            HStack {
                Button("Write It in the Notes") { plan.accept(s.items, tasks: s.tasks) }.buttonStyle(.borderedProminent).disabled(p.links.isEmpty || plan.isSaving)
                Button("Discard") { plan.proposal = nil }
            }
        }
        .padding(sp(12)).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: rad(10)).fill(Color.accentColor.opacity(0.07)))
    }

    // MARK: Tree

    private func tree(_ s: Shown) -> some View {
        VStack(alignment: .leading, spacing: sp(2)) {
            ForEach(s.tree.rows) { r in row(s, r) }
            if !s.tree.loose.isEmpty {
                Text(s.tree.rows.isEmpty ? "Tasks" : "Without links").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary).padding(.top, s.tree.rows.isEmpty ? 0 : sp(14))
                ForEach(s.tree.loose, id: \.self) { row(s, .init(id: $0, depth: 0, kind: .first)) }
            }
        }
    }

    private func isNew(_ s: Shown, _ id: String) -> Bool { s.proposal?.links.contains { $0.task == id } == true }

    @ViewBuilder private func row(_ s: Shown, _ r: TaskTree.Row) -> some View {
        if let t = s.tasks[r.id] {
            let waits = s.tree.before[r.id] != nil, new = isNew(s, r.id)
            HStack(alignment: .firstTextBaseline, spacing: sp(7)) {
                if r.depth > 0 {
                    Image(systemName: r.kind == .part ? "circle.fill" : "arrow.turn.down.right").font(.system(size: fs(r.kind == .part ? 4 : 10))).foregroundStyle(new ? Color.accentColor : .secondary)
                        .frame(width: wide(14)).help(r.kind == .part ? "Part of the one above" : "Comes after the one it hangs from")
                }
                Image(systemName: waits ? "hourglass" : "circle").font(.system(size: fs(11))).foregroundStyle(waits ? .secondary : Color.green).frame(width: wide(14))
                    .help(waits ? "It waits for another one" : "It can be done now")
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: t.title).foregroundStyle(waits ? .secondary : .primary).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    if !r.also.isEmpty { Text(verbatim: tr("Also after:") + " " + r.also.map(s.title).joined(separator: " · ")).font(.system(size: fs(11))).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                    if t.path != s.note { Text(verbatim: TaskMatch.noteName(t.path)).font(.system(size: fs(11))).foregroundStyle(.tertiary) }
                }
                Spacer(minLength: sp(8))
                if let d = t.due { Text(verbatim: d).font(.system(size: fs(11)).monospacedDigit()).foregroundStyle(d < s.today ? .red : .secondary) }
                Menu { menu(s, t) } label: { Image(systemName: "ellipsis.circle").font(.system(size: fs(12))) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundStyle(.secondary).help("What it waits for, or a session with it")
                    .popover(isPresented: Binding(get: { linking == t.id }, set: { if !$0 { linking = nil } }), arrowEdge: .leading) { others(s, t) }
            }
            .padding(.vertical, sp(4)).padding(.leading, CGFloat(r.depth) * wide(22))
            .contextMenu { menu(s, t) }
        }
    }

    @ViewBuilder private func menu(_ s: Shown, _ t: FaenaTask) -> some View {
        Button("Start a Session with It") { open(text: TaskSource.task(t).prompt, task: t) }
        Divider()
        Button("It Waits For…") { query = ""; linking = t.id }.disabled(s.proposal != nil)
        if let b = s.now.before[t.id] {
            Menu("It No Longer Waits For") {
                ForEach(b, id: \.self) { id in if let o = s.tasks[id], let uid = o.uid { Button { plan.stop(t, waitingFor: uid) } label: { Text(verbatim: String(o.title.prefix(80))) } } }
            }
            .disabled(s.proposal != nil)
        }
        Divider()
        Button("Open the Note") { ProjectNotes.shared.open(t.path) }
    }

    private func others(_ s: Shown, _ t: FaenaTask) -> some View {
        let words = TaskMatch.words(query)
        let list = s.mine.filter { o in
            o.id != t.id && s.now.before[t.id]?.contains(o.id) != true && !s.now.makesLoop(t.id, waitingFor: o.id) && { let p = TaskMatch.plain(o.title); return words.allSatisfy { p.contains($0) } }()
        }
        return VStack(alignment: .leading, spacing: sp(6)) {
            Text("It waits for:").font(.system(size: fs(12), weight: .semibold))
            TextField("Search for a task", text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(list) { o in
                        Button { plan.wait(t, for: o); linking = nil } label: {
                            Text(verbatim: o.title).font(.system(size: fs(12))).lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, sp(4)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(sp(10)).frame(width: wide(380), height: 320)
    }
}

/// One line for each task, with the days it takes.
struct PlanCalendar: View {
    let tree: TaskTree
    let items: [TaskTree.Item]
    let days: [String: Int]
    let today: String
    let title: (String) -> String
    /// Beyond this, the bars are cut.
    private let most = 180

    var body: some View {
        let dated = Set(items.filter { $0.start != nil || $0.due != nil }.map(\.id)), loose = Set(tree.loose)
        let bars = tree.bars(items, days: days, today: today).filter { !loose.contains($0.id) || dated.contains($0.id) }
        let span = min(most, max(14, (bars.map(\.to).max() ?? 0) + 2)), scale = CGFloat(AppStore.shared.panelScale)
        VStack(alignment: .leading, spacing: sp(10)) {
            if bars.isEmpty { Text("Nothing to draw yet: link some tasks, or give them dates.").foregroundStyle(.secondary) } else {
                HStack(alignment: .top, spacing: sp(10)) {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 24)
                        ForEach(bars) { b in
                            Text(verbatim: title(b.id)).lineLimit(1).truncationMode(.tail).frame(width: 250 * scale, height: 26 * scale, alignment: .leading).help(Text(verbatim: title(b.id)))
                        }
                    }
                    GeometryReader { g in
                        let w = g.size.width / CGFloat(span)
                        ZStack(alignment: .topLeading) {
                            ForEach(marks(span), id: \.self) { n in
                                Rectangle().fill(Color.primary.opacity(n == 0 ? 0.35 : 0.1)).frame(width: 1).offset(x: CGFloat(n) * w)
                                Text(verbatim: name(n)).font(.system(size: fs(10.5))).foregroundStyle(.secondary).fixedSize().offset(x: CGFloat(n) * w + 4, y: 3)
                            }
                            ForEach(Array(bars.enumerated()), id: \.element.id) { i, b in
                                let from = min(b.from, span - 1), to = min(b.to, span - 1), color: Color = b.isLate ? .red : .accentColor
                                RoundedRectangle(cornerRadius: 4).fill(color.opacity(b.isGuess ? 0.35 : 0.85))
                                    .frame(width: max(5, CGFloat(to - from + 1) * w - 2), height: 26 * scale - 9)
                                    .offset(x: CGFloat(from) * w + 1, y: 24 + CGFloat(i) * 26 * scale + 4.5)
                                    .help(Text(verbatim: title(b.id) + "\n" + name(b.from) + (b.to > b.from ? " – " + name(b.to) : "") + (b.isLate ? "\n" + tr("Its due date comes before it can be done.") : "")))
                            }
                        }
                    }
                    .frame(height: 24 + CGFloat(bars.count) * 26 * scale)
                }
                Text("Strong: it has a due date. Pale: the length is a guess. Red: its due date comes before it can be done.").font(.system(size: fs(11))).foregroundStyle(.secondary)
            }
            let hidden = tree.loose.count - loose.intersection(dated).count
            if hidden > 0 { Text("\(hidden) tasks without links or dates are not drawn here.").font(.system(size: fs(11))).foregroundStyle(.secondary) }
        }
    }

    /// A line every few days, so that the names fit.
    private func marks(_ span: Int) -> [Int] { Array(stride(from: 0, to: span, by: span <= 21 ? 3 : span <= 60 ? 7 : span <= 120 ? 14 : 28)) }
    private func name(_ n: Int) -> String {
        guard n > 0, let d = TaskTree.date(TaskTree.day(n, from: today)) else { return tr("Today") }
        var f = Date.FormatStyle(date: .omitted, time: .omitted).day().month(.abbreviated); f.timeZone = TimeZone(identifier: "UTC")!
        return d.formatted(f)
    }
}
