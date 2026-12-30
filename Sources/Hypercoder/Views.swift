import SwiftUI
import AppKit

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(spacing: sp(0)) {
            TabBar()
            Divider()
            RestartBar()
            if let p = store.currentProject {
                ProjectView(project: p).id(p.path)
            } else {
                if let at = store.manualAt { ManualPane(at: at) } else if FlowStore.shared.panel == .changelog { ChangelogView() } else { EmptyProjects() }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .overlay(alignment: .top) {
            if store.showPicker {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.15).ignoresSafeArea()
                        .onTapGesture { store.showPicker = false }
                    GeometryReader { g in
                        ProjectPicker(space: g.size).padding(.top, 44).frame(maxWidth: .infinity)
                    }
                }
            }
            if let t = store.snoozeTarget {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.15).ignoresSafeArea()
                        .onTapGesture { store.closeSnoozePanel() }
                    SnoozePanel(target: t).padding(.top, 70)
                }
            }
            if ProjectCreator.shared.isShown {
                ZStack(alignment: .top) {
                    // A click outside doesn't close it: what you have written would seem lost.
                    Color.black.opacity(0.15).ignoresSafeArea()
                    NewProjectPanel().padding(.top, 60)
                }
            }
            if ReviewStore.shared.isShown {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.15).ignoresSafeArea()
                        .onTapGesture { ReviewStore.shared.isShown = false }
                    ReviewPanel().padding(.top, 60)
                }
            }
            if store.showTasks {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.15).ignoresSafeArea()
                        .onTapGesture { store.showTasks = false }
                    TaskPicker().padding(.top, 44)
                }
            }
        }
    }
}

// MARK: - Project tabs

struct TabBar: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(spacing: sp(0)) {
            if store.showsTabs {
                TabsLayout(spacing: 3) {
                    ForEach(store.shownProjects) { p in
                        ProjectTab(project: p).layoutValue(key: KeepsWidth.self, value: p.path == store.currentPath)
                    }
                }
                .padding(.horizontal, sp(4))
                .layoutPriority(1)
                .onHover { store.pointingAtProjects = $0 }
                .onDisappear { store.pointingAtProjects = false }
                HStack(spacing: sp(2)) {
                    Button { store.addProjectViaPanel() } label: {
                        Image(systemName: "plus").font(.system(size: fs(11), weight: .medium)).frame(width: 22, height: 20)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Add project (⌘O)").explains("add-project")
                    Hint("⌘O").padding(.trailing, sp(6))
                    if (2...4).contains(store.shownProjects.count) { // with more, the room is for their names
                        Hint("⌘W ⇧⌘W · ⌘1…9").help("Next / previous project · go to one")
                    }
                }
                .fixedSize()
            }
            FlowButtons().padding(.leading, sp(8)).frame(maxWidth: .infinity, alignment: .leading).layoutPriority(-1)
            Spacer(minLength: 12)
            HStack(spacing: 0) { controls }.fixedSize()
        }
        .padding(.leading, 76)
        .frame(height: 30)
        .background(WindowDragArea())
        .background(.bar)
    }

    @ViewBuilder private var controls: some View {
        if store.showsTabs, store.showMemory, store.memory.app > 0 { // otherwise it heads the project list
            MemoryButton().padding(.trailing, sp(12))
        }
        WorkModeButton().padding(.trailing, sp(12))
        StyleMenu().padding(.trailing, 12)
        Button { store.showHints.toggle() } label: {
            HStack(spacing: sp(3)) {
                Image(systemName: "keyboard").font(.system(size: fs(11)))
                Text("⌃⌘K").font(.system(size: fs(10), weight: .medium, design: .rounded))
            }
            .foregroundStyle(store.showHints ? Color.primary : Color.secondary)
        }
        .buttonStyle(.plain)
        .help(store.showHints ? "Hide the shortcuts next to the buttons (⌃⌘K)" : "Show the shortcuts next to the buttons (⌃⌘K)").explains("hints")
        .padding(.trailing, sp(12))
        ZoomButtons().explains("text-size").padding(.trailing, sp(4))
        Hint("⌘− ⌘+").padding(.trailing, sp(10)).help("Chat and terminal text")
        PanelButtons().explains("panels").padding(.trailing, sp(10))
    }
}

/// Hides or shows the personal projects. It doesn't say on screen that something is hidden.
struct WorkModeButton: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Button { store.toggleHidingPersonal() } label: {
            Image(systemName: store.hidingPersonal ? "briefcase" : "eye").font(.system(size: fs(11)))
                .foregroundStyle(.secondary).frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(store.hidingPersonal ? "Work view (⌃⌘H)" : "Hide personal projects (⌃⌘H)").explains("work-view")
        .accessibilityLabel(Text("Work view (⌃⌘H)"))
    }
}

/// Total memory; a click shows what each project uses.
struct MemoryButton: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        @Bindable var s = store
        Button { store.showMemoryList.toggle() } label: {
            HStack(spacing: sp(4)) {
                Image(systemName: "memorychip").font(.system(size: fs(10)))
                Text(formatMemory(store.shownMemory)).font(.system(size: fs(11)).monospacedDigit())
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Total memory: Hypercoder (\(formatMemory(store.memory.app))) + the sessions of the open projects").explains("memory")
        .popover(isPresented: $s.showMemoryList, arrowEdge: .bottom) { MemoryList() }
    }
}

/// Every open project with the memory of its sessions, the largest first.
struct MemoryList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let parts = MemoryPart.list(store.memory, projects: store.shownProjects.map(\.path), live: store.live)
        ViewThatFits(in: .vertical) {
            content(parts)
            ScrollView { content(parts) }
        }
        .frame(width: 380 * max(1, CGFloat(store.panelScale) * 0.85))
        .frame(maxHeight: 620)
        .background(PanelBackground())
    }

    private func content(_ parts: [MemoryPart]) -> some View {
        VStack(alignment: .leading, spacing: sp(8)) {
            row(tr("Total memory"), store.shownMemory, size: 13, weight: .semibold)
            Divider()
            ForEach(parts) { p in
                if let path = p.project {
                    Button { store.showMemoryList = false; store.select(project: path, via: "memory-list") } label: {
                        VStack(alignment: .leading, spacing: sp(3)) {
                            row(ProjectNames.shown(path), p.bytes, size: 13, weight: .medium)
                            if p.bytes > 0 { bar(p.bytes, of: parts.first?.bytes ?? 0) }
                            ForEach(p.sessions, id: \.info.pid) { s in
                                HStack(spacing: sp(4)) {
                                    row(store.title(of: s.info), s.bytes, size: 11, weight: .regular, agent: s.info.agent)
                                }
                                .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Go to this project")
                } else {
                    VStack(alignment: .leading, spacing: sp(3)) {
                        row(tr("Hypercoder (the app)"), p.bytes, size: 13, weight: .medium)
                        bar(p.bytes, of: parts.first?.bytes ?? 0)
                    }
                }
            }
        }
        .padding(sp(16))
    }

    private func bar(_ bytes: UInt64, of most: UInt64) -> some View {
        GeometryReader { g in
            Capsule().fill(Color.accentColor.opacity(0.7))
                .frame(width: max(2, g.size.width * CGFloat(bytes) / CGFloat(max(most, 1))))
        }
        .frame(height: 3)
    }

    private func row(_ name: String, _ bytes: UInt64, size: CGFloat, weight: Font.Weight, agent: AgentKind = .claude) -> some View {
        HStack(spacing: sp(6)) {
            Text(verbatim: name).font(.system(size: fs(size), weight: weight)).lineLimit(1)
            if agent != .claude { AgentTag(kind: agent) }
            Spacer(minLength: sp(12))
            Text(verbatim: bytes == 0 ? "—" : formatMemory(bytes)).font(.system(size: fs(size)).monospacedDigit()).fixedSize()
        }
    }
}

/// Marks the tab that shows its whole name even when the others have to shrink.
private struct KeepsWidth: LayoutValueKey { static let defaultValue = false }

/// Every project in sight: when they don't fit, the longest names are shortened first, all to the same width.
struct TabsLayout: Layout {
    var spacing: CGFloat = 3
    static let narrowest: CGFloat = 34

    /// Widths that add up to `total`, shortening only the ones above a common limit.
    static func widths(ideal: [CGFloat], keep: Int?, total: CGFloat) -> [CGFloat] {
        guard ideal.reduce(0, +) > total else { return ideal }
        let kept = keep.map { ideal[$0] } ?? 0
        var rest = max(0, total - kept)
        var limit: CGFloat = 0
        let others = ideal.indices.filter { $0 != keep }.sorted { ideal[$0] < ideal[$1] }
        for (n, i) in others.enumerated() {
            limit = rest / CGFloat(others.count - n)
            if ideal[i] > limit { break }
            rest -= ideal[i]
        }
        limit = max(limit, narrowest)
        return ideal.indices.map { $0 == keep ? ideal[$0] : min(ideal[$0], limit) }
    }

    private func widths(_ subviews: Subviews, _ width: CGFloat?) -> [CGFloat] {
        let gaps = spacing * CGFloat(max(0, subviews.count - 1))
        return Self.widths(ideal: subviews.map { $0.sizeThatFits(.unspecified).width }, keep: subviews.firstIndex { $0[KeepsWidth.self] },
                           total: (width ?? .infinity) - gaps)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = widths(subviews, proposal.width)
        return CGSize(width: w.reduce(0, +) + spacing * CGFloat(max(0, w.count - 1)),
                      height: subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        // Half a point of slack: the width comes back rounded.
        for (v, w) in zip(subviews, widths(subviews, bounds.width + 0.5)) {
            v.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: w, height: nil))
            x += w + spacing
        }
    }
}

/// "New version" notice, across the window under the projects: restarts now, or waits for the sessions that are busy.
struct RestartBar: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if store.updateAvailable || store.restartPending {
            HStack(spacing: sp(12)) {
                Image(systemName: store.restartPending ? "hourglass" : "arrow.down.circle.fill").font(.system(size: fs(13)))
                    .foregroundStyle(Color.accentColor)
                Text(store.restartPending ? "Hypercoder will restart when your sessions finish" : "A new version of Hypercoder is ready")
                    .font(.system(size: fs(12), weight: .medium)).lineLimit(1)
                Button { store.requestRestart() } label: {
                    Text(store.restartPending ? "Cancel" : "Restart").font(.system(size: fs(12), weight: .semibold))
                        .foregroundStyle(store.restartPending ? Color.primary : Color.white)
                        .padding(.horizontal, sp(12)).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: rad(5)).fill(store.restartPending ? Color.primary.opacity(0.10) : Color.accentColor))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(store.restartPending ? "Waiting until no session would lose anything; click to cancel" : "Restarts Hypercoder and reopens your sessions").explains("restart")
            }
            .padding(.vertical, sp(6)).padding(.horizontal, sp(12))
            .frame(maxWidth: .infinity)
            .background(Color.accentColor.opacity(0.14))
            Divider()
        }
    }
}

struct ProjectTab: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let project: Project
    @State private var hover = false

    var body: some View {
        let selected = store.currentPath == project.path
        let activity = store.activity(of: project.path)
        let waiting = activity.waiting > 0, working = activity.working
        HStack(spacing: sp(5)) {
            if waiting || working {
                Circle().fill(waiting ? Color.orange : Color.green).frame(width: 6, height: 6)
            }
            Text(project.name)
                .font(.system(size: fs(selected ? 14 : 12), weight: selected ? .bold : .regular))
                .lineLimit(1).truncationMode(.tail)
        }
        .padding(.horizontal, sp(8))
        .frame(maxWidth: .infinity).frame(height: 22)
        .overlay(alignment: .trailing) {
            // Over the name, only while the mouse is there, so it takes no room.
            if hover {
                Button { store.close(project: project) } label: {
                    Image(systemName: "xmark").font(.system(size: fs(8), weight: .bold))
                        .frame(width: 18, height: 18)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .windowBackgroundColor)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Close Project")
                .padding(.trailing, 2)
            }
        }
        .background(RoundedRectangle(cornerRadius: rad(5)).fill(tabFill(selected: selected, dark: scheme == .dark)))
        .overlay {
            // Hairline so the whitest (or blackest) tabs still read as tabs against the bar.
            if store.tintTabs && !selected {
                RoundedRectangle(cornerRadius: rad(5)).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { store.select(project: project.path, via: "click") }
        .onHover { hover = $0 }
        .help(project.path)
        .contextMenu { ProjectActions(project: project) }
    }
}

/// Opens a folder in the Finder: in a new tab of its window, or in a window if there is none. If it was already
/// open, that tab comes to the front. All of it is the Finder's doing («Open folders in tabs» in its settings).
@MainActor func openInFinder(_ path: String) {
    if !NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true)) { NSSound.beep() }
}

/// Context menu of a project, in its tab and in the list.
struct ProjectActions: View {
    @Environment(AppStore.self) private var store
    let project: Project
    var body: some View {
        Button("Open in Finder") { openInFinder(project.path) }
        if case .note(let n, _, _) = ProjectNotes.shared.state(project.path) { Button("Open its Note in Obsidian") { ProjectNotes.shared.open(n) } }
        Picker("Project type", selection: Binding(get: { store.kind(of: project.path) }, set: { if let k = $0 { store.setKind(k, of: project.path) } })) {
            ForEach(ProjectKind.allCases, id: \.self) { Text(verbatim: $0.label).tag(ProjectKind?.some($0)) }
        }
        Button("Make It a Helper…") { FlowStore.shared.panel = .helpers; HelperStore.shared.new(project: project.path) }
        Button("Change the name shown…") { ProjectNames.ask(project) }
        Button("Close Project") { store.close(project: project) }
    }
}

/// A shortcut that gives up its place when the panel is narrow, instead of the title next to it.
struct IfItFits<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            content.fixedSize()
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

/// Open projects, one under another, over the sessions of the selected one.
struct ProjectList: View {
    @Environment(AppStore.self) private var store
    let panelHeight: CGFloat

    private var addButton: some View {
        Button { store.addProjectViaPanel() } label: {
            Label("Add", systemImage: "plus").font(.system(size: fs(12))).lineLimit(1).contentShape(Rectangle())
        }
        .buttonStyle(.borderless).fixedSize()
        .help("Add project (⌘O)").explains("add-project")
    }

    /// What the rows take; names on two lines make some taller.
    @State private var content: CGFloat = 0

    /// Height of the list: what its rows need up to 40 % of the panel, or what you left by dragging (between one row and 70 %).
    static func height(content: CGFloat, row: CGFloat, dragged: CGFloat, panel: CGFloat) -> CGFloat {
        dragged > 0 ? max(row, min(dragged, panel * 0.7)) : max(row, min(content, panel * 0.4))
    }

    var body: some View {
        let row = fs(14) + sp(14)
        let height = Self.height(content: content > 0 ? content : CGFloat(store.shownProjects.count) * row, row: row, dragged: store.projectsHeight, panel: panelHeight)
        VStack(spacing: 0) {
            HStack(spacing: sp(6)) {
                Text("Projects").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary).fixedSize().explains("projects")
                IfItFits { Hint("⌘W ⇧⌘W") }.help("Next / previous project (⌘1…⌘9: go to one)").explains("projects")
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) { addButton; addButton.labelStyle(.iconOnly) }
                    .layoutPriority(1)
                IfItFits { Hint("⌘O") }
                if store.showMemory, store.memory.app > 0 {
                    MemoryButton().fixedSize().padding(.leading, sp(6)) // over the column it adds up
                }
            }
            .frame(height: PanelRows.title)
            .padding(.horizontal, sp(12)).padding(.top, PanelRows.top).padding(.bottom, sp(4))
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(store.shownProjects) { ProjectRow(project: $0, height: row).id($0.path) }
                    }
                    .background(GeometryReader { g in
                        Color.clear.onAppear { content = g.size.height }.onChange(of: g.size.height) { _, h in content = h }
                    })
                    .padding(.horizontal, sp(8))
                }
                .scrollBounceBehavior(.basedOnSize)
                .onAppear { reader.scrollTo(store.currentPath) }
                .onHover { store.pointingAtProjects = $0 }
                .onDisappear { store.pointingAtProjects = false }
            }
            .frame(height: height)
            PanelDivider(horizontal: true) { store.projectsHeight = Self.height(content: row, row: row, dragged: max(1, height + $0), panel: panelHeight) }
                .padding(.top, sp(6))
                .onTapGesture(count: 2) { store.projectsHeight = 0 }
                .help("Drag to change the height; double-click: just what your projects need")
        }
    }
}

struct ProjectRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let project: Project
    /// With its name on one line.
    let height: CGFloat
    @State private var hover = false

    var body: some View {
        let selected = store.currentPath == project.path
        let activity = store.activity(of: project.path)
        HStack(spacing: sp(7)) {
            Circle().fill(activity.waiting > 0 ? Color.orange : activity.working ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 8, height: 8)
                .overlay { if selected { Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1) } } // may match the project's color
            Text(project.name).font(.system(size: fs(selected ? 14 : 13), weight: selected ? .bold : .regular))
                .lineLimit(store.wrapLines ? 2 : 1).truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true).padding(.vertical, sp(3))
            if ProjectNotes.shared.needsNote(project.path) {
                Image(systemName: "doc.text").font(.system(size: fs(10), weight: .semibold)).foregroundStyle(.red)
                    .help("Without an Obsidian note, or with fewer than 2 open tasks in it").explains("project-note")
            }
            Spacer(minLength: 0)
            // Both take their room all the time, or a name could change its lines under the mouse.
            ZStack(alignment: .trailing) {
                HStack(spacing: sp(7)) {
                    Button { openInFinder(project.path) } label: {
                        Image(systemName: "folder").font(.system(size: fs(11))).frame(width: 20, height: 18).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Open its folder in the Finder")
                    Button { store.close(project: project) } label: {
                        Image(systemName: "xmark").font(.system(size: fs(9), weight: .bold)).frame(width: 18, height: 18).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Close Project")
                }
                .opacity(hover ? 1 : 0).allowsHitTesting(hover).accessibilityHidden(!hover)
                HStack(spacing: sp(7)) {
                    if activity.waiting > 0 {
                        Text(verbatim: "\(activity.waiting)").font(.system(size: fs(11), weight: .semibold).monospacedDigit())
                            .foregroundStyle(.orange).fixedSize().help("Sessions waiting for you")
                    }
                    if store.showMemory, let bytes = store.memory.perProject[project.path], bytes > 0 {
                        Text(formatMemory(bytes)).font(.system(size: fs(11)).monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                            .help("\(store.memory.sessionsPerProject[project.path] ?? 0) sessions open in this project (here, in Cursor or in the terminal)")
                    }
                }
                .opacity(hover ? 0 : 1).allowsHitTesting(!hover)
            }
        }
        .padding(.horizontal, sp(6))
        .frame(maxWidth: .infinity, minHeight: height)
        .background(RoundedRectangle(cornerRadius: rad(6)).fill(fill(selected)))
        .contentShape(Rectangle())
        .onTapGesture { store.select(project: project.path, via: "click") }
        .onHover { hover = $0 }
        .help(project.path)
        .contextMenu { ProjectActions(project: project) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func fill(_ selected: Bool) -> Color {
        if selected { return store.tintTabs ? store.tint(for: project).opacity(scheme == .dark ? 0.55 : 0.40) : Color.primary.opacity(0.10) }
        if ProjectNotes.shared.needsNote(project.path) { return Color.red.opacity(hover ? 0.14 : 0.08) }
        return hover ? Color.primary.opacity(0.06) : .clear
    }
}

extension ProjectTab {
    /// Only the selected project shows its own color (see AppStore.assignTabColors); the rest go from
    /// white to grey (from black to grey in dark mode), by position, so neighbours never match.
    /// Without tints, the old neutral fills.
    func tabFill(selected: Bool, dark: Bool) -> Color {
        guard store.tintTabs else {
            return selected ? Color.primary.opacity(0.10) : (hover ? Color.primary.opacity(0.05) : .clear)
        }
        if selected { return store.tint(for: project).opacity(dark ? 0.55 : 0.40) }
        let shades = dark ? [0.03, 0.28, 0.12, 0.36, 0.20] : [1.0, 0.84, 0.94, 0.78, 0.89]
        let i = store.projects.firstIndex { $0.path == project.path } ?? 0
        return Color(white: shades[i % shades.count] + (hover ? (dark ? 0.07 : -0.05) : 0))
    }
}

struct EmptyProjects: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(spacing: sp(12)) {
            Text("Add a project folder").font(.system(size: fs(15)))
            Text("Each project shows its Claude Code sessions on the left.")
                .foregroundStyle(.secondary)
            Button("Add Project…") { store.addProjectViaPanel() }
                .keyboardShortcut(.defaultAction)
            Button("New Project…") { ProjectCreator.shared.open() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Project: sessions on the left, session on the right

struct ProjectView: View {
    @Environment(AppStore.self) private var store
    @Environment(FlowStore.self) private var flows
    let project: Project
    var body: some View {
        GeometryReader { g in
            let (lw, rw) = widths(total: g.size.width)
            HStack(spacing: 0) {
                if store.showLeftPanel {
                    VStack(spacing: 0) {
                        if !store.projectsInBar { ProjectList(panelHeight: g.size.height) }
                        SessionList(project: project)
                    }
                        .frame(width: lw)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    PanelDivider { d in store.freePanels(left: lw, right: rw); store.leftWidth = min(520, max(180, lw + d)) }
                }
                Group {
                    if let at = store.manualAt { ManualPane(at: at) } else if let panel = flows.panel { CenterPane(panel: panel, project: project) } else if store.showThreads { ThreadsPane(project: project) } else { SessionDetail(project: project) }
                }
                    .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                if store.showRightPanel {
                    PanelDivider { d in store.freePanels(left: lw, right: rw); store.rightWidth = min(560, max(220, rw - d)) }
                    RightPanel(project: project)
                        .frame(width: rw)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .animation(store.style.movimiento ? .easeInOut(duration: 0.2) : nil, value: store.showLeftPanel)
        .animation(store.style.movimiento ? .easeInOut(duration: 0.2) : nil, value: store.showRightPanel)
        .animation(store.style.movimiento ? .easeInOut(duration: 0.2) : nil, value: store.style)
    }

    /// Panel widths: the saved ones or, with the golden ratio, center = 1.618 × (panels).
    private func widths(total: CGFloat) -> (CGFloat, CGFloat) {
        guard store.style.proporcion else { return (store.leftWidth, store.rightWidth) }
        let side = total / (1 + 1.618)
        switch (store.showLeftPanel, store.showRightPanel) {
        case (true, true): return (min(420, max(200, side * 0.45)), min(460, max(240, side * 0.55)))
        case (true, false): return (min(460, max(220, side * 0.6)), store.rightWidth)
        case (false, true): return (store.leftWidth, min(480, max(240, side * 0.6)))
        default: return (store.leftWidth, store.rightWidth)
        }
    }
}

/// Edge between panels: drag it to change the width (or the height, if it's horizontal).
struct PanelDivider: View {
    var horizontal = false
    let onDrag: (CGFloat) -> Void
    @State private var last: CGFloat = 0
    @State private var hover = false
    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor).opacity(hover ? 1 : 0.7))
            .frame(width: horizontal ? nil : 1, height: horizontal ? 1 : nil)
            .overlay(
                Color.clear
                    .frame(width: horizontal ? nil : 9, height: horizontal ? 9 : nil)
                    .contentShape(Rectangle())
                    .onHover { h in
                        hover = h
                        if h { (horizontal ? NSCursor.resizeUpDown : .resizeLeftRight).push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { v in
                                let now = horizontal ? v.translation.height : v.translation.width
                                onDrag(now - last)
                                last = now
                            }
                            .onEnded { _ in last = 0 }
                    )
            )
            .zIndex(1)
    }
}

struct SessionList: View {
    @Environment(AppStore.self) private var store
    let project: Project

    /// In a narrow panel just «New»: its icon still says where.
    private func newMenu(_ label: String) -> some View {
        Menu {
            NewSessionItems()
        } label: {
            Label(label, systemImage: store.newSessionPlace.icon).font(.system(size: fs(12))).lineLimit(1)
        } primaryAction: {
            store.newSession()
        }
        .menuStyle(.button).buttonStyle(.borderless).fixedSize()
    }

    /// Says in which project, and also the agent and the place unless they are Claude and this Mac.
    /// The project is named above too, so with little room that goes first. Always four, longest first.
    private var newLabels: [String] {
        let agent = store.agent(for: project.path), place = store.newSessionPlace
        let what = (agent == .claude ? [] : [agent.label]) + (place == .mac ? [] : [place.name])
        let full = tr("New in \(project.name)")
        if what.isEmpty { return [full, tr("New in \(shortened(project.name, to: 14))"), tr("New"), ""] }
        return [([full] + what).joined(separator: " · "), ([tr("New")] + what).joined(separator: " · "), what.joined(separator: " · "), ""]
    }

    private var finderButton: some View {
        Button { openInFinder(project.path) } label: {
            Image(systemName: "folder").font(.system(size: fs(12))).frame(width: sp(22), height: PanelRows.header).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help("Open the folder of \(project.name) in the Finder (⌥⌘O)").explains("project-finder")
    }

    /// On top, level with the right panel's first group; at the bottom when the projects are above.
    private var fontButtons: some View {
        HStack { Spacer(); PanelFontButtons() }
            .frame(height: PanelRows.group).padding(.horizontal, sp(12))
    }

    var body: some View {
        let _ = store.tick
        let rows = store.rows(for: project.path)
        let all = rows.active + rows.archived
        let sel = Binding<String?>(
            get: { store.selection[project.path] },
            set: { id in
                // A click opens the session; moving with the arrow keys only previews it (Return opens it).
                if let id, NSApp.currentEvent.map({ $0.type == .leftMouseDown || $0.type == .leftMouseUp }) == true {
                    store.clicked(id, in: project.path)
                } else {
                    store.select(session: id, in: project.path)
                }
            })
        VStack(spacing: sp(0)) {
            // Project name on top, so you always know which project these sessions belong to; the list already marks it.
            if store.projectsInBar { HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
                Text(project.name)
                    .font(.system(size: fs(14), weight: .bold))
                    .lineLimit(store.wrapLines ? 2 : 1).truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(project.path)
                Spacer(minLength: 0)
                ProjectNoteRow(project: project, compact: true).id(project.path).fixedSize()
                if store.showMemory, let bytes = store.memory.perProject[project.path], bytes > 0 {
                    Text(formatMemory(bytes))
                        .font(.system(size: fs(12)).monospacedDigit())
                        .foregroundStyle(.secondary).fixedSize()
                        .help("\(store.memory.sessionsPerProject[project.path] ?? 0) sessions open in this project (here, in Cursor or in the terminal)")
                }
            }
                .frame(minHeight: PanelRows.title)
                .padding(.horizontal, sp(12)).padding(.top, PanelRows.top)
            }
            // What belongs to the project itself, apart from its sessions.
            if !store.projectsInBar {
                HStack {
                    Text("Project").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary).fixedSize()
                    Spacer(minLength: 0)
                    finderButton
                }
                .frame(height: PanelRows.header)
                .padding(.horizontal, sp(12)).padding(.top, sp(8))
                ProjectNoteRow(project: project).id(project.path).padding(.horizontal, sp(12)).padding(.top, sp(3))
            }
            HStack {
                Text("Sessions").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary).fixedSize().explains("sessions")
                IfItFits { Hint("⌃⇥ ⌃⇧⇥") }.help("Next / previous session").explains("sessions")
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    if store.projectsInBar { finderButton }
                    ThreadsButton()
                }
                .layoutPriority(1)
            }
            .frame(height: PanelRows.header)
            .padding(.horizontal, sp(12)).padding(.top, store.projectsInBar ? PanelRows.boxInset : sp(8))
            if store.projectsInBar { fontButtons.padding(.bottom, 4) }
            // On a line of its own, so the project's name fits.
            HStack {
                ViewThatFits(in: .horizontal) {
                    // One by one: ViewThatFits stops the app if it is given a ForEach.
                    let l = newLabels
                    newMenu(l[0]); newMenu(l[1]); newMenu(l[2]); newMenu(l[3])
                }
                .layoutPriority(1)
                .help("New session in \(project.name): \(whereText(store.newSessionAgent, host: store.newSessionHost(store.newSessionAgent))) (⌘N). Arrow: another agent or place").explains("new-session")
                Spacer(minLength: 0)
                IfItFits { Hint("⌘N") }
            }
            .frame(height: PanelRows.header)
            .padding(.horizontal, sp(12)).padding(.bottom, 4)
            List(selection: sel) {
                // Like Cursor: a single list by last activity, with the archived ones collapsed at the end.
                let later = rows.active.filter { DayStore.shared.isSnoozed($0.id) }
                ForEach(rows.active.filter { !DayStore.shared.isSnoozed($0.id) }) { r in clickable(r) }
                if !later.isEmpty {
                    Section(isExpanded: Binding(get: { store.showSnoozed }, set: { store.showSnoozed = $0 })) {
                        ForEach(later) { r in clickable(r) }
                    } header: {
                        Text("Snoozed · \(later.count)").font(.system(size: fs(12)))
                    }
                }
                if !rows.archived.isEmpty {
                    Section(isExpanded: Binding(get: { store.showArchived }, set: { store.showArchived = $0 })) {
                        ForEach(rows.archived) { r in clickable(r) }
                    } header: {
                        Text("Archived · \(rows.archived.count)").font(.system(size: fs(12)))
                    }
                }
            }
            // Starts again at the top once the sessions are read: those on other machines are known before, and
            // the rest, coming in above them, left the first row half hidden.
            // The same happens when a snoozed one comes back to the top.
            .id("\(store.scanned[project.path] != nil) \(DayStore.shared.returned.keys.sorted())")
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: String.self) { ids in
                if let id = ids.first, let r = all.first(where: { $0.id == id }) {
                    Button("Open") { store.open(r, project: project.path) }
                    Button("Rename…") { store.rename(r) }
                    if store.terminals[id]?.running == true {
                        Divider()
                        if let host = r.host, !host.isEmpty {
                            Button("Disconnect (goes on on \(host))") { store.stop(id) }
                        } else {
                            if r.kind == .claude { Button("Sleep Now") { store.sleepNow(id) } }
                            Button("Close Session") { store.stop(id) }
                        }
                    } else if r.state == .asleep {
                        Divider()
                        Button("Close Session") { store.stop(id) }
                    }
                    Divider()
                    SessionActions(id: id, title: r.title, cwd: r.cwd, deletable: r.kind != .cursor || r.host != nil)
                }
            } primaryAction: { ids in
                if let id = ids.first, let r = all.first(where: { $0.id == id }) {
                    store.open(r, project: project.path)
                }
            }
            if !store.projectsInBar { fontButtons.padding(.vertical, 4) }
        }
        .background(PanelBackground())
    }

    /// The list reports no change when the row is already selected, so that click is caught here.
    private func clickable(_ r: SessionRow) -> some View {
        SessionRowView(row: r)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { store.clicked(r.id, in: project.path) })
            .tag(r.id)
    }
}

/// The arrow of «New».
struct NewSessionItems: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        NewSessionChoices()
        if FaenaStore.shared.isOn { Divider(); Button("From a task…") { store.openTasks() } }
    }
}

/// Heights shared by the top rows of both side panels, so their texts line up:
/// project name · fold all / Sessions · Open sessions / first group heading.
@MainActor enum PanelRows {
    static var top: CGFloat { sp(8) }
    static var title: CGFloat { (fs(14) * 1.5).rounded() }
    static var header: CGFloat { (fs(12) * 1.7).rounded() }
    static var group: CGFloat { (fs(11) * 1.7).rounded() }
    /// The right panel's sections may be drawn as boxes with an inner margin.
    static var boxInset: CGFloat { AppStore.shared.style.separadores ? 0 : sp(12) }
}

/// Marks a session that runs outside Hypercoder: Cursor, another terminal, claude agents…
struct PlaceTag: View {
    let place: String
    /// Just the icon (the session list is narrow); the place is in the tooltip.
    var compact = false

    var body: some View {
        HStack(spacing: sp(3)) {
            Image(systemName: place == "Cursor" ? "cursorarrow" : "terminal").font(.system(size: fs(8.5), weight: .semibold))
            if !compact { Text(verbatim: place).font(.system(size: fs(9.5), weight: .semibold)) }
        }
        .padding(.horizontal, sp(5)).padding(.vertical, sp(1))
        .background(Capsule().fill(Color.orange.opacity(0.18)))
        .overlay(Capsule().strokeBorder(Color.orange.opacity(0.45), lineWidth: 0.5))
        .lineLimit(1).fixedSize()
        .help("This session runs outside Hypercoder: \(place)").explains("outside")
    }
}

/// Marks the sessions that aren't Claude's.
struct AgentTag: View {
    let kind: AgentKind
    var body: some View {
        Text(verbatim: kind.short)
            .font(.system(size: fs(9.5), weight: .semibold))
            .padding(.horizontal, sp(4)).padding(.vertical, sp(1))
            .background(RoundedRectangle(cornerRadius: rad(3)).fill(Color.primary.opacity(0.1)))
            .foregroundStyle(.secondary)
            .lineLimit(1).fixedSize()
    }
}

struct SessionRowView: View {
    @Environment(AppStore.self) private var store
    let row: SessionRow

    /// Memory of the session's process and whatever it launched; nil when it isn't running.
    private var memory: UInt64? {
        guard store.showMemory, row.state != .asleep, row.state != .archived, let bytes = store.memory.perSession[row.id], bytes > 0 else { return nil }
        return bytes
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if store.wrapLines {
                oneLine
                stacked(compact: false)
                stacked(compact: true)
            }
            // On a single line, the name matters more than the memory.
            if let memory { content(memory: memory) }
            content(memory: nil)
            if row.host != nil {
                content(memory: nil, compact: true)
                content(memory: nil, compact: true, agent: false)
            }
        }
        .padding(.vertical, sp(2))
        .help("\(row.title) — \(store.code(row.id).map { $0 + " · " } ?? "")\(whereText(row.kind, host: row.host))" + (row.state.label.isEmpty ? "" : " · \(row.state.label)"))
    }

    /// The whole name with everything else beside it.
    private var oneLine: some View {
        HStack(spacing: sp(7)) {
            mark
            HStack(alignment: .firstTextBaseline, spacing: sp(4)) {
                Text(row.title).font(.system(size: fs(13))).lineLimit(1).fixedSize()
                if let memory { memoryText(memory) }
            }
            tags(compact: false)
            Spacer(minLength: 6)
            age
        }
    }

    /// A long name takes all the width and as many lines as it needs; its agent, place and memory go under it.
    private func stacked(compact: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: sp(7)) {
            mark.alignmentGuide(.firstTextBaseline) { $0[.bottom] }
            VStack(alignment: .leading, spacing: sp(2)) {
                Text(row.title).font(.system(size: fs(13))).lineLimit(store.titleLines).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: 0, idealWidth: sp(75), maxWidth: .infinity, alignment: .leading)
                if hasTags || memory != nil {
                    HStack(spacing: sp(5)) {
                        tags(compact: compact)
                        if let memory { memoryText(memory) }
                    }
                }
            }
            age
        }
    }

    @ViewBuilder private var mark: some View {
        if row.state == .asleep {
            Image(systemName: "moon.fill").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 9, height: 9)
        } else {
            Circle()
                .fill(row.state == .archived ? Color.secondary.opacity(0.45) : row.state.color)
                .frame(width: 9, height: 9)
        }
    }

    /// Three points smaller than the name.
    private func memoryText(_ bytes: UInt64) -> some View {
        Text(verbatim: "- \(formatMemory(bytes))").font(.system(size: fs(10)).monospacedDigit()).foregroundStyle(.secondary).fixedSize()
    }

    private var hasTags: Bool {
        if case .elsewhere = row.state { return true }
        return row.kind != .claude || row.host != nil || store.toReview.contains(row.id) || AutoContinue.shared.marked.contains(row.id) || DayStore.shared.returned[row.id] != nil || DayStore.shared.isSnoozed(row.id) || NightStore.shared.origin(row.id) != nil
    }

    @ViewBuilder private func tags(compact: Bool, agent: Bool = true) -> some View {
        SnoozeMark(id: row.id)
        OriginTag(id: row.id)
        ContinuedMark(id: row.id)
        if store.toReview.contains(row.id) { ReviewTag() }
        if MacAccess.shared.count(row.id) > 0 { NoticeCount(n: MacAccess.shared.count(row.id)) }
        if case .elsewhere(let place, _) = row.state { PlaceTag(place: place, compact: true) }
        if agent, row.kind != .claude { AgentTag(kind: row.kind) }
        if let host = row.host { HostTag(host: host, compact: compact, lost: RemoteLinks.shared.isLost(row.id)) }
    }

    @ViewBuilder private var age: some View {
        Text(compactAge(row.modified)).font(.system(size: fs(12))).foregroundStyle(.secondary)
            .monospacedDigit().lineLimit(1).fixedSize()
    }

    private func content(memory: UInt64?, compact: Bool = false, agent: Bool = true) -> some View {
        HStack(spacing: sp(7)) {
            mark
            HStack(alignment: .firstTextBaseline, spacing: sp(4)) {
                Text(row.title).font(.system(size: fs(13))).lineLimit(store.titleLines).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: 0, idealWidth: sp(75), alignment: .leading)
                if let memory { memoryText(memory) } // a long title is cut before this is
            }
            tags(compact: compact, agent: agent)
            Spacer(minLength: 6)
            age
        }
    }
}

/// Short age like Cursor's: 20m, 2h, 1d, 4d, 1mo…
func compactAge(_ date: Date) -> String {
    let s = max(0, Date().timeIntervalSince(date))
    switch s {
    case ..<60: return tr("now")
    case ..<3600: return "\(Int(s / 60))m"
    case ..<86_400: return "\(Int(s / 3600))h"
    case ..<(86_400 * 30): return "\(Int(s / 86_400))d"
    case ..<(86_400 * 365): return "\(Int(s / (86_400 * 30)))mo"
    default: return tr("\(Int(s / (86_400 * 365)))y")
    }
}

/// Large bar on top of the open session: which project and which session you are looking at.
/// It has the color of the project's tab and the height of the side panels' two top rows.
/// «Claude · This Mac», «Codex · labserver», «Cursor CLI · Cursor's cloud». `host`: nil = this Mac, empty = the cloud.
/// A local model says its own name: «qwen3.6:35b · labserver».
func whereText(_ kind: AgentKind, host: String?, model: String? = nil) -> String {
    guard let host else { return kind.label + " · " + tr("This Mac") }
    if kind == .local { return (model.map { String($0.split(separator: "/").last ?? "") } ?? tr("Local model")) + " · " + host }
    return kind.label + " · " + (host.isEmpty ? tr("\(kind == .cursor ? "Cursor" : kind.label) Cloud") : host)
}

/// Which agent a session uses and where it runs, always in sight over it.
struct WhereTag: View {
    let kind: AgentKind
    let host: String?
    var model: String?
    private var color: Color { host == nil ? .secondary : host!.isEmpty ? .purple : .blue }

    var body: some View {
        HStack(spacing: sp(5)) {
            Image(systemName: host == nil ? "laptopcomputer" : host!.isEmpty ? "cloud.fill" : "server.rack").font(.system(size: fs(10.5)))
            Text(verbatim: whereText(kind, host: host, model: model)).font(.system(size: fs(11), weight: .semibold))
        }
        .padding(.horizontal, sp(8)).padding(.vertical, 3)
        .background(Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.75)))
        .overlay(Capsule().strokeBorder(color.opacity(host == nil ? 0.35 : 0.9), lineWidth: 1))
        .lineLimit(1).fixedSize()
        .explains("agent-place")
        .help(host == nil ? tr("Runs on this Mac") : host!.isEmpty ? tr("Runs in the cloud: it goes on even if you turn off the Mac")
              : tr("Runs on \(host!): it goes on even if you quit Hypercoder or close the Mac"))
    }
}

struct SessionBar<Trailing: View>: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let project: Project
    let title: String
    let state: RowState
    let kind: AgentKind
    let host: String?
    var id: String?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        // With little room the buttons go below, so that the names can always be read.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: sp(8)) {
                dot
                VStack(alignment: .leading, spacing: sp(3)) {
                    names
                    if let id { HStack(spacing: sp(6)) { CodeTags(id: id) } }
                }
                .frame(minWidth: sp(240), idealWidth: sp(240), maxWidth: .infinity, alignment: .leading)
                buttons
            }
            .frame(height: height)
            VStack(alignment: .leading, spacing: sp(6)) {
                HStack(spacing: sp(8)) {
                    dot
                    names
                    Spacer(minLength: sp(8))
                    if let id { HStack(spacing: sp(6)) { CodeTags(id: id) }.fixedSize() }
                }
                buttons
            }
            .padding(.vertical, sp(8))
            .frame(minHeight: height)
        }
        .padding(.horizontal, sp(16))
        .frame(maxWidth: .infinity)
        .background(store.tintTabs ? store.tint(for: project).opacity(scheme == .dark ? 0.40 : 0.28) : Color.primary.opacity(0.07))
        .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 1) }
    }

    private var height: CGFloat { PanelRows.top + PanelRows.title + PanelRows.boxInset + PanelRows.header }

    private var dot: some View {
        Circle().fill(state == .archived || state == .asleep ? Color.secondary.opacity(0.45) : state.color)
            .frame(width: 11, height: 11)
    }

    private var names: some View {
        HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
            Text(verbatim: project.name).font(.system(size: fs(15), weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.72)).truncationMode(.middle)
                .layoutPriority(1)
            Text(verbatim: "›").font(.system(size: fs(15), weight: .regular)).foregroundStyle(.tertiary)
            Text(verbatim: title).font(.system(size: fs(15), weight: .bold)).truncationMode(.tail)
            if let id { OriginTag(id: id) }
        }
        .lineLimit(1)
        .help("\(project.name) › \(title)").explains("session-bar")
    }

    private var buttons: some View {
        HStack(spacing: sp(8)) { WhereTag(kind: kind, host: host, model: id.flatMap { AppStore.shared.remotes[$0]?.model }); trailing }.fixedSize()
    }
}

struct SessionDetail: View {
    @Environment(AppStore.self) private var store
    let project: Project

    var body: some View {
        let _ = store.tick
        if let id = store.selection[project.path] {
            if let r = store.remotes[id], r.isCloud, let url = r.url {
                VStack(spacing: 0) {
                    SessionBar(project: project, title: r.title ?? tr("Session"), state: .archived, kind: r.kind, host: "") {}
                    CloudPane(session: r, url: url).id(id)
                }
            } else if let t = store.terminals[id] {
                VStack(spacing: sp(0)) {
                    SessionBar(project: project, title: store.row(id, in: project.path)?.title ?? tr("Session"), state: store.state(of: id), kind: t.kind, host: t.remote?.host, id: id) {
                        if let r = t.remote, !r.isCloud {
                            MacAccessBadge(session: r)
                            RemoteFolderButton(host: r.host, folder: r.dir)
                        }
                        if !t.unidentified { DayMenu(id: id, title: store.row(id, in: project.path)?.title ?? tr("Session"), cwd: t.cwd) }
                        if !t.unidentified, t.remote == nil { SummaryButton() }
                        if !t.unidentified, t.remote?.isCloud != true {
                            FlowSessionMenu(id: id, title: store.row(id, in: project.path)?.title ?? tr("Session"), kind: t.kind, project: project.path)
                        }
                        if t.remote == nil, t.running { ModeSwitch() }
                    }
                    LinkBanner(session: t)
                    if t.running, let r = t.remote, !r.isCloud { MacNoticeBanner(session: r) }
                    ReviewBanner(id: id)
                    ReturnedBanner(id: id, title: store.row(id, in: project.path)?.title ?? tr("Session"), cwd: t.cwd)
                    if !t.running {
                        HStack {
                            Text(t.remote?.isCloud == true ? "It wasn't created in the cloud. The reason is below." : t.remote == nil ? "The session has ended." : "Disconnected or ended. Reopen it to pick up where it was.").font(.system(size: fs(12)))
                            Spacer()
                            Button(t.remote?.isCloud == true ? "Try Again" : "Reopen") { store.reopen(id) }
                        }
                        .padding(.horizontal, sp(12)).padding(.vertical, sp(6))
                        .background(Color.orange.opacity(0.15))
                    }
                    if t.running && store.chatMode && !t.unidentified && t.remote == nil {
                        ChatPane(session: t, project: project)
                    } else {
                        TerminalHost(view: t.view).overlay(alignment: .bottomLeading) {
                            // Over the agent's box, so that you see what you have written.
                            if Suggestions.shared.session == id { SuggestCard().padding(.horizontal, TerminalHost.Frame.outer * 2).padding(.bottom, t.boxHeight + TerminalHost.Frame.outer) }
                            if Consensus.shared.runs[id] != nil { ConsensusCard(id: id).padding(.horizontal, TerminalHost.Frame.outer * 2).padding(.bottom, t.boxHeight + TerminalHost.Frame.outer) }
                        }
                    }
                    if store.showPromptBar, t.running, t.remote?.isCloud != true, !store.showsChat(t) {
                        PromptBar(session: t).padding(.horizontal, TerminalHost.Frame.outer).padding(.bottom, sp(8))
                    }
                }
            } else if let row = store.row(id, in: project.path) {
                SessionPreview(row: row, project: project)
            } else {
                Placeholder()
            }
        } else {
            Placeholder()
        }
    }
}

struct Placeholder: View {
    var body: some View { NewSessionPane() }
}

struct SessionPreview: View {
    @Environment(AppStore.self) private var store
    let row: SessionRow
    let project: Project

    var body: some View {
        let msgs: [PreviewMessage] = store.conversations[row.id] ?? []
        VStack(alignment: .leading, spacing: sp(0)) {
            SessionBar(project: project, title: row.title, state: row.state, kind: row.kind, host: row.host, id: row.id) {
                DayMenu(id: row.id, title: row.title, cwd: row.cwd)
                if row.host == nil, row.file != nil { SummaryButton() }
                if row.host == nil, row.file != nil { FlowSessionMenu(id: row.id, title: row.title, kind: row.kind, project: project.path) }
                Button("Rename…") { store.rename(row) }
                Button { store.open(row, project: project.path) } label: {
                    HStack(spacing: sp(5)) { Text("Open Session"); Text("↩").foregroundStyle(.white.opacity(0.7)) }
                }
                .keyboardShortcut(.defaultAction)
            }
            ReviewBanner(id: row.id)
            ReturnedBanner(id: row.id, title: row.title, cwd: row.cwd)
            Text(details).font(.system(size: fs(11.5))).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, sp(16)).padding(.vertical, sp(8))
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Reading.size(store.chatLikeTerminal) * 1.1) {
                        if msgs.isEmpty {
                            Text(row.file == nil ? "No messages yet." : "Loading…").foregroundStyle(.tertiary)
                        }
                        ForEach(msgs) { m in
                            PreviewItemView(item: m, onFork: row.kind == .claude ? { u in store.fork(row.id, in: project.path, atUserUuid: u) } : nil).id(m.id)
                        }
                    }
                    .frame(maxWidth: ChatLayout.maxWidth ?? .infinity, alignment: .leading)
                    .padding(.horizontal, ChatLayout.margin).padding(.vertical, sp(24))
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: msgs.last?.id) { _, last in
                    if let last { proxy.scrollTo(last, anchor: .bottom) }
                }
                .onAppear { if let last = msgs.last?.id { proxy.scrollTo(last, anchor: .bottom) } }
                .background(readingSurface)
            }
        }
        .environment(\.likeTerminal, store.chatLikeTerminal)
        .opensLinks(from: row.cwd)
    }

    private var details: String {
        var parts = [tr("Last activity \(row.modified.formatted(date: .abbreviated, time: .shortened))")]
        let cwd = normPath(row.cwd), proj = normPath(project.path)
        if cwd != proj, cwd.hasPrefix(proj + "/") {
            parts.append(tr("in \(String(cwd.dropFirst(proj.count + 1)))"))
        }
        if case .elsewhere(let place, _) = row.state { parts.append(tr("now open in \(place)")) }
        return parts.joined(separator: " · ")
    }
}

struct ZoomButtons: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        HStack(spacing: sp(2)) {
            Button { store.zoom(-1) } label: { Text("A").font(.system(size: 10, weight: .medium)).frame(width: 20, height: 18) }
                .help("Smaller text (⌘-)")
                .disabled(store.fontScale <= AppStore.minScale)
            Text("\(Int((store.fontScale * 100).rounded())) %")
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 36)
                .onTapGesture(count: 2) { store.zoom(0) }
                .help("Double-click: actual size (⌘0)")
            Button { store.zoom(1) } label: { Text("A").font(.system(size: 14, weight: .medium)).frame(width: 20, height: 18) }
                .help("Larger text (⌘+)")
                .disabled(store.fontScale >= AppStore.maxScale)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
    }
}

/// Buttons to hide or show the panels (⌃⌘S left, ⌥⌘I right).
struct PanelButtons: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        HStack(spacing: sp(2)) {
            Button { store.showLeftPanel.toggle() } label: {
                Image(systemName: "sidebar.left").font(.system(size: fs(12)))
                    .foregroundStyle(store.showLeftPanel ? Color.primary : Color.secondary)
                    .frame(width: 24, height: 20)
            }
            .help(store.showLeftPanel ? "Hide the sessions (⌃⌘S)" : "Show the sessions (⌃⌘S)")
            Hint("⌃⌘S").padding(.trailing, sp(4))
            Button { store.showRightPanel.toggle() } label: {
                Image(systemName: "sidebar.right").font(.system(size: fs(12)))
                    .foregroundStyle(store.showRightPanel ? Color.primary : Color.secondary)
                    .frame(width: 24, height: 20)
            }
            .help(store.showRightPanel ? "Hide the right panel (⌥⌘I)" : "Show the right panel (⌥⌘I)")
            Hint("⌥⌘I")
        }
        .buttonStyle(.plain)
    }
}

/// A keyboard shortcut written next to a button, discreetly.
struct Hint: View {
    @Environment(AppStore.self) private var store
    let text: String
    init(_ t: String) { text = t }
    var body: some View {
        if store.showHints { label }
    }
    private var label: some View {
        Text(text)
            .font(.system(size: fs(10), weight: .medium, design: .rounded))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, sp(4)).padding(.vertical, sp(1))
            .background(RoundedRectangle(cornerRadius: rad(4)).stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
            .fixedSize()
    }
}

/// A− A+ for panel text, inside each panel (⌥⌘− / ⌥⌘+).
struct PanelFontButtons: View {
    @Environment(AppStore.self) private var store
    @State private var hover = false
    var body: some View {
        content
            .opacity(store.style.minimal && !hover ? 0.001 : 1)
            .onHover { hover = $0 }
    }
    private var content: some View {
        HStack(spacing: sp(3)) {
            Button { store.zoomPanels(-1) } label: { Text("A").font(.system(size: 9, weight: .medium)).frame(width: 16, height: 16) }
            Text("\(Int((store.panelScale * 100).rounded())) %").font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
                .onTapGesture(count: 2) { store.zoomPanels(0) }
            Button { store.zoomPanels(1) } label: { Text("A").font(.system(size: 13, weight: .medium)).frame(width: 16, height: 16) }
            Hint("⌥⌘− ⌥⌘+")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("Panel text (double-click the percentage: 100%)").explains("panel-text")
    }
}

/// “Annual report 2026” → “Annual report…”
func shortened(_ name: String, to max: Int) -> String {
    name.count <= max ? name : name.prefix(max - 1).trimmingCharacters(in: .whitespaces) + "…"
}

/// File menu: what ⌘N does, saying which project, agent and place, and any other combination.
struct NewSessionMenuItems: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let what = whereText(store.newSessionAgent, host: store.newSessionPlace.host)
        Button(store.currentProject.map { tr("New Session in \($0.name): \(what)") } ?? tr("New Session: \(what)")) { store.newSession() }
            .keyboardShortcut("n")
        Menu("New Session With…") { NewSessionChoices() }
    }
}
