import SwiftUI
import AppKit

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(spacing: sp(0)) {
            TabBar()
            Divider()
            if let p = store.currentProject {
                ProjectView(project: p).id(p.path)
            } else {
                EmptyProjects()
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .overlay(alignment: .top) {
            if store.showPicker {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.15).ignoresSafeArea()
                        .onTapGesture { store.showPicker = false }
                    ProjectPicker().padding(.top, 44)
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
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: sp(2)) {
                    ForEach(store.projects) { p in ProjectTab(project: p) }
                    Button { store.addProjectViaPanel() } label: {
                        Image(systemName: "plus").font(.system(size: fs(11), weight: .medium)).frame(width: 22, height: 20)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Añadir proyecto (⌘O)")
                    Hint("⌘O").padding(.trailing, sp(6))
                    if store.projects.count > 1 {
                        Hint("⌘W ⇧⌘W · ⌘1…9").help("Proyecto siguiente / anterior · ir a uno")
                    }
                }
                .padding(.horizontal, sp(4))
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 40)
            RestartPill().padding(.trailing, sp(12))
            if store.showMemory, store.memory.app > 0 {
                HStack(spacing: sp(4)) {
                    Image(systemName: "memorychip").font(.system(size: fs(10)))
                    Text(formatMemory(store.memory.total)).font(.system(size: fs(11)).monospacedDigit())
                }
                .foregroundStyle(.secondary)
                .help("Memoria total: Hypercoder (\(formatMemory(store.memory.app))) + las sesiones de Claude de los proyectos abiertos")
                .padding(.trailing, sp(12))
            }
            StyleMenu().padding(.trailing, 12)
            Button { store.showHints.toggle() } label: {
                HStack(spacing: sp(3)) {
                    Image(systemName: "keyboard").font(.system(size: fs(11)))
                    Text("⌃⌘K").font(.system(size: fs(10), weight: .medium, design: .rounded))
                }
                .foregroundStyle(store.showHints ? Color.primary : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(store.showHints ? "Ocultar los atajos junto a los botones (⌃⌘K)" : "Mostrar los atajos junto a los botones (⌃⌘K)")
            .padding(.trailing, sp(12))
            ZoomButtons().padding(.trailing, sp(4))
            Hint("⌘− ⌘+").padding(.trailing, sp(10)).help("Texto del chat y la terminal")
            PanelButtons().padding(.trailing, sp(10))
        }
        .padding(.leading, 76)
        .frame(height: 30)
        .background(WindowDragArea())
        .background(.bar)
    }
}

/// "New version" notice in the tab bar: restarts now, or waits for the sessions that are busy.
struct RestartPill: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if store.updateAvailable || store.restartPending {
            Button { store.requestRestart() } label: {
                Label(store.restartPending ? "Se reiniciará al acabar · Cancelar" : "Versión nueva · Reiniciar",
                      systemImage: store.restartPending ? "hourglass" : "arrow.clockwise")
                    .font(.system(size: fs(11), weight: .medium)).lineLimit(1).fixedSize()
                    .padding(.horizontal, sp(8)).padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(store.restartPending ? "Espera a que ninguna sesión pierda nada; clic para cancelar" : "Reinicia Hypercoder y vuelve a abrir tus sesiones")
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
        let open = store.terminals.values.filter { $0.project == project.path && $0.running }
        let waiting = open.contains { store.attention.contains($0.sessionId) }
        let working = open.contains { store.state(of: $0.sessionId) == .working }
        HStack(spacing: sp(5)) {
            if waiting || working {
                Circle().fill(waiting ? Color.orange : Color.green).frame(width: 6, height: 6)
            }
            Text(project.name)
                .font(.system(size: fs(selected ? 14 : 12), weight: selected ? .bold : .regular))
                .lineLimit(1)
            if store.showMemory, let bytes = store.memory.perProject[project.path] {
                Text("|").font(.system(size: fs(11))).foregroundStyle(.tertiary)
                Text(formatMemory(bytes))
                    .font(.system(size: fs(11)).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help("\(store.memory.sessionsPerProject[project.path] ?? 0) sesiones de Claude abiertas en este proyecto (aquí, en Cursor o en la terminal)")
            }
            Button { store.close(project: project) } label: {
                Image(systemName: "xmark").font(.system(size: fs(8), weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(hover ? 1 : 0)
            .help("Cerrar proyecto")
        }
        .padding(.leading, sp(10)).padding(.trailing, sp(6))
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: rad(5)).fill(tabFill(selected: selected, dark: scheme == .dark)))
        .overlay {
            // Hairline so the whitest (or blackest) tabs still read as tabs against the bar.
            if store.tintTabs && !selected {
                RoundedRectangle(cornerRadius: rad(5)).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { store.select(project: project.path) }
        .onHover { hover = $0 }
        .help(project.path)
        .contextMenu {
            Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: project.path)]) }
            Button("Cerrar proyecto") { store.close(project: project) }
        }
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
            Text("Añade la carpeta de un proyecto").font(.system(size: fs(15)))
            Text("Cada proyecto se abre en su pestaña, con sus sesiones de Claude Code a la izquierda.")
                .foregroundStyle(.secondary)
            Button("Añadir proyecto…") { store.addProjectViaPanel() }
                .keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Project: sessions on the left, session on the right

struct ProjectView: View {
    @Environment(AppStore.self) private var store
    let project: Project
    var body: some View {
        GeometryReader { g in
            let (lw, rw) = widths(total: g.size.width)
            HStack(spacing: 0) {
                if store.showLeftPanel {
                    SessionList(project: project)
                        .frame(width: lw)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    PanelDivider { d in store.style.proporcion = false; store.leftWidth = min(520, max(180, lw + d)) }
                }
                SessionDetail(project: project)
                    .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                if store.showRightPanel {
                    PanelDivider { d in store.style.proporcion = false; store.rightWidth = min(560, max(220, rw - d)) }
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

/// Edge between panels: drag it to change the width.
struct PanelDivider: View {
    let onDrag: (CGFloat) -> Void
    @State private var last: CGFloat = 0
    @State private var hover = false
    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor).opacity(hover ? 1 : 0.7))
            .frame(width: 1)
            .overlay(
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .onHover { h in
                        hover = h
                        if h { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { v in
                                onDrag(v.translation.width - last)
                                last = v.translation.width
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
            // Project name on top, so you always know which project these sessions belong to.
            Text(project.name)
                .font(.system(size: fs(14), weight: .bold))
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: PanelRows.title)
                .padding(.horizontal, sp(12)).padding(.top, PanelRows.top)
                .help(project.path)
            HStack {
                Text("Sesiones").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary)
                Hint("⌃⇥ ⌃⇧⇥").help("Sesión siguiente / anterior")
                Spacer()
                Button { store.newSession() } label: {
                    HStack(spacing: sp(4)) {
                        Label("Nueva", systemImage: "plus").font(.system(size: fs(12))).lineLimit(1).fixedSize()
                        Hint("⌘N")
                    }
                }
                .buttonStyle(.borderless)
                .help("Nueva sesión en \(project.name) (⌘N)")
            }
            .frame(height: PanelRows.header)
            .padding(.horizontal, sp(12)).padding(.top, PanelRows.boxInset)
            HStack {
                Spacer()
                PanelFontButtons()
            }
            .frame(height: PanelRows.group)
            .padding(.horizontal, sp(12)).padding(.bottom, 4)
            List(selection: sel) {
                // Like Cursor: a single list by last activity, with the archived ones collapsed at the end.
                ForEach(rows.active) { r in clickable(r) }
                if !rows.archived.isEmpty {
                    Section(isExpanded: Binding(get: { store.showArchived }, set: { store.showArchived = $0 })) {
                        ForEach(rows.archived) { r in clickable(r) }
                    } header: {
                        Text("Archivadas · \(rows.archived.count)").font(.system(size: fs(12)))
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: String.self) { ids in
                if let id = ids.first, let r = all.first(where: { $0.id == id }) {
                    Button("Abrir") { store.open(r, project: project.path) }
                    Button("Renombrar…") { store.rename(r) }
                    if store.terminals[id]?.running == true {
                        Divider()
                        if r.kind == .claude { Button("Dormir ahora") { store.sleepNow(id) } }
                        Button("Cerrar sesión") { store.stop(id) }
                    } else if r.state == .asleep {
                        Divider()
                        Button("Cerrar sesión") { store.stop(id) }
                    }
                    Divider()
                    SessionActions(id: id, title: r.title, cwd: r.cwd, deletable: r.kind != .cursor)
                }
            } primaryAction: { ids in
                if let id = ids.first, let r = all.first(where: { $0.id == id }) {
                    store.open(r, project: project.path)
                }
            }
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
        .help("Esta sesión corre fuera de Hypercoder: \(place)")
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
        HStack(spacing: sp(7)) {
            if row.state == .asleep {
                Image(systemName: "moon.fill").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 9, height: 9)
            } else {
                Circle()
                    .fill(row.state == .archived ? Color.secondary.opacity(0.45) : row.state.color)
                    .frame(width: 9, height: 9)
            }
            HStack(alignment: .firstTextBaseline, spacing: sp(4)) {
                Text(row.title).font(.system(size: fs(13))).lineLimit(1).truncationMode(.tail)
                if let memory {
                    // Three points smaller than the title; a long title is cut before this is.
                    Text(verbatim: "- \(formatMemory(memory))").font(.system(size: fs(10)).monospacedDigit())
                        .foregroundStyle(.secondary).fixedSize()
                }
            }
            if case .elsewhere(let place, _) = row.state { PlaceTag(place: place, compact: true) }
            if row.kind != .claude {
                Text(row.kind == .codex ? "Codex" : "Cursor")
                    .font(.system(size: fs(9.5), weight: .semibold))
                    .padding(.horizontal, sp(4)).padding(.vertical, sp(1))
                    .background(RoundedRectangle(cornerRadius: rad(3)).fill(Color.primary.opacity(0.1)))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Text(compactAge(row.modified)).font(.system(size: fs(12))).foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, sp(2))
        .help(row.state.label.isEmpty ? row.title : "\(row.title) — \(row.state.label)")
    }
}

/// Short age like Cursor's: 20m, 2h, 1d, 4d, 1mo…
func compactAge(_ date: Date) -> String {
    let s = max(0, Date().timeIntervalSince(date))
    switch s {
    case ..<60: return tr("ahora")
    case ..<3600: return "\(Int(s / 60))m"
    case ..<86_400: return "\(Int(s / 3600))h"
    case ..<(86_400 * 30): return "\(Int(s / 86_400))d"
    case ..<(86_400 * 365): return "\(Int(s / (86_400 * 30)))mo"
    default: return tr("\(Int(s / (86_400 * 365)))a")
    }
}

/// Large bar on top of the open session: which project and which session you are looking at.
/// It has the color of the project's tab and the height of the side panels' two top rows.
struct SessionBar<Trailing: View>: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let project: Project
    let title: String
    let state: RowState
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: sp(8)) {
            Circle().fill(state == .archived || state == .asleep ? Color.secondary.opacity(0.45) : state.color)
                .frame(width: 11, height: 11)
            HStack(alignment: .firstTextBaseline, spacing: sp(8)) {
                Text(verbatim: project.name).font(.system(size: fs(15), weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.72)).truncationMode(.middle)
                    .layoutPriority(1)
                Text(verbatim: "›").font(.system(size: fs(15), weight: .regular)).foregroundStyle(.tertiary)
                Text(verbatim: title).font(.system(size: fs(15), weight: .bold)).truncationMode(.tail)
            }
            .lineLimit(1)
            .help("\(project.name) › \(title)")
            Spacer(minLength: sp(12))
            HStack(spacing: sp(8)) { trailing }.fixedSize()
        }
        .padding(.horizontal, sp(16))
        .frame(height: PanelRows.top + PanelRows.title + PanelRows.boxInset + PanelRows.header)
        .frame(maxWidth: .infinity)
        .background(store.tintTabs ? store.tint(for: project).opacity(scheme == .dark ? 0.40 : 0.28) : Color.primary.opacity(0.07))
        .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 1) }
    }
}

struct SessionDetail: View {
    @Environment(AppStore.self) private var store
    let project: Project

    var body: some View {
        let _ = store.tick
        if let id = store.selection[project.path] {
            if let t = store.terminals[id] {
                VStack(spacing: sp(0)) {
                    SessionBar(project: project, title: store.row(id, in: project.path)?.title ?? tr("Sesión"), state: store.state(of: id)) {
                        if t.running { ModeSwitch() }
                    }
                    if !t.running {
                        HStack {
                            Text("La sesión se ha cerrado.").font(.system(size: fs(12)))
                            Spacer()
                            Button("Reabrir") { store.reopen(id) }
                        }
                        .padding(.horizontal, sp(12)).padding(.vertical, sp(6))
                        .background(Color.orange.opacity(0.15))
                    }
                    if t.running && store.chatMode {
                        ChatPane(session: t, project: project)
                    } else {
                        TerminalHost(view: t.view)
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
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(spacing: sp(12)) {
            if store.style.minimal {
                Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 40, weight: .light)).foregroundStyle(.tertiary)
                Text("Elige una sesión o empieza una nueva").font(.system(size: fs(15), weight: .medium)).foregroundStyle(.secondary)
                Button { store.newSession() } label: { Text("Nueva sesión  ⌘N") }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                Text("Elige una sesión a la izquierda").foregroundStyle(.secondary)
                Text("o crea una nueva con ⌘N").font(.system(size: fs(12))).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SessionPreview: View {
    @Environment(AppStore.self) private var store
    let row: SessionRow
    let project: Project

    var body: some View {
        let msgs: [PreviewMessage] = store.conversations[row.id] ?? []
        VStack(alignment: .leading, spacing: sp(0)) {
            SessionBar(project: project, title: row.title, state: row.state) {
                Button("Renombrar…") { store.rename(row) }
                Button { store.open(row, project: project.path) } label: {
                    HStack(spacing: sp(5)) { Text("Abrir sesión"); Text("↩").foregroundStyle(.white.opacity(0.7)) }
                }
                .keyboardShortcut(.defaultAction)
            }
            Text(details).font(.system(size: fs(11.5))).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, sp(16)).padding(.vertical, sp(8))
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: fc(13) * 1.1) {
                        if msgs.isEmpty {
                            Text(row.file == nil ? "Sin mensajes todavía." : "Cargando…").foregroundStyle(.tertiary)
                        }
                        ForEach(msgs) { m in
                            PreviewItemView(item: m, onFork: row.kind == .claude ? { u in store.fork(row.id, in: project.path, atUserUuid: u) } : nil).id(m.id)
                        }
                    }
                    .frame(maxWidth: store.style.lectura ? 680 : 860, alignment: .leading)
                    .padding(.horizontal, sp(28)).padding(.vertical, sp(24))
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: msgs.last?.id) { _, last in
                    if let last { proxy.scrollTo(last, anchor: .bottom) }
                }
                .onAppear { if let last = msgs.last?.id { proxy.scrollTo(last, anchor: .bottom) } }
                .background(readingSurface)
            }
        }
    }

    private var details: String {
        var parts = [tr("Última actividad \(row.modified.formatted(date: .abbreviated, time: .shortened))")]
        let cwd = normPath(row.cwd), proj = normPath(project.path)
        if cwd != proj, cwd.hasPrefix(proj + "/") {
            parts.append(tr("en \(String(cwd.dropFirst(proj.count + 1)))"))
        }
        if case .elsewhere(let place, _) = row.state { parts.append(tr("abierta ahora en \(place)")) }
        return parts.joined(separator: " · ")
    }
}

struct ZoomButtons: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        HStack(spacing: sp(2)) {
            Button { store.zoom(-1) } label: { Text("A").font(.system(size: 10, weight: .medium)).frame(width: 20, height: 18) }
                .help("Reducir texto (⌘-)")
                .disabled(store.fontScale <= AppStore.minScale)
            Text("\(Int((store.fontScale * 100).rounded())) %")
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 36)
                .onTapGesture(count: 2) { store.zoom(0) }
                .help("Doble clic: tamaño normal (⌘0)")
            Button { store.zoom(1) } label: { Text("A").font(.system(size: 14, weight: .medium)).frame(width: 20, height: 18) }
                .help("Aumentar texto (⌘+)")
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
            .help(store.showLeftPanel ? "Esconder las sesiones (⌃⌘S)" : "Mostrar las sesiones (⌃⌘S)")
            Hint("⌃⌘S").padding(.trailing, sp(4))
            Button { store.showRightPanel.toggle() } label: {
                Image(systemName: "sidebar.right").font(.system(size: fs(12)))
                    .foregroundStyle(store.showRightPanel ? Color.primary : Color.secondary)
                    .frame(width: 24, height: 20)
            }
            .help(store.showRightPanel ? "Esconder el panel derecho (⌥⌘I)" : "Mostrar el panel derecho (⌥⌘I)")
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
        .help("Texto de los paneles (doble clic en el porcentaje: 100 %)")
    }
}
