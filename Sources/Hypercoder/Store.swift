import AppKit
import SwiftUI
import UserNotifications

struct Project: Codable, Hashable, Identifiable {
    let path: String
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
}

enum RowState: Equatable {
    case working          // abierta aquí y trabajando
    case waiting          // abierta aquí, terminó o te pide algo y no la has mirado
    case idleHere         // abierta aquí, en reposo
    case elsewhere(String, busy: Bool) // abierta en Cursor, otra terminal, claude agents…
    case archived

    var isActive: Bool { self != .archived }

    var color: Color {
        switch self {
        case .working: return .green
        case .waiting: return .orange
        case .idleHere: return .gray
        case .elsewhere(_, let busy): return busy ? .green.opacity(0.6) : .gray.opacity(0.6)
        case .archived: return .clear
        }
    }

    var label: String {
        switch self {
        case .working: return "trabajando"
        case .waiting: return "te espera"
        case .idleHere: return "abierta"
        case .elsewhere(let place, let busy): return (busy ? "trabajando en " : "abierta en ") + place
        case .archived: return ""
        }
    }
}

struct SessionRow: Identifiable, Hashable {
    let id: String
    let title: String
    let cwd: String
    let modified: Date
    let file: URL?
    let state: RowState
    var kind: AgentKind = .claude

    static func == (a: SessionRow, b: SessionRow) -> Bool {
        a.id == b.id && a.title == b.title && a.modified == b.modified && a.state == b.state && a.cwd == b.cwd
    }
    func hash(into h: inout Hasher) { h.combine(id) }
}

@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    var projects: [Project] = []
    var currentPath: String?
    var selection: [String: String] = [:]          // proyecto → sesión elegida
    var scanned: [String: [ScannedSession]] = [:]  // proyecto → sesiones en disco
    var live: [LiveInfo] = []
    var terminals: [String: TerminalSession] = [:] // sesión → terminal abierta aquí
    var attention: Set<String> = []
    /// Conversación ya leída de cada sesión (vista previa y vista chat).
    var conversations: [String: [PreviewMessage]] = [:]
    /// Pregunta con opciones que Claude muestra ahora en la terminal (permiso, menú…), por sesión.
    var prompts: [String: TerminalPrompt] = [:]
    /// true: la sesión abierta se ve como chat (como en Cursor); false: la terminal.
    var chatMode = true
    /// Selector de proyectos (⌘O) abierto.
    var showPicker = false
    /// Sesiones archivadas en Cursor (se leen de su base de datos cada 10 s).
    var cursorArchived: Set<String> = []
    /// Grupo «Archivadas» desplegado.
    var showArchived = false
    /// Memoria de Hypercoder y de las sesiones de cada proyecto (se mide cada 5 s).
    var memory = MemorySnapshot()

    // MARK: Ajustes (⌘,). Se guardan en ~/Library/Preferences/com.horacio.hypercoder.plist
    var showMemory = true { didSet { defaults.set(showMemory, forKey: "showMemory") } }
    /// Tema de Claude Code en la terminal: «auto» sigue el modo claro/oscuro del sistema.
    static let claudeThemes = ["auto", "dark", "light", "dark-daltonized", "light-daltonized", "dark-ansi", "light-ansi"]
    var claudeTheme = "auto" { didSet { defaults.set(claudeTheme, forKey: "claudeTheme") } }
    var systemIsDark = true
    var resolvedClaudeTheme: String { claudeTheme == "auto" ? (systemIsDark ? "dark" : "light") : claudeTheme }
    var terminalIsLight: Bool { resolvedClaudeTheme.hasPrefix("light") }

    /// Estilo por partes (menú del pincel, Ajustes, ⌃⌘E).
    var style = StyleFlags() {
        didSet { if let d = try? JSONEncoder().encode(style) { defaults.set(d, forKey: "style") }; tick += 1 }
    }
    /// Tarjetas del panel derecho plegadas (con «Menos es más»).
    var collapsedCards: Set<String> = []
    var styleName: String { style == .classic ? "Clásico" : (style == .apple ? "Apple" : "Personalizado") }
    func applyPreset(_ p: StyleFlags) {
        style = p
        showHints = (p == .classic)
    }

    /// Atajos escritos junto a botones y paneles (⌃⌘K los enseña u oculta).
    var showHints = true { didSet { defaults.set(showHints, forKey: "showHints") } }
    // MARK: Indicadores del panel derecho
    var limits: PlanLimits?
    /// Lo que enseña `/usage` de Claude Code (semana, Fable…), cada 10 min.
    var planUsage: [PlanUsageLine] = []
    @ObservationIgnored private var fetchingUsage = false
    var sessionTokens: [String: TokenUsage] = [:]
    var todayTokens = TokenUsage()
    var git: [String: GitStatus] = [:]
    /// Sesiones que estaban abiertas y se han cerrado hace poco (id → datos y cuándo).
    var recentlyEnded: [(info: LiveInfo, at: Date)] = []
    var terminalMaxWidth = 900.0 { didSet { defaults.set(terminalMaxWidth, forKey: "terminalMaxWidth"); tick += 1 } }

    /// Tamaño del texto de los paneles (pestañas, listas, panel derecho): ⌥⌘+ / ⌥⌘- / ⌥⌘0.
    var panelScale: Double = 1
    /// Anchos de los paneles (se arrastran por el borde y se recuerdan).
    var leftWidth = 270.0 { didSet { defaults.set(leftWidth, forKey: "leftWidth") } }
    var rightWidth = 290.0 { didSet { defaults.set(rightWidth, forKey: "rightWidth") } }

    /// Paneles izquierdo (sesiones) y derecho (información), que se pueden esconder.
    var showLeftPanel = true { didSet { defaults.set(showLeftPanel, forKey: "showLeftPanel") } }
    var showRightPanel = false { didSet { defaults.set(showRightPanel, forKey: "showRightPanel") } }
    var terminalFontSize = 13.0 { didSet { defaults.set(terminalFontSize, forKey: "terminalFontSize"); applyTerminalLook() } }
    var terminalLineSpacing = 1.32 { didSet { defaults.set(terminalLineSpacing, forKey: "terminalLineSpacing2"); applyTerminalLook() } }
    var claudePathOverride = "" { didSet { defaults.set(claudePathOverride, forKey: "claudePath") } }
    var useCursorRecents = true { didSet { defaults.set(useCursorRecents, forKey: "useCursorRecents") } }
    var useCursorArchive = true { didSet { defaults.set(useCursorArchive, forKey: "useCursorArchive") } }
    var tick = 0
    /// Tamaño global del texto (1 = normal). Se cambia con ⌘+ / ⌘- / ⌘0 o los botones A− A+.
    var fontScale: Double = 1

    @ObservationIgnored private let scanner = Scanner()
    @ObservationIgnored private var lastStatus: [String: String] = [:]
    @ObservationIgnored private var handledPrompt: [String: Double] = [:]
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var scanning: Set<String> = []
    @ObservationIgnored private var conversationStamp: [String: Int] = [:]
    @ObservationIgnored private var loadingConversation: Set<String> = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        projects = (defaults.array(forKey: "projects") as? [String] ?? []).map(Project.init(path:))
        currentPath = defaults.string(forKey: "currentPath") ?? projects.first?.path
        if let p = currentPath, !projects.contains(where: { $0.path == p }) { currentPath = projects.first?.path }
        selection = defaults.dictionary(forKey: "selection") as? [String: String] ?? [:]
        chatMode = defaults.object(forKey: "chatMode") as? Bool ?? true
        showMemory = defaults.object(forKey: "showMemory") as? Bool ?? true
        showLeftPanel = defaults.object(forKey: "showLeftPanel") as? Bool ?? true
        showHints = defaults.object(forKey: "showHints") as? Bool ?? true
        claudeTheme = defaults.string(forKey: "claudeTheme") ?? "auto"
        if let d = defaults.data(forKey: "style"), let st = try? JSONDecoder().decode(StyleFlags.self, from: d) { style = st }
        systemIsDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            || (UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark")
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                MainActor.assumeIsolated {
                    AppStore.shared.systemIsDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
                    AppStore.shared.tick += 1
                }
            }
        }
        panelScale = defaults.object(forKey: "panelScale") as? Double ?? 1
        leftWidth = defaults.object(forKey: "leftWidth") as? Double ?? 270
        rightWidth = defaults.object(forKey: "rightWidth") as? Double ?? 290
        terminalMaxWidth = defaults.object(forKey: "terminalMaxWidth") as? Double ?? 900
        showRightPanel = defaults.object(forKey: "showRightPanel") as? Bool ?? false
        terminalFontSize = defaults.object(forKey: "terminalFontSize") as? Double ?? 13
        terminalLineSpacing = defaults.object(forKey: "terminalLineSpacing2") as? Double ?? 1.32
        claudePathOverride = defaults.string(forKey: "claudePath") ?? ""
        useCursorRecents = defaults.object(forKey: "useCursorRecents") as? Bool ?? true
        useCursorArchive = defaults.object(forKey: "useCursorArchive") as? Bool ?? true
        let savedScale = defaults.double(forKey: "fontScale")
        fontScale = savedScale > 0 ? savedScale : 1
        ShellEnv.preload()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { AppStore.shared.refresh() }
        }
        RunLoop.main.add(timer!, forMode: .common)
        // `open -a Hypercoder --args --new-session` abre una sesión nueva en el proyecto actual.
        if CommandLine.arguments.contains("--new-session") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { AppStore.shared.newSession() } }
        }
    }

    private func save() {
        defaults.set(projects.map(\.path), forKey: "projects")
        defaults.set(currentPath, forKey: "currentPath")
        defaults.set(selection, forKey: "selection")
    }

    var currentProject: Project? { projects.first { $0.path == currentPath } }

    // MARK: Refresco periódico

    func refresh() {
        let lv = scanner.liveSessions()
        if lv != live {
            // Las que desaparecen se guardan un rato como «terminadas hace poco».
            let now = Set(lv.map(\.sessionId))
            for old in live where !old.isAutomatic && !now.contains(old.sessionId) && !recentlyEnded.contains(where: { $0.info.sessionId == old.sessionId }) {
                recentlyEnded.insert((old, Date()), at: 0)
            }
            recentlyEnded.removeAll { now.contains($0.info.sessionId) || Date().timeIntervalSince($0.at) > 3600 }
            if recentlyEnded.count > 12 { recentlyEnded.removeLast(recentlyEnded.count - 12) }
            live = lv
        }
        if showRightPanel { refreshIndicators() }
        if ticks % 2 == 0 { updateAttention() }
        ticks += 1
        if ticks % 4 == 0, let p = currentPath { rescan(p) }
        if ticks % 20 == 9 { saveOpenSessions() }
        if ticks == 2 { restoreOpenSessions() }
        if ticks % 10 == 2, showMemory {
            let paths = projects.map(\.path), lv = live
            DispatchQueue.global(qos: .utility).async {
                let snap = MemorySnapshot.measure(projects: paths, live: lv)
                DispatchQueue.main.async { MainActor.assumeIsolated { if AppStore.shared.memory != snap { AppStore.shared.memory = snap } } }
            }
        }
        if ticks % 20 == 1 {
            let useArchive = useCursorArchive
            DispatchQueue.global(qos: .utility).async {
                let ids = useArchive ? CursorArchive.load() : []
                DispatchQueue.main.async { MainActor.assumeIsolated { if AppStore.shared.cursorArchived != ids { AppStore.shared.cursorArchived = ids } } }
            }
        }
        updatePrompts()
        refreshPreviewIfNeeded()
    }

    func rescan(_ project: String) {
        guard !scanning.contains(project) else { return }
        scanning.insert(project)
        scanner.queue.async { [scanner] in
            let t0 = Date()
            let list = scanner.sessions(for: project)
            if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
                let line = String(format: "%.3f s · %d sesiones\n", Date().timeIntervalSince(t0), list.count)
                if let h = FileHandle(forWritingAtPath: CommandLine.arguments[i + 1] + ".timing.txt") { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
                else { try? line.write(toFile: CommandLine.arguments[i + 1] + ".timing.txt", atomically: true, encoding: .utf8) }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let s = AppStore.shared
                    s.scanning.remove(project)
                    if s.scanned[project] != list { s.scanned[project] = list }
                }
            }
        }
    }

    private func ourPids() -> Set<Int32> { Set(terminals.values.filter(\.running).map(\.pid)) }

    /// Marca «te espera» cuando una sesión abierta aquí acaba un turno o se para a pedir algo.
    private func updateAttention() {
        for (id, t) in terminals where t.running {
            guard let info = live.first(where: { $0.pid == t.pid }) else { continue }
            let before = lastStatus[id]
            lastStatus[id] = info.status
            guard let handled = handledPrompt[id] else {
                handledPrompt[id] = info.promptedAt  // primera vez que la vemos: no avisar de lo anterior
                continue
            }
            let stoppedWorking = before == "busy" && info.status != "busy"
            let finishedTurn = info.status != "busy" && info.promptedAt > handled && info.statusUpdatedAt >= info.promptedAt
            guard stoppedWorking || finishedTurn else { continue }
            handledPrompt[id] = info.promptedAt
            let viewing = NSApp.isActive && currentPath == t.project && selection[t.project] == id
            if !viewing {
                attention.insert(id)
                notify(sessionId: id, project: t.project)
            }
        }
        NSApp.dockTile.badgeLabel = attention.isEmpty ? nil : "\(attention.count)"
    }

    // MARK: Filas de la barra lateral

    func state(of id: String) -> RowState {
        if let t = terminals[id], t.running {
            if attention.contains(id) { return .waiting }
            let st = live.first { $0.pid == t.pid }?.status
            return st == "busy" ? .working : .idleHere
        }
        let ours = ourPids()
        if let l = live.first(where: { $0.sessionId == id && !ours.contains($0.pid) }) {
            return .elsewhere(l.placeLabel, busy: l.status == "busy")
        }
        return .archived
    }

    func rows(for project: String) -> (active: [SessionRow], archived: [SessionRow]) {
        let ours = ourPids()
        var seen = Set<String>()
        var rows: [SessionRow] = []
        for s in scanned[project] ?? [] {
            seen.insert(s.id)
            let liveName = live.first { $0.sessionId == s.id }
            let userName: String? = liveName?.nameSource == "user" ? liveName?.name : nil
            let autoName: String? = liveName?.nameSource == "auto" ? liveName?.name : nil
            let lastPrompt = s.lastPrompt.map { String($0.replacingOccurrences(of: "\n", with: " ").prefix(90)) }
            let candidates: [String?] = [s.customTitle, userName, s.aiTitle, autoName, lastPrompt, s.firstPrompt]
            let title: String = candidates.compactMap { $0 }.first ?? "Sesión \(s.id.prefix(8))"
            rows.append(SessionRow(id: s.id, title: title, cwd: s.cwd, modified: s.modified, file: s.file, state: state(of: s.id), kind: s.kind ?? .claude))
        }
        // Abiertas aquí que aún no tienen fichero (sesión nueva sin mensajes).
        for (id, t) in terminals where t.project == project && !seen.contains(id) {
            seen.insert(id)
            rows.append(SessionRow(id: id, title: "Nueva sesión", cwd: t.cwd, modified: Date(), file: nil, state: state(of: id)))
        }
        // Vivas en otro sitio que aún no tienen fichero.
        for l in live where isInside(l.cwd, project) && !seen.contains(l.sessionId) && !ours.contains(l.pid) && !l.isAutomatic {
            seen.insert(l.sessionId)
            rows.append(SessionRow(id: l.sessionId, title: l.name ?? "Sesión \(l.sessionId.prefix(8))", cwd: l.cwd, modified: Date(), file: nil, state: state(of: l.sessionId)))
        }
        rows.sort { $0.modified > $1.modified }
        // Igual que Cursor: lista principal por última actividad; las que archivaste en Cursor, aparte
        // (salvo que estén abiertas ahora).
        let archived = cursorArchived
        return (rows.filter { $0.state.isActive || !archived.contains($0.id) },
                rows.filter { !$0.state.isActive && archived.contains($0.id) })
    }

    func row(_ id: String, in project: String) -> SessionRow? {
        let r = rows(for: project)
        return (r.active + r.archived).first { $0.id == id }
    }

    // MARK: Proyectos

    /// ⌘O y botón +: abre el selector con los recientes de Cursor.
    func addProjectViaPanel() { showPicker = true }

    /// Elegir una carpeta cualquiera con el panel de macOS.
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Añadir"
        panel.message = "Elige la carpeta del proyecto"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { addProject(url.path) }
    }

    func addProject(_ path: String) {
        let p = normPath(path)
        if !projects.contains(where: { normPath($0.path) == p }) { projects.append(Project(path: p)) }
        select(project: p)
    }

    func select(project path: String) {
        currentPath = path
        if let id = selection[path] { attention.remove(id) }
        save()
        rescan(path)
        refreshPreviewIfNeeded()
    }

    func selectProject(index: Int) {
        guard projects.indices.contains(index) else { return }
        select(project: projects[index].path)
    }

    func close(project: Project) {
        let open = terminals.values.filter { $0.project == project.path && $0.running }
        if !open.isEmpty {
            let a = NSAlert()
            a.messageText = "¿Cerrar \(project.name)?"
            a.informativeText = "Tiene \(open.count) \(open.count == 1 ? "sesión abierta" : "sesiones abiertas") aquí. Se cerrarán; las conversaciones no se pierden."
            a.addButton(withTitle: "Cerrar proyecto")
            a.addButton(withTitle: "Cancelar")
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        for t in terminals.values where t.project == project.path { t.stop(); terminals[t.sessionId] = nil }
        projects.removeAll { $0.path == project.path }
        if currentPath == project.path { currentPath = projects.first?.path }
        save()
    }

    /// ⌘W / ⌘⇧W: pasa al proyecto siguiente o anterior, en círculo.
    func cycleProject(back: Bool) {
        guard projects.count > 1, let cur = currentPath,
              let i = projects.firstIndex(where: { $0.path == cur }) else { return }
        let n = projects.count
        select(project: projects[(i + (back ? n - 1 : 1)) % n].path)
    }

    /// ⌃Tab / ⌃⇧Tab: pasa a la sesión siguiente o anterior del proyecto, en círculo.
    /// Recorre las activas; si no hay ninguna, todas.
    func cycleSession(back: Bool) {
        guard let p = currentPath else { return }
        let r = rows(for: p)
        let list = r.active.count > 1 ? r.active : (r.active + r.archived)
        guard !list.isEmpty else { return }
        let n = list.count
        let next: Int
        if let cur = selection[p], let i = list.firstIndex(where: { $0.id == cur }) {
            next = (i + (back ? n - 1 : 1)) % n
        } else {
            next = back ? n - 1 : 0
        }
        select(session: list[next].id, in: p)
        tick += 1
    }

    func closeCurrentProject() { if let p = currentProject { close(project: p) } }

    // MARK: Sesiones

    func select(session id: String?, in project: String) {
        selection[project] = id
        if let id { attention.remove(id) }
        // Las terminales cerradas que ya no se miran se liberan.
        for (k, t) in terminals where !t.running && k != id { terminals[k] = nil }
        save()
        refreshPreviewIfNeeded()
        NSApp.dockTile.badgeLabel = attention.isEmpty ? nil : "\(attention.count)"
    }

    func open(_ row: SessionRow, project: String) {
        if let t = terminals[row.id], t.running { select(session: row.id, in: project); return }
        if case .elsewhere(let place, _) = row.state {
            let a = NSAlert()
            a.messageText = "Esta sesión está abierta en \(place)"
            a.informativeText = "Si la abres también aquí, las dos copias pueden pisarse y perder mensajes. Lo seguro es cerrarla antes allí."
            a.addButton(withTitle: "Cancelar")
            a.addButton(withTitle: "Abrir aquí igualmente")
            guard a.runModal() == .alertSecondButtonReturn else { return }
        }
        launch(id: row.id, project: project, cwd: row.cwd, resume: true, kind: row.kind)
    }

    func newSession() {
        guard let project = currentPath else { addProjectViaPanel(); return }
        launch(id: UUID().uuidString.lowercased(), project: project, cwd: project, resume: false)
    }

    func launch(id: String, project: String, cwd: String, resume: Bool, kind: AgentKind = .claude) {
        let t = TerminalSession(sessionId: id, project: project, cwd: cwd, kind: kind)
        t.applyFont(scale: fontScale)
        t.onExit = { t in
            MainActor.assumeIsolated {
                let s = AppStore.shared
                s.attention.remove(t.sessionId)
                s.lastStatus[t.sessionId] = nil
                s.handledPrompt[t.sessionId] = nil
                if s.selection[t.project] != t.sessionId { s.terminals[t.sessionId] = nil }
                s.tick += 1
                s.rescan(t.project)
            }
        }
        terminals[id] = t
        t.start(resume: resume)
        selection[project] = id
        attention.remove(id)
        save()
        tick += 1
    }

    func stop(_ id: String) {
        guard let t = terminals[id], t.running else { return }
        if state(of: id) == .working {
            let a = NSAlert()
            a.messageText = "Esta sesión está trabajando"
            a.informativeText = "Si la cierras ahora se corta lo que está haciendo. La conversación no se pierde."
            a.addButton(withTitle: "Cancelar")
            a.addButton(withTitle: "Cerrar igualmente")
            guard a.runModal() == .alertSecondButtonReturn else { return }
        }
        t.stop()
    }

    func reopen(_ id: String) {
        guard let t = terminals[id], !t.running else { return }
        terminals[id] = nil
        launch(id: id, project: t.project, cwd: t.cwd, resume: true, kind: t.kind)
    }

    /// Fork: una sesión nueva que parte de esta (desde el final o desde un mensaje tuyo) y se abre al lado.
    func fork(_ id: String, in project: String, atUserUuid: String? = nil) {
        guard let row = row(id, in: project), row.kind == .claude, let file = row.file else {
            let a = NSAlert(); a.messageText = "Solo se puede hacer fork de sesiones de Claude con mensajes"; a.runModal(); return
        }
        let title = "Fork · " + row.title + (atUserUuid == nil ? "" : " (desde un punto)")
        do {
            let newId = try scanner.queue.sync { try Scanner.fork(file: file, atUserUuid: atUserUuid, title: title) }
            launch(id: newId, project: project, cwd: row.cwd, resume: true, kind: .claude)
            rescan(project)
        } catch {
            let e = NSAlert(); e.messageText = "No se ha podido hacer el fork"; e.informativeText = error.localizedDescription; e.runModal()
        }
    }

    func rename(_ row: SessionRow) {
        guard row.kind == .claude else {
            let a = NSAlert()
            a.messageText = "Solo se pueden renombrar las sesiones de Claude"
            a.informativeText = "Las de \(row.kind.label) se renombran desde el propio \(row.kind.label)."
            a.runModal()
            return
        }
        guard let file = row.file else {
            let a = NSAlert()
            a.messageText = "Todavía no se puede renombrar"
            a.informativeText = "Esta sesión aún no tiene ningún mensaje guardado. Escríbele algo y vuelve a intentarlo."
            a.runModal()
            return
        }
        let a = NSAlert()
        a.messageText = "Renombrar sesión"
        a.informativeText = "El nombre nuevo también se verá en claude -r y en Cursor."
        let field = NSTextField(string: row.title)
        field.frame = NSRect(x: 0, y: 0, width: 320, height: 24)
        a.accessoryView = field
        a.addButton(withTitle: "Renombrar")
        a.addButton(withTitle: "Cancelar")
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != row.title else { return }
        do {
            try scanner.queue.sync { try Scanner.appendTitle(name, sessionId: row.id, file: file) }
        } catch {
            let e = NSAlert()
            e.messageText = "No se ha podido renombrar"
            e.informativeText = error.localizedDescription
            e.runModal()
        }
        if let p = currentPath { rescan(p) }
    }

    // MARK: Vista previa

    /// Fichero .jsonl de una sesión, si ya existe.
    func file(of id: String, in project: String) -> URL? {
        if let f = scanned[project]?.first(where: { $0.id == id })?.file { return f }
        let t = terminals[id]
        let dir = normPath(t?.cwd ?? project).map { ($0.isASCII && ($0.isLetter || $0.isNumber)) ? String($0) : "-" }.joined()
        let guess = Paths.projects.appendingPathComponent(dir).appendingPathComponent(id + ".jsonl")
        return FileManager.default.fileExists(atPath: guess.path) ? guess : nil
    }

    /// Vuelve a leer la conversación de la sesión elegida si su fichero ha cambiado.
    func refreshPreviewIfNeeded() {
        guard let p = currentPath, let id = selection[p], let file = file(of: id, in: p) else { return }
        let kind = scanned[p]?.first(where: { $0.id == id })?.kind ?? terminals[id]?.kind ?? .claude
        func sz(_ path: String) -> Int { (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0 }
        let size = kind == .cursor ? sz(file.path) + sz(file.path + "-wal") : sz(file.path)
        if conversationStamp[id] == size, conversations[id] != nil { return }
        guard !loadingConversation.contains(id) else { return }
        loadingConversation.insert(id)
        conversationStamp[id] = size
        scanner.queue.async { [scanner] in
            let msgs: [PreviewMessage]
            switch kind {
            case .claude: msgs = scanner.preview(file: file)
            case .codex: msgs = CodexSessions.preview(file: file)
            case .cursor: msgs = CursorCLISessions.preview(db: file)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let s = AppStore.shared
                    s.loadingConversation.remove(id)
                    if s.conversations[id] != msgs { s.conversations[id] = msgs }
                }
            }
        }
    }

    // MARK: Vista chat

    func setChatMode(_ on: Bool) {
        chatMode = on
        defaults.set(on, forKey: "chatMode")
        tick += 1
    }

    /// Comandos / que abren menús o pantallas propias de la terminal.
    private static let interactiveCommands: Set<String> = [
        "model", "config", "settings", "resume", "permissions", "agents", "mcp", "plugin", "plugins", "login", "logout",
        "memory", "hooks", "ide", "theme", "status", "cost", "context", "doctor", "help", "diff", "bg", "effort",
        "focus", "tui", "voice", "rewind", "export", "usage", "add-dir", "output-style", "statusline", "terminal-setup",
        "vim", "keybindings", "privacy-settings", "upgrade", "release-notes", "changelog", "todos", "tasks", "fork"]

    /// Escribe el mensaje en la sesión, como si lo tecleases en la terminal, y lo envía.
    func send(_ text: String, to id: String) {
        guard let t = terminals[id], t.running else { return }
        let msg = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty else { return }
        let term = t.view.getTerminal()
        if term.bracketedPasteMode && msg.contains("\n") {
            t.view.send(txt: "\u{1b}[200~" + msg + "\u{1b}[201~")
        } else {
            t.view.send(txt: msg.replacingOccurrences(of: "\n", with: " "))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { t.view.send(txt: "\r") }
        attention.remove(id)
        if msg.hasPrefix("/") {
            let name = msg.dropFirst().split(separator: " ").first.map(String.init) ?? ""
            if Self.interactiveCommands.contains(name.lowercased()) { setChatMode(false) }
        }
    }

    /// Esc: interrumpe lo que esté haciendo Claude.
    func interrupt(_ id: String) { terminals[id]?.view.send([0x1b]) }

    /// Pega en Claude la imagen del portapapeles (Ctrl+V), que la adjunta al próximo mensaje.
    func pasteImage(into id: String) { terminals[id]?.view.send([0x16]) }

    /// Responde a una pregunta con opciones de la terminal pulsando su número.
    func answer(_ id: String, option: String) {
        terminals[id]?.view.send(txt: option)
        prompts[id] = nil
    }

    private func updatePrompts() {
        guard let p = currentPath, let id = selection[p], let t = terminals[id], t.running else { return }
        let found = TerminalPrompt.detect(in: t.view.getTerminal())
        if prompts[id] != found { prompts[id] = found }
    }

    // MARK: Avisos

    private func notify(sessionId: String, project: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let title = row(sessionId, in: project)?.title ?? "Sesión"
        let c = UNMutableNotificationContent()
        c.title = title
        c.subtitle = (project as NSString).lastPathComponent
        c.body = "Claude ha terminado o te necesita."
        c.sound = .default
        c.userInfo = ["sessionId": sessionId, "project": project]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: sessionId + "-\(Date().timeIntervalSince1970)", content: c, trigger: nil))
    }

    func show(sessionId: String, project: String) {
        if projects.contains(where: { $0.path == project }) { select(project: project) }
        select(session: sessionId, in: project)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Salir

    func confirmQuit() -> Bool {
        let open = terminals.values.filter(\.running)
        guard !open.isEmpty else { return true }
        let working = open.filter { state(of: $0.sessionId) == .working }
        let a = NSAlert()
        a.messageText = open.count == 1 ? "Hay 1 sesión abierta" : "Hay \(open.count) sesiones abiertas"
        var info = "Si sales de Hypercoder se cerrarán. Las conversaciones no se pierden: las retomas al volver."
        if !working.isEmpty {
            let names = working.compactMap { row($0.sessionId, in: $0.project)?.title }.prefix(5).map { "• " + $0 }.joined(separator: "\n")
            info = "\(working.count == 1 ? "Una está trabajando" : "\(working.count) están trabajando") y se cortará lo que hacen:\n\(names)\n\n" + info
        }
        a.informativeText = info
        a.addButton(withTitle: "Cancelar")
        a.addButton(withTitle: "Salir y cerrarlas")
        return a.runModal() == .alertSecondButtonReturn
    }

    // MARK: Tamaño del texto

    static let minScale = 0.7, maxScale = 2.0

    /// Indicadores del panel derecho: límites, tokens de la sesión y del día, git del proyecto.
    private func refreshIndicators() {
        if ticks % 10 == 3 || limits == nil { let l = PlanLimits.load(); if l != limits { limits = l } }
        if (ticks % 1200 == 11 || (planUsage.isEmpty && ticks % 120 == 11)), !fetchingUsage {
            fetchingUsage = true
            DispatchQueue.global(qos: .utility).async {
                let (env, claude) = ShellEnv.get()
                let lines = ClaudeUsage.fetch(claude: claude, env: env)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        let s = AppStore.shared
                        s.fetchingUsage = false
                        if !lines.isEmpty, lines != s.planUsage { s.planUsage = lines }
                    }
                }
            }
        }
        if ticks % 4 == 1 || (currentPath.flatMap { selection[$0] }.map { sessionTokens[$0] == nil } ?? false), let p = currentPath, let id = selection[p], let f = file(of: id, in: p), f.pathExtension == "jsonl",
           !f.path.contains("/.codex/") {
            DispatchQueue.global(qos: .utility).async {
                let u = TokenCounter.shared.update(f).session
                DispatchQueue.main.async { MainActor.assumeIsolated { if AppStore.shared.sessionTokens[id] != u { AppStore.shared.sessionTokens[id] = u } } }
            }
        }
        if ticks % 120 == 5 || (todayTokens.messages == 0 && ticks % 20 == 5) {
            DispatchQueue.global(qos: .utility).async {
                let t = TokenCounter.shared.today()
                DispatchQueue.main.async { MainActor.assumeIsolated { if AppStore.shared.todayTokens != t { AppStore.shared.todayTokens = t } } }
            }
        }
        if let p = currentPath, ticks % 30 == 7 || (git[p] == nil && ticks % 4 == 3) {
            DispatchQueue.global(qos: .utility).async {
                let g = GitStatus.read(p)
                DispatchQueue.main.async { MainActor.assumeIsolated { if AppStore.shared.git[p] != g { AppStore.shared.git[p] = g } } }
            }
        }
    }

    /// Sube y baja los cambios del proyecto (pull --rebase + push), después de preguntar.
    func syncGit(_ project: String) {
        guard let g = git[project], g.isRepo else { return }
        let a = NSAlert()
        a.messageText = "Sincronizar «\((project as NSString).lastPathComponent)» con GitHub"
        a.informativeText = "Rama \(g.branch). Se bajan los cambios del remoto (git pull --rebase) y se suben los tuyos (git push). Los cambios sin commit no se tocan."
        a.addButton(withTitle: "Sincronizar")
        a.addButton(withTitle: "Cancelar")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            func run(_ args: [String]) -> (Int32, String) {
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.arguments = ["-C", project] + args
                let e = Pipe(); p.standardError = e; p.standardOutput = e
                try? p.run(); let d = e.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
                return (p.terminationStatus, String(decoding: d, as: UTF8.self))
            }
            let pull = run(["pull", "--rebase", "--autostash"])
            let push = pull.0 == 0 ? run(["push"]) : (1, "")
            let g2 = GitStatus.read(project)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    AppStore.shared.git[project] = g2
                    if pull.0 != 0 || push.0 != 0 {
                        let e = NSAlert()
                        e.messageText = "No se ha podido sincronizar"
                        e.informativeText = String((pull.0 != 0 ? pull.1 : push.1).suffix(800))
                        e.runModal()
                    }
                }
            }
        }
    }

    /// Lista del panel derecho, en el mismo orden: trabajando, te esperan, en reposo.
    func activityOrder() -> [LiveInfo] {
        let all = live.filter { !$0.isAutomatic }.sorted { $0.statusUpdatedAt > $1.statusUpdatedAt }
        let now = Date().timeIntervalSince1970 * 1000
        func waiting(_ l: LiveInfo) -> Bool {
            l.status != "busy" && (attention.contains(l.sessionId) || l.status != "idle"
                                   || (l.promptedAt > 0 && now - l.statusUpdatedAt < 30 * 60 * 1000))
        }
        return all.filter { $0.status == "busy" } + all.filter(waiting) + all.filter { $0.status != "busy" && !waiting($0) }
    }

    /// ⌥⌘↓ / ⌥⌘↑: siguiente / anterior sesión abierta de cualquier proyecto (la lista del panel derecho).
    func cycleActivity(back: Bool) {
        let list = activityOrder()
        guard !list.isEmpty else { return }
        let cur = currentPath.flatMap { selection[$0] }
        let i = list.firstIndex { $0.sessionId == cur }
        let n = list.count
        let next = i.map { ($0 + (back ? n - 1 : 1)) % n } ?? 0
        jump(to: list[next].sessionId, cwd: list[next].cwd)
    }

    /// Salta a una sesión de cualquier proyecto (abre su pestaña si hace falta).
    func jump(to sessionId: String, cwd: String) {
        let target = projects.first { isInside(cwd, $0.path) }?.path ?? {
            addProject(cwd); return normPath(cwd)
        }()
        select(project: target)
        select(session: sessionId, in: target)
        rescan(target)
        tick += 1
    }

    /// Vuelve a abrir las sesiones abiertas aquí (que no estén trabajando) para que cojan el tema actual.
    func reopenForTheme() {
        for t in terminals.values where t.running && state(of: t.sessionId) != .working && t.isLight != terminalIsLight {
            let (id, project, cwd, kind) = (t.sessionId, t.project, t.cwd, t.kind)
            t.onExit = { _ in
                MainActor.assumeIsolated {
                    let s = AppStore.shared
                    s.terminals[id] = nil
                    s.launch(id: id, project: project, cwd: cwd, resume: true, kind: kind)
                }
            }
            t.stop()
        }
    }

    func applyTerminalLook() {
        for t in terminals.values { t.applyFont(scale: fontScale) }
    }

    func zoom(_ step: Int) {
        // 99: solo aplicar y guardar el valor actual (lo usa el deslizador de Ajustes).
        let next = step == 99 ? fontScale : step == 0 ? 1 : (fontScale + Double(step) * 0.1)
        fontScale = min(Self.maxScale, max(Self.minScale, (next * 10).rounded() / 10))
        defaults.set(fontScale, forKey: "fontScale")
        for t in terminals.values { t.applyFont(scale: fontScale) }
    }

    func zoomPanels(_ step: Int) {
        let next = step == 0 ? 1 : (panelScale + Double(step) * 0.1)
        panelScale = min(Self.maxScale, max(Self.minScale, (next * 10).rounded() / 10))
        defaults.set(panelScale, forKey: "panelScale")
    }

    // MARK: Estado al cerrar y al abrir

    /// Guarda qué sesiones estaban abiertas aquí, para reabrirlas la próxima vez.
    func saveOpenSessions() {
        let open = terminals.values.filter(\.running).map { ["id": $0.sessionId, "project": $0.project, "cwd": $0.cwd, "kind": $0.kind.rawValue] }
        defaults.set(open, forKey: "openSessions")
        defaults.set(chatMode, forKey: "chatMode")
    }

    /// Reabre las sesiones que estaban abiertas al cerrar Hypercoder (salvo las que ahora estén abiertas en otro sitio).
    func restoreOpenSessions() {
        guard let saved = defaults.array(forKey: "openSessions") as? [[String: String]], !saved.isEmpty else { return }
        let keepSelection = selection
        let busyElsewhere = Set(live.map(\.sessionId))
        for s in saved {
            guard let id = s["id"], let project = s["project"], terminals[id] == nil, !busyElsewhere.contains(id),
                  projects.contains(where: { $0.path == project }) else { continue }
            launch(id: id, project: project, cwd: s["cwd"] ?? project, resume: true,
                   kind: AgentKind(rawValue: s["kind"] ?? "claude") ?? .claude)
        }
        selection = keepSelection
        save()
        tick += 1
    }

    func stopAll() { terminals.values.forEach { $0.stop() } }
}

/// Tamaño de letra de los paneles (pestañas, listas, panel derecho): ⌥⌘+ / ⌥⌘-.
@MainActor func fs(_ size: CGFloat) -> CGFloat { typeScale(size) * CGFloat(AppStore.shared.panelScale) }
/// Tamaño de letra del contenido (chat, vista previa): ⌘+ / ⌘- y los botones A A.
@MainActor func fc(_ size: CGFloat) -> CGFloat {
    // Lectura del chat: el cuerpo pasa de 13 a 15 pt.
    let base = AppStore.shared.style.lectura && size >= 12.5 && size <= 14 ? 15 : size
    return typeScale(base) * CGFloat(AppStore.shared.fontScale)
}
