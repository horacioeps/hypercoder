import AppKit
import SwiftUI
import UserNotifications

struct Project: Codable, Hashable, Identifiable {
    let path: String
    var id: String { path }
    var name: String { ProjectNames.shown(path) }
}

enum RowState: Equatable {
    case working          // open here and working
    case waiting          // open here, finished or asking for something, and not looked at yet
    case idleHere         // open here, idle
    case elsewhere(String, busy: Bool) // open in Cursor, another terminal, claude agents…
    case asleep           // closed to free memory; resumes when you go back to it
    case archived

    var isActive: Bool { self != .archived }

    var color: Color {
        switch self {
        case .working: return .green
        case .waiting: return .orange
        case .idleHere: return .gray
        case .elsewhere(_, let busy): return busy ? .green.opacity(0.6) : .gray.opacity(0.6)
        case .asleep: return .gray.opacity(0.6)
        case .archived: return .clear
        }
    }

    var label: String {
        switch self {
        case .working: return tr("working")
        case .waiting: return tr("waiting for you")
        case .idleHere: return tr("idle")
        case .elsewhere(let place, let busy): return busy ? tr("working in \(place)") : tr("open in \(place)")
        case .asleep: return tr("asleep")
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
    /// Machine it runs on, if it isn't this Mac.
    var host: String? = nil

    static func == (a: SessionRow, b: SessionRow) -> Bool {
        a.id == b.id && a.title == b.title && a.modified == b.modified && a.state == b.state && a.cwd == b.cwd
    }
    func hash(into h: inout Hasher) { h.combine(id) }
}

@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    var projects: [Project] = [] { didSet { assignTabColors() } }
    /// Palette slot of each project's tab color, kept across launches.
    var tabColors: [String: Int] = [:] { didSet { defaults.set(tabColors, forKey: "tabColors") } }
    var currentPath: String?
    var selection: [String: String] = [:]          // project → selected session
    var scanned: [String: [ScannedSession]] = [:]  // project → sessions on disk
    var live: [LiveInfo] = []
    var terminals: [String: TerminalSession] = [:] // session → terminal open here
    var attention: Set<String> = []
    /// Reopened ones that were under “Waiting for you”, and until when they stay there (seconds since 1970) if you don't write in them.
    var waitingUntil: [String: Double] = [:]
    /// Sessions closed to free memory that resume when you go back to them.
    var sleeping: [String: SleepingSession] = [:]
    /// Minutes idle before a session goes to sleep (0 = never).
    var sleepMinutes = 30.0 { didSet { defaults.set(sleepMinutes, forKey: "sleepMinutes") } }
    /// A newer build is installed; the tab bar offers to restart.
    var updateAvailable = false
    /// Restarting as soon as no session has anything to lose.
    var restartPending = false
    /// Restarting now: quitting doesn't ask.
    @ObservationIgnored private(set) var restarting = false
    @ObservationIgnored private var updates = UpdateWatcher(atLaunch: BundleStamp.read(Bundle.main.executableURL))
    @ObservationIgnored private var inspecting = false
    /// Conversation already read for each session (preview and chat view).
    var conversations: [String: [PreviewMessage]] = [:]
    /// Question with options Claude is showing in the terminal right now (permission, menu…), per session.
    var prompts: [String: TerminalPrompt] = [:]
    /// true: the open session is shown as a chat (like Cursor); false: the terminal.
    private(set) var usualChatMode = true
    /// Quick chats keep their own: seeing them as a chat doesn't change your other sessions.
    private(set) var quickChatMode = UserDefaults.standard.object(forKey: "quickChatMode") as? Bool ?? true
    var chatMode: Bool { isQuickChat(currentPath) ? quickChatMode : usualChatMode }
    /// Project picker (⌘O) is open.
    var showPicker = false
    /// The list of tasks to start a session from.
    var showTasks = false
    @ObservationIgnored var taskDrafts: [String: TaskDraft] = [:]
    func openTasks() { showPicker = false; ReviewStore.shared.isShown = false; ProjectCreator.shared.isShown = false; showTasks = true }
    /// Sessions archived in Cursor (read from its database every 10 s).
    var cursorArchived: Set<String> = [] {
        // Archived in Cursor again after being used here: that is the latest word.
        didSet { if !oldValue.isEmpty { reopened.subtract(cursorArchived.subtracting(oldValue)) } }
    }
    /// Archived in Cursor but used or unarchived here since.
    var reopened: Set<String> = [] { didSet { if reopened != oldValue { defaults.set(Array(reopened), forKey: "reopenedSessions") } } }
    /// When each one was archived in this run: its last turn, from before, doesn't bring it back.
    @ObservationIgnored private var archivedAt: [String: Double] = [:]
    /// Sessions archived here (right click → Archivar), kept across launches.
    /// The bar under the prompt (`PromptBar`).
    var showPromptBar = true { didSet { defaults.set(showPromptBar, forKey: "promptBar") } }
    /// Yours; while you haven't changed them, the usual ones in the language of the app.
    var phrases: [String] {
        get { ownPhrases.map(Phrases.read) ?? Phrases.usual }
        set { ownPhrases = newValue.joined(separator: "\n") }
    }
    var ownPhrases: String? { didSet { defaults.set(ownPhrases, forKey: "phrases") } }
    var chatAsk: ChatAsk?
    var chatJump: ChatJump?
    var promptNote: String?
    /// Sessions with the «To review» label.
    var toReview: Set<String> = [] { didSet { defaults.set(Array(toReview), forKey: "toReview") } }
    var localArchived: Set<String> = [] { didSet { defaults.set(Array(localArchived), forKey: "archivedSessions") } }
    /// "Archived" group expanded.
    var showArchived = false
    /// Snoozed sessions of the project, folded at the end of its list.
    var showSnoozed = false
    /// The panel to snooze a session, when open.
    var snoozeTarget: SnoozeTarget?
    /// Sessions that will be asked where you were as soon as they are ready, and since when.
    var recapAsked: [String: Date] = [:]
    @ObservationIgnored private var turnsCache: (id: String, stamp: Int, count: Int, turns: [FinishedTurn])?
    /// Memory of Hypercoder and of each project's sessions (measured every 5 s).
    var memory = MemorySnapshot()

    // MARK: Settings (⌘,). Saved in ~/Library/Preferences/com.horacio.hypercoder.plist
    var showMemory = true { didSet { defaults.set(showMemory, forKey: "showMemory") } }
    /// Long names and details of the open sessions (right panel) take two lines instead of being cut.
    /// Claude sessions show only your last message and the result, without the steps in between.
    var onlyResults = false { didSet { if onlyResults != oldValue { defaults.set(onlyResults, forKey: "onlyResults"); reopenForView() } } }
    /// Lines a session's name can take in the panels: enough for the longest one taken from a message.
    var titleLines: Int { wrapLines ? 6 : 1 }
    var wrapLines = true { didSet { defaults.set(wrapLines, forKey: "wrapLines") } }
    var tintTabs = true { didSet { defaults.set(tintTabs, forKey: "tintTabs") } }
    /// Claude Code theme in the terminal: "auto" follows the system light/dark mode.
    static let claudeThemes = ["auto", "dark", "light", "dark-daltonized", "light-daltonized", "dark-ansi", "light-ansi"]
    var claudeTheme = "auto" { didSet { defaults.set(claudeTheme, forKey: "claudeTheme"); followTheme() } }
    var systemIsDark = true { didSet { if oldValue != systemIsDark { followTheme() } } }
    var resolvedClaudeTheme: String { claudeTheme == "auto" ? (systemIsDark ? "dark" : "light") : claudeTheme }
    /// What Claude is started with: plain light and dark go as «auto», which takes them from the terminal and can change while open.
    var openingTheme: String { ["auto", "light", "dark"].contains(claudeTheme) ? "auto" : claudeTheme }
    private func followTheme() { for t in terminals.values { t.follow(light: terminalIsLight) } }
    var terminalIsLight: Bool { resolvedClaudeTheme.hasPrefix("light") }

    /// Style, part by part (brush menu, Settings, ⌃⌘E).
    var style = StyleFlags() {
        didSet {
            if style.proporcion { panelsDragged = false }
            if let d = try? JSONEncoder().encode(style.toSave(panelsDragged: panelsDragged)) { defaults.set(d, forKey: "style") }
            tick += 1
        }
    }
    /// Dragging a panel's edge leaves the golden ratio only until the next launch; unticking it in the menu is for good.
    private var panelsDragged = false
    func freePanels(left: CGFloat, right: CGFloat) {
        guard style.proporcion else { return }
        leftWidth = left; rightWidth = right // the other panel stays as it is
        panelsDragged = true
        style.proporcion = false
    }
    /// Collapsed right-panel sections. On every launch all start folded except the sessions one and the access to this Mac.
    static let rightCards = ["sesiones", "acceso", "tema", "fork", "contexto", "tokens", "limites", "git"]
    var collapsedCards: Set<String> = Set(rightCards.filter { $0 != "sesiones" && $0 != "acceso" })
    /// Groups folded inside «Open sessions» (working, waiting, idle, asleep, snoozed, closed); kept between launches.
    var foldedGroups: Set<String> = [] { didSet { defaults.set(foldedGroups.sorted(), forKey: "foldedGroups") } }
    var allCardsCollapsed: Bool { Set(Self.rightCards).isSubset(of: collapsedCards) }
    /// ⌥⌘P and the button at the top of the right panel: fold everything, or unfold everything.
    func toggleAllCards() {
        collapsedCards = allCardsCollapsed ? [] : Set(Self.rightCards)
    }
    /// Style name as shown (styleName is its fixed identifier).
    var styleLabel: String { styleName == "Classic" ? tr("Classic") : (styleName == "Apple" ? "Apple" : tr("Custom")) }
    var styleName: String { style == .classic ? "Classic" : (style == .apple ? "Apple" : "Custom") }
    func applyPreset(_ p: StyleFlags) {
        panelsDragged = false
        style = p
        showHints = (p == .classic)
    }

    /// Shortcuts written next to buttons and panels (⌃⌘K shows or hides them).
    var showHints = true { didSet { defaults.set(showHints, forKey: "showHints") } }
    // MARK: Right panel indicators
    var limits: PlanLimits?
    /// What Claude Code's `/usage` shows (week, Fable…), every 10 min.
    var planUsage: [PlanUsageLine] = []
    @ObservationIgnored private var fetchingUsage = false
    var sessionTokens: [String: TokenUsage] = [:]
    var todayTokens = TokenUsage()
    /// The same for Codex, with its plan limits; nil until read.
    var codexUsage: CodexUsage?

    /// Whose numbers the right panel shows: the selected session's agent or, without one, the project's.
    func shownAgent(_ project: String) -> AgentKind {
        guard let id = selection[project] else { return agent(for: project) }
        return row(id, in: project)?.kind ?? terminals[id]?.kind ?? .claude
    }
    var git: [String: GitStatus] = [:]
    /// Sessions closed in the last 24 hours, newest first; kept between launches.
    var recentlyEnded: [EndedSession] = [] {
        didSet { if recentlyEnded != oldValue { defaults.set(try? JSONEncoder().encode(recentlyEnded), forKey: "recentlyEnded") } }
    }
    /// They were working when Hypercoder or the Mac stopped, and nobody has written in them since.
    var cutSessions: [CutSession] = []
    /// Those already pending from another time, when it was launched.
    @ObservationIgnored private var cutBefore: [CutSession] = []
    @ObservationIgnored private var workRecord: WorkRecord?
    @ObservationIgnored private var workWritten = Date.distantPast
    @ObservationIgnored private let workQueue = DispatchQueue(label: "hypercoder.work-record", qos: .utility)
    /// 0: the terminal reaches both panels (with a margin), so wide tables fit.
    var showMemoryList = false
    var terminalMaxWidth = 0.0 { didSet { defaults.set(terminalMaxWidth, forKey: "terminalWidthLimit"); tick += 1 } }

    /// Panel text size (tabs, lists, right panel): ⌥⌘+ / ⌥⌘- / ⌥⌘0.
    var panelScale: Double = 1
    /// Panel widths (dragged by their edge and remembered).
    var leftWidth = 270.0 { didSet { defaults.set(leftWidth, forKey: "leftWidth") } }
    var rightWidth = 290.0 { didSet { defaults.set(rightWidth, forKey: "rightWidth") } }

    /// Left (sessions) and right (info) panels, which can be hidden.
    /// Projects as tabs in the top bar instead of a list over the sessions.
    var projectsInBar = false { didSet { defaults.set(projectsInBar, forKey: "projectsInBar") } }
    /// Height given to the project list by dragging its edge; 0 = what it needs.
    var projectsHeight: Double = 0 { didSet { defaults.set(projectsHeight, forKey: "projectsHeight") } }
    /// With the left panel hidden the tabs come back, so the projects never go out of sight.
    var showsTabs: Bool { projectsInBar || !showLeftPanel || shownProjects.isEmpty }

    /// Sessions of a project that wait for you, and whether any is working.
    func activity(of project: String) -> (waiting: Int, working: Bool) {
        let open = terminals.values.filter { $0.project == project && $0.running }
        return (open.filter { attention.contains($0.sessionId) }.count, open.contains { state(of: $0.sessionId) == .working })
    }

    var showLeftPanel = true { didSet { defaults.set(showLeftPanel, forKey: "showLeftPanel") } }
    var showRightPanel = false { didSet { defaults.set(showRightPanel, forKey: "showRightPanel") } }
    var terminalFontSize = 13.0 { didSet { defaults.set(terminalFontSize, forKey: "terminalFontSize"); applyTerminalLook() } }
    /// The conversations, in the chat and before opening a session, with the terminal's font.
    var chatLikeTerminal = UserDefaults.standard.object(forKey: "chatLikeTerminal") as? Bool ?? true { didSet { defaults.set(chatLikeTerminal, forKey: "chatLikeTerminal") } }
    var terminalLineSpacing = 1.32 { didSet { defaults.set(terminalLineSpacing, forKey: "terminalLineSpacing2"); applyTerminalLook() } }
    var claudePathOverride = "" { didSet { defaults.set(claudePathOverride, forKey: "claudePath") } }
    var useCursorRecents = true { didSet { defaults.set(useCursorRecents, forKey: "useCursorRecents") } }
    var useCursorArchive = true { didSet { defaults.set(useCursorArchive, forKey: "useCursorArchive") } }
    var tick = 0
    /// Global text size (1 = normal). Changed with ⌘+ / ⌘- / ⌘0 or the A− A+ buttons.
    var fontScale: Double = 1

    @ObservationIgnored let scanner = Scanner()
    @ObservationIgnored private var lastStatus: [String: String] = [:]
    @ObservationIgnored private var handledPrompt: [String: Double] = [:]
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var scanning: Set<String> = []
    @ObservationIgnored private var conversationStamp: [String: Int] = [:]
    @ObservationIgnored private(set) var loadingConversation: Set<String> = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        projects = withoutDeadWorktrees(defaults.array(forKey: "projects") as? [String] ?? [],
                                        exists: FileManager.default.fileExists(atPath:)).map(Project.init(path:))
        tabColors = defaults.dictionary(forKey: "tabColors") as? [String: Int] ?? [:]
        assignTabColors()
        lastUse = defaults.dictionary(forKey: "projectLastUse") as? [String: Double] ?? [:]
        opens = defaults.data(forKey: "projectOpens").flatMap { try? JSONDecoder().decode(ProjectOpens.self, from: $0) } ?? .fromLog(ActivityLog.text())
        currentPath = defaults.string(forKey: "currentPath") ?? projects.first?.path
        if let p = currentPath, !projects.contains(where: { $0.path == p }) { currentPath = projects.first?.path }
        selection = defaults.dictionary(forKey: "selection") as? [String: String] ?? [:]
        usualChatMode = defaults.object(forKey: "chatMode") as? Bool ?? true
        showMemory = defaults.object(forKey: "showMemory") as? Bool ?? true
        sleepMinutes = defaults.object(forKey: "sleepMinutes") as? Double ?? 30
        onlyResults = defaults.bool(forKey: "onlyResults")
        wrapLines = defaults.object(forKey: "wrapLines") as? Bool ?? true
        tintTabs = defaults.object(forKey: "tintTabs") as? Bool ?? true
        localArchived = Set(defaults.stringArray(forKey: "archivedSessions") ?? [])
        showPromptBar = defaults.object(forKey: "promptBar") as? Bool ?? true
        ownPhrases = defaults.string(forKey: "phrases")
        toReview = Set(defaults.stringArray(forKey: "toReview") ?? [])
        reopened = Set(defaults.stringArray(forKey: "reopenedSessions") ?? [])
        projectsInBar = defaults.bool(forKey: "projectsInBar")
        projectsHeight = defaults.double(forKey: "projectsHeight")
        showLeftPanel = defaults.object(forKey: "showLeftPanel") as? Bool ?? true
        showHints = defaults.object(forKey: "showHints") as? Bool ?? true
        claudeTheme = defaults.string(forKey: "claudeTheme") ?? "auto"
        if let d = defaults.data(forKey: "style"), let st = try? JSONDecoder().decode(StyleFlags.self, from: d) { style = st }
        // Dragging an edge used to turn the golden ratio off for good: back on, once.
        if !defaults.bool(forKey: "goldenRatioRestored") {
            defaults.set(true, forKey: "goldenRatioRestored")
            style.proporcion = true
        }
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
        // The old key held the old default, 900, even if it was never touched.
        let oldWidth = defaults.object(forKey: "terminalMaxWidth") as? Double
        terminalMaxWidth = defaults.object(forKey: "terminalWidthLimit") as? Double ?? (oldWidth == 900 ? 0 : oldWidth ?? 0)
        showRightPanel = defaults.object(forKey: "showRightPanel") as? Bool ?? false
        terminalFontSize = defaults.object(forKey: "terminalFontSize") as? Double ?? 13
        terminalLineSpacing = defaults.object(forKey: "terminalLineSpacing2") as? Double ?? 1.32
        places = defaults.dictionary(forKey: "runPlaces") as? [String: String] ?? [:]
        agents = defaults.dictionary(forKey: "runAgents") as? [String: String] ?? [:]
        remoteHost = defaults.string(forKey: "remoteHost") ?? ""
        remoteDisks = (defaults.dictionary(forKey: "remoteDisks") as? [String: [String: String]] ?? [:]).mapValues { RemoteDisk(folder: $0["folder"] ?? "", command: $0["command"] ?? "") }
        if let d = defaults.data(forKey: "remoteSessions"), let list = try? JSONDecoder().decode([RemoteSession].self, from: d) {
            // A cloud one without address was never created.
            remotes = Dictionary(list.filter { !$0.isCloud || $0.url != nil }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
        claudePathOverride = defaults.string(forKey: "claudePath") ?? ""
        useCursorRecents = defaults.object(forKey: "useCursorRecents") as? Bool ?? true
        serverTrusts = defaults.bool(forKey: "serverTrusts")
        localModels = defaults.dictionary(forKey: "localModels") as? [String: String] ?? [:]
        serverCopies = defaults.object(forKey: "serverCopies") as? Bool ?? true
        serverClones = defaults.object(forKey: "serverClones") as? Bool ?? true
        useCursorArchive = defaults.object(forKey: "useCursorArchive") as? Bool ?? true
        projectKinds = (defaults.dictionary(forKey: "projectKinds") as? [String: String] ?? [:]).compactMapValues(ProjectKind.init)
        hidingPersonal = defaults.bool(forKey: "hidingPersonal")
        leaveHiddenProject()
        let savedScale = defaults.double(forKey: "fontScale")
        fontScale = savedScale > 0 ? savedScale : 1
        foldedGroups = Set(defaults.stringArray(forKey: "foldedGroups") ?? [])
        if let d = defaults.data(forKey: "recentlyEnded") { recentlyEnded = (try? JSONDecoder().decode([EndedSession].self, from: d)) ?? [] }
        ShellEnv.preload()
        refresh()
        remindCut()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { AppStore.shared.refresh() }
        }
        RunLoop.main.add(timer!, forMode: .common)
        // `open -a Hypercoder --args --new-session` opens a new session in the current project.
        if CommandLine.arguments.contains("--new-session") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { AppStore.shared.newSession() } }
        }
    }

    private func save() {
        defaults.set(projects.map(\.path), forKey: "projects")
        defaults.set(currentPath, forKey: "currentPath")
        defaults.set(selection, forKey: "selection")
    }

    // MARK: Personal projects, which one button hides (at the office, sharing the screen…)

    /// What you said each project is, by normalized path.
    private(set) var projectKinds: [String: ProjectKind] = [:] { didSet { defaults.set(projectKinds.mapValues(\.rawValue), forKey: "projectKinds") } }
    /// Only the work projects are in sight. It lasts across launches, so nothing personal comes back by itself.
    private(set) var hidingPersonal = false { didSet { defaults.set(hidingPersonal, forKey: "hidingPersonal") } }

    func kind(of project: String) -> ProjectKind? { projectKinds[normPath(project)] }

    func setKind(_ k: ProjectKind, of project: String) {
        projectKinds[normPath(project)] = k
        leaveHiddenProject()
        updateBadge()
    }

    /// Whether a folder (a project or one inside it) must not be seen now.
    func isHidden(_ folder: String) -> Bool { hidingPersonal && ProjectKind.of(folder, kinds: projectKinds) != .work }

    /// The projects in sight.
    var shownProjects: [Project] { hidingPersonal ? projects.filter { !isHidden($0.path) } : projects }

    /// Sessions go on working while hidden.
    func toggleHidingPersonal() {
        if !hidingPersonal, !projects.contains(where: { kind(of: $0.path) == .work }) {
            let a = NSAlert()
            a.messageText = tr("First say which projects are for work")
            a.informativeText = tr("Right-click a project → “Project type”. When personal ones are hidden only work projects are shown; those without a type are hidden too.")
            a.runModal()
            return
        }
        hidingPersonal.toggle()
        if hidingPersonal {
            showPicker = false
            showTasks = false
            ReviewStore.shared.isShown = false; ProjectCreator.shared.isShown = false
            snoozeTarget = nil
            showMemoryList = false
            // Those already on screen or in the Notification Center may name a personal session.
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            leaveHiddenProject()
        }
        updateBadge()
        tick += 1
    }

    /// With a hidden project open, goes to the first one in sight.
    private func leaveHiddenProject() {
        if let p = currentPath, !isHidden(p) { return }
        let from = currentPath
        currentPath = shownProjects.first?.path
        if currentPath != from { ActivityLog.write("project", project: currentPath ?? "-", "via=hidden", "from=\(from ?? "-")") }
        defaults.set(currentPath, forKey: "currentPath")
        if let p = currentPath { rescan(p) }
    }

    private func updateBadge() {
        let n = attention.filter { id in !DayStore.shared.isSnoozed(id) }.filter { id in !hidingPersonal || !isHidden(terminals[id]?.project ?? "") }.count
        NSApp?.dockTile.badgeLabel = n == 0 ? nil : "\(n)"
    }

    /// A new project: asks what it is, if you use this.
    private func askKind(of path: String) {
        guard !projectKinds.isEmpty, kind(of: path) == nil else { return }
        let guess = ProjectKind.guess(path)
        let a = NSAlert()
        a.messageText = tr("Is “\((path as NSString).lastPathComponent)” personal or for work?")
        a.informativeText = tr("It lets one button hide the personal ones. Right-click the project to change it.")
        for k in [guess, guess == .work ? .personal : .work] { a.addButton(withTitle: k.label) }
        a.addButton(withTitle: tr("Later"))
        switch a.runModal() {
        case .alertFirstButtonReturn: setKind(guess, of: path)
        case .alertSecondButtonReturn: setKind(guess == .work ? .personal : .work, of: path)
        default: break
        }
    }

    // MARK: Order of the projects: the last one opened or worked on, first

    /// When each project was last opened here or had activity in its sessions.
    @ObservationIgnored private(set) var lastUse: [String: Double] = [:]
    @ObservationIgnored private(set) var opens = ProjectOpens(since: Date()) { didSet { defaults.set(try? JSONEncoder().encode(opens), forKey: "projectOpens") } }
    @ObservationIgnored private var visit: (project: String, since: Date, counted: Bool)?
    /// With the mouse over them the projects stay still, so none moves away from under a click.
    @ObservationIgnored var pointingAtProjects = false

    /// Last activity (seconds since 1970) of a project's sessions. A live session counts when it starts or ends
    /// a turn, not at every line it writes, or two projects working at once would keep swapping places.
    nonisolated static func lastActivity(of project: String, scanned: [ScannedSession], live: [LiveInfo]) -> Double {
        // Without a message since it was opened, its status only says when: reopening them all at launch isn't activity.
        let used = live.filter { $0.promptedAt > 0 && !$0.isAutomatic }
        let ids = Set(used.map(\.sessionId))
        let turns = used.filter { isInside($0.cwd, project) }.map { max($0.promptedAt, $0.statusUpdatedAt) / 1000 }
        let files = scanned.filter { !ids.contains($0.id) }.map(\.modified.timeIntervalSince1970)
        return max(turns.max() ?? 0, files.max() ?? 0)
    }

    /// The most recent first; the rest keep their order.
    nonisolated static func ordered(_ paths: [String], by lastUse: [String: Double]) -> [String] {
        paths.enumerated().sorted {
            let a = lastUse[$0.element] ?? 0, b = lastUse[$1.element] ?? 0
            return a == b ? $0.offset < $1.offset : a > b
        }.map(\.element)
    }

    private func orderProjects() {
        var use = lastUse
        for p in projects { use[p.path] = max(use[p.path] ?? 0, Self.lastActivity(of: p.path, scanned: scanned[p.path] ?? [], live: live)) }
        // Opening a project counts after a few seconds in it: passing through with ⌘W doesn't change the order.
        if let cur = currentPath {
            if visit?.project != cur { visit = (cur, Date(), false) }
            if let v = visit, !v.counted, Date().timeIntervalSince(v.since) >= 4 {
                use[cur] = Date().timeIntervalSince1970
                visit?.counted = true
            }
        }
        if use != lastUse { lastUse = use; defaults.set(use, forKey: "projectLastUse") }
        guard !pointingAtProjects else { return }
        let old = projects.map(\.path), new = Self.ordered(old, by: use)
        guard new != old else { return }
        let byPath = Dictionary(projects.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        withAnimation(style.movimiento ? .easeInOut(duration: 0.25) : nil) { projects = new.compactMap { byPath[$0] } }
        save()
    }

    var currentProject: Project? { projects.first { $0.path == currentPath } }

    // MARK: Periodic refresh

    func refresh() {
        let published = scanner.liveSessions(), pids = Set(published.map(\.pid))
        // Claude publishes nothing until its opening questions (trust this folder, new MCP server) are answered.
        let stuck = terminals.values.compactMap { $0.openingQuestion(published: pids) }.sorted { $0.pid < $1.pid }
        let lv = published + stuck + terminals.values.filter { $0.running && ($0.kind != .claude || $0.remote != nil) }.map(\.liveInfo).sorted { $0.pid < $1.pid }
        if lv != live {
            // Sessions that disappear are kept for a while as "recently closed".
            let now = Set(lv.map(\.sessionId))
            for old in live where !old.isAutomatic && old.host == nil && hasConversation(old) && sleeping[old.sessionId] == nil && !now.contains(old.sessionId) && !recentlyEnded.contains(where: { $0.info.sessionId == old.sessionId }) {
                recentlyEnded.insert(EndedSession(info: old, at: Date()), at: 0)
            }
            live = lv
            // Someone opened a sleeping session elsewhere: it's awake there.
            for (id, z) in sleeping where lv.contains(where: { $0.sessionId == id && $0.pid != z.pid }) && terminals[id] == nil { sleeping[id] = nil }
        }
        let ended = EndedSession.recent(recentlyEnded, open: Set(live.map(\.sessionId)))
        if ended != recentlyEnded { recentlyEnded = ended }
        if !taskDrafts.isEmpty { deliverTaskDrafts() }
        if !recapAsked.isEmpty { deliverRecaps() }
        if showRightPanel { refreshIndicators() }
        if ticks % 2 == 0 { updateAttention(); unarchiveUsed(); recordWork() }
        ticks += 1
        if ticks % 4 == 0 { identifyNewSessions(); MacAccess.shared.sync(self) }
        if ticks % 4 == 0, let p = currentPath { rescan(p) }
        // The right panel lists the sessions of every project (live, asleep, just closed): read those too, so their titles are the real ones.
        if ticks % 20 == 3 {
            let folders = live.filter { !$0.isAutomatic }.map(\.cwd) + sleeping.values.map(\.cwd) + recentlyEnded.map(\.info.cwd) + cutSessions.map(\.info.cwd)
            let paths = Set(folders.map { f in projects.first { isInside(f, $0.path) }?.path ?? f })
            for p in paths where p != currentPath { rescan(p) }
        }
        if ticks % 20 == 9 { saveOpenSessions() }
        if ticks % 10 == 7 { RemoteLinks.shared.tick() }
        if ticks == 2 { restoreOpenSessions(); RemoteLinks.shared.watch(); AutoContinue.shared.plan(before: cutBefore) }
        if ticks == 12 { NightStore.shared.adopt() }
        if ticks > 8, ticks % 4 == 2 { AutoContinue.shared.tick() }
        if ticks > 16, ticks % 10 == 6 { NightStore.shared.tick() }
        if ticks > 120, ticks % 60 == 26 { DailyNotes.shared.tick() }
        if ticks == 5 { for p in projects where p.path != currentPath { rescan(p.path) } } // their last activity, to order them
        if ticks > 5, ticks % 4 == 1, NSApp.modalWindow == nil { orderProjects() }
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
        if ticks % 10 == 6 {
            updates.check(BundleStamp.read(Bundle.main.executableURL))
            if updates.available != updateAvailable { updateAvailable = updates.available }
        }
        if let id = visibleSession, let t = terminals[id] {
            t.lastUsed = Date()
            updateTurns(t)
        }
        if ticks % 10 == 3 { DayStore.shared.sample(visible: manualAt != nil || showThreads || FlowStore.shared.panel != nil ? nil : visibleSession) }
        if ticks % 600 == 4 { FaenaStore.shared.refresh() } // every 5 minutes
        if ticks % 60 == 6 { ProjectNotes.shared.refresh(all: ticks % 1200 == 6) }
        if ticks % 20 == 15 { sleepIdleSessions() }
        if ticks % 6 == 3 { reopenCodexForTheme() }
        if restartPending, ticks % 6 == 0 { restartIfReady() }
        updatePrompts()
        refreshPreviewIfNeeded()
        PhoneServer.shared.tick()
    }

    /// Passes the times of its answers to the terminal on screen; while it works, the last one isn't finished.
    private func updateTurns(_ t: TerminalSession) {
        let id = t.sessionId
        guard t.running, t.kind == .claude, t.remote == nil, !chatMode, let msgs = conversations[id] else { t.view.turns = []; return }
        let stamp = conversationStamp[id] ?? 0
        if turnsCache?.id != id || turnsCache?.stamp != stamp || turnsCache?.count != msgs.count {
            turnsCache = (id, stamp, msgs.count, FinishedTurn.from(msgs))
        }
        let all = turnsCache?.turns ?? []
        t.view.turns = state(of: id) == .working ? all.filter { $0.next != nil } : all
    }

    /// The session on screen.
    var visibleSession: String? { currentPath.flatMap { selection[$0] } }

    /// At launch, before anything is written: what was working last time and no longer is.
    private func remindCut() {
        let saved = WorkRecord.read(WorkRecord.file)
        cutSessions = saved.cutNow(live: live)
        cutBefore = saved.cut
        workRecord = saved
        guard cutSessions.contains(where: { !saved.cut.contains($0) }) else { return }
        for c in cutSessions { ActivityLog.write("session-cut", project: c.info.cwd, "id=\(c.info.sessionId)") }
        // A reminder nobody sees is no use.
        showRightPanel = true
        foldedGroups.remove("cut")
    }

    /// Keeps on disk what is working now: when that changes and, meanwhile, every 30 s. `last`: quitting, so write it before going.
    func recordWork(last: Bool = false) {
        guard let before = workRecord else { return }
        let left = WorkRecord.pending(cutSessions, live: live)
        if left != cutSessions { cutSessions = left }
        let now = Date()
        let working = live.filter { WorkRecord.isWorking($0) && hasConversation($0) }.map { CutSession(info: $0, title: title(of: $0), at: now) }
        let same = before.cut == left && before.working.map(\.info.sessionId) == working.map(\.info.sessionId)
        guard last || !same || (!working.isEmpty && now.timeIntervalSince(workWritten) >= 30) else { return }
        let record = WorkRecord(working: working, cut: left)
        workRecord = last ? nil : record // closing the sessions must not erase it
        workWritten = now
        if !same, ticks > 9 { saveOpenSessions() } // so one started a moment ago comes back too
        let file = WorkRecord.file
        if last { workQueue.sync { record.write(to: file) } } else { workQueue.async { record.write(to: file) } }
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

    /// Marks "waiting for you" when a session open here finishes a turn or stops to ask for something.
    private func updateAttention() {
        for (id, t) in terminals where t.running {
            guard let info = live.first(where: { $0.pid == t.pid }) else { continue }
            if NightStore.shared.isWorking(id) { handledPrompt[id] = info.promptedAt; lastStatus[id] = "idle"; continue }
            let before = lastStatus[id]
            lastStatus[id] = info.status
            guard let handled = handledPrompt[id] else {
                handledPrompt[id] = info.promptedAt  // first time we see it: don't notify about earlier turns
                continue
            }
            let stoppedWorking = before == "busy" && info.status != "busy"
            let finishedTurn = info.status != "busy" && info.promptedAt > handled && info.statusUpdatedAt >= info.promptedAt
            guard stoppedWorking || finishedTurn else { continue }
            handledPrompt[id] = info.promptedAt
            let viewing = NSApp.isActive && currentPath == t.project && selection[t.project] == id || PhoneServer.shared.isWatching(id)
            if !viewing {
                attention.insert(id)
                if !DayStore.shared.isSnoozed(id) { notify(sessionId: id, project: t.project) }
            }
        }
        updateBadge()
    }

    // MARK: Sidebar rows

    func state(of id: String) -> RowState {
        if sleeping[id] != nil { return .asleep }
        if let t = terminals[id], t.running {
            if attention.contains(id) { return .waiting }
            let st = live.first { $0.pid == t.pid }?.status
            return st == "busy" || NightStore.shared.isWorking(id) ? .working : .idleHere
        }
        let ours = ourPids()
        if let l = live.first(where: { $0.sessionId == id && !ours.contains($0.pid) }) {
            return .elsewhere(l.placeLabel, busy: l.status == "busy")
        }
        return .archived
    }

    /// The title the left list shows: the one you gave it, then Claude's, then the prompts.
    func title(of s: ScannedSession) -> String { Self.title(of: s, live: live.first { $0.sessionId == s.id }) }

    nonisolated static func title(of s: ScannedSession, live: LiveInfo?) -> String {
        let userName: String? = live?.nameSource == "user" ? live?.name : nil
        let autoName: String? = live?.nameSource == "auto" ? live?.name : nil
        let lastPrompt = s.lastPrompt.map { shortTitle($0) }
        let candidates: [String?] = [s.customTitle, userName, s.aiTitle, autoName, lastPrompt, s.firstPrompt]
        return candidates.compactMap { $0 }.first ?? tr("Session \(String(s.id.prefix(8)))")
    }

    /// Same title as the left list for any session already read from disk, so both panels agree;
    /// otherwise the live name Claude gave it.
    func title(forSession id: String, liveName: String?) -> String {
        if let r = remotes[id] { return r.title ?? tr("New Session") }
        return scannedTitle(id) ?? liveName ?? tr("Session \(String(id.prefix(8)))")
    }

    func title(of l: LiveInfo) -> String {
        // Opened here and without messages yet: the left list calls it this way too.
        if runsHere(l), l.nameSource != "user", scannedTitle(l.sessionId) == nil { return tr("New Session") }
        return title(forSession: l.sessionId, liveName: l.name)
    }

    /// Since when it is stopped (ms since 1970). Reopening a session isn't using it: until you write in it, its last message counts.
    func idleSince(_ l: LiveInfo) -> Double { Self.idleSince(l, lastMessage: scannedDate(l.sessionId)) }
    nonisolated static func idleSince(_ l: LiveInfo, lastMessage: Date?) -> Double {
        guard l.promptedAt <= 0, let lastMessage else { return l.statusUpdatedAt }
        return min(l.statusUpdatedAt, lastMessage.timeIntervalSince1970 * 1000)
    }

    /// Without messages there is nothing to go back to.
    private func hasConversation(_ l: LiveInfo) -> Bool {
        scannedTitle(l.sessionId) != nil || l.agent == .claude && file(of: l.sessionId, in: l.cwd) != nil
    }

    /// Date of its last message, once its project has been read.
    func scannedDate(_ id: String) -> Date? {
        for list in scanned.values {
            if let s = list.first(where: { $0.id == id }) { return s.modified }
        }
        return nil
    }

    func scannedTitle(_ id: String) -> String? {
        if let r = remotes[id] { return r.title }
        for list in scanned.values {
            if let s = list.first(where: { $0.id == id }) { return title(of: s) }
        }
        return nil
    }

    func rows(for project: String) -> (active: [SessionRow], archived: [SessionRow]) {
        let ours = ourPids()
        var seen = Set<String>()
        var rows: [SessionRow] = []
        for s in scanned[project] ?? [] {
            seen.insert(s.id)
            rows.append(SessionRow(id: s.id, title: title(of: s), cwd: s.cwd, modified: s.modified, file: s.file, state: state(of: s.id), kind: s.kind ?? .claude))
        }
        // On another machine.
        for r in remotes.values where r.project == project {
            seen.insert(r.id)
            rows.append(SessionRow(id: r.id, title: r.title ?? tr("New Session"), cwd: project, modified: r.modified, file: nil, state: state(of: r.id), kind: r.kind, host: r.host))
        }
        // Open here but with no file yet (new session without messages).
        for (id, t) in terminals where t.project == project && !seen.contains(id) {
            seen.insert(id)
            rows.append(SessionRow(id: id, title: tr("New Session"), cwd: t.cwd, modified: Date(), file: nil, state: state(of: id), kind: t.kind))
        }
        // Live elsewhere but with no file yet.
        for l in live where isInside(l.cwd, project) && !seen.contains(l.sessionId) && !ours.contains(l.pid) && !l.isAutomatic {
            seen.insert(l.sessionId)
            rows.append(SessionRow(id: l.sessionId, title: l.name ?? tr("Session \(String(l.sessionId.prefix(8)))"), cwd: l.cwd, modified: Date(), file: nil, state: state(of: l.sessionId)))
        }
        // First the ones that came back today; the snoozed ones, last.
        let day = DayStore.shared, back = day.returned
        func place(_ r: SessionRow) -> Int { back[r.id] != nil ? 0 : day.isSnoozed(r.id) ? 2 : 1 }
        rows.sort { (place($0), $1.modified) < (place($1), $0.modified) }
        // Same as Cursor: main list by last activity; the ones you archived in Cursor go apart
        // (unless they're open right now). Those archived here go apart unless open here.
        return (rows.filter { !isArchivedRow($0) }, rows.filter(isArchivedRow))
    }

    private func isArchivedRow(_ r: SessionRow) -> Bool {
        Self.isArchived(r, here: localArchived, inCursor: cursorArchived.subtracting(reopened), runningHere: isOpenHere(r.id))
    }

    nonisolated static func isArchived(_ r: SessionRow, here: Set<String>, inCursor: Set<String>, runningHere: Bool) -> Bool {
        if here.contains(r.id) { return !runningHere }
        return !r.state.isActive && inCursor.contains(r.id)
    }

    /// Open in this app, even if asleep.
    private func isOpenHere(_ id: String) -> Bool { terminals[id]?.running == true || sleeping[id] != nil }

    /// Archived here and not open again here: out of the right panel, as it's apart in the left one.
    func hiddenAsArchived(_ id: String) -> Bool { localArchived.contains(id) && !isOpenHere(id) }

    func isArchived(_ id: String) -> Bool { localArchived.contains(id) || (cursorArchived.contains(id) && !reopened.contains(id)) }

    // MARK: Archive and delete (right click on a session, in either panel)

    /// Hides a session in the "Archivadas" group (closing it first if it is open here).
    func archive(_ id: String) {
        guard stop(id) else { return }
        localArchived.insert(id)
        archivedAt[id] = Date().timeIntervalSince1970 * 1000
        recentlyEnded.removeAll { $0.info.sessionId == id }
        forgetCut(id)
        DayStore.shared.forgetReturned(id)
        attention.remove(id)
        tick += 1
    }

    /// Only you archive a session; writing to an archived one takes it back to the list, and it stays there when closed.
    private func unarchiveUsed() {
        for (id, t) in terminals where t.running && isArchived(id) {
            if let l = live.first(where: { $0.pid == t.pid }), Self.usedAgain(l, archivedAt: archivedAt[id]) { unarchive(id) }
        }
    }

    /// Opening it isn't enough: a click to look at it opens it.
    nonisolated static func usedAgain(_ l: LiveInfo, archivedAt: Double?) -> Bool { l.promptedAt > (archivedAt ?? 0) }

    func unarchive(_ id: String) {
        localArchived.remove(id)
        if cursorArchived.contains(id) { reopened.insert(id) }
        tick += 1
    }

    /// Open in Cursor, the terminal or another app (not here): it can't be deleted from here.
    func isOpenElsewhere(_ id: String) -> Bool {
        let ours = ourPids()
        return live.contains { $0.sessionId == id && !ours.contains($0.pid) && $0.pid != sleeping[id]?.pid }
    }

    /// The conversation file of a session in any project (Claude or Codex).
    func sessionFile(_ id: String, cwd: String?) -> URL? {
        for list in scanned.values { if let f = list.first(where: { $0.id == id })?.file { return f } }
        let fm = FileManager.default
        for dir in (try? fm.contentsOfDirectory(at: Paths.projects, includingPropertiesForKeys: nil)) ?? [] {
            let f = dir.appendingPathComponent(id + ".jsonl")
            if fm.fileExists(atPath: f.path) { return f }
        }
        return nil
    }

    /// Moves the session to the Trash (recoverable from there) after asking. Closes it first if it
    /// is open here; refuses if it is open elsewhere, because that program would keep writing to it.
    func deleteSession(_ id: String, title: String, cwd: String?) {
        if let r = remotes[id] { deleteRemote(r, title: title); return }
        if isOpenElsewhere(id) {
            let a = NSAlert()
            a.messageText = tr("This session is open somewhere else")
            a.informativeText = tr("Close it first in Cursor or in the terminal and try again.")
            a.runModal()
            return
        }
        guard let file = sessionFile(id, cwd: cwd) else {
            let a = NSAlert()
            a.messageText = tr("This session's file was not found")
            a.informativeText = tr("It may not have any messages yet.")
            a.runModal()
            return
        }
        let a = NSAlert()
        a.messageText = tr("Delete “\(title)”?")
        a.informativeText = tr("The conversation is moved to the Trash; you can recover it from there until you empty it.")
        a.alertStyle = .warning
        a.addButton(withTitle: tr("Move to Trash"))
        a.addButton(withTitle: tr("Cancel"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let wasOpen = terminals[id]?.running ?? false
        if wasOpen { guard stop(id) else { return } }
        // Give a closing session a moment to write its last lines before moving the file.
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasOpen ? 1.5 : 0)) {
            MainActor.assumeIsolated {
                let s = AppStore.shared
                do {
                    try Self.discard(file) { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
                } catch {
                    let e = NSAlert()
                    e.messageText = tr("Could not delete")
                    e.informativeText = error.localizedDescription
                    e.runModal()
                    return
                }
                s.terminals[id] = nil
                s.sleeping[id] = nil
                s.localArchived.remove(id)
                s.toReview.remove(id)
                s.recentlyEnded.removeAll { $0.info.sessionId == id }
                s.forgetCut(id)
                SessionNotes.shared.forget(id)
                s.attention.remove(id)
                for (p, sel) in s.selection where sel == id { s.selection[p] = nil }
                for p in s.scanned.keys { s.scanned[p]?.removeAll { $0.id == id } }
                s.saveOpenSessions()
                if let p = s.currentPath { s.rescan(p) }
                s.tick += 1
            }
        }
    }

    /// Throws away a conversation and, with it, the folder of the same name where Claude keeps tool results and subagents.
    nonisolated static func discard(_ file: URL, using trash: (URL) throws -> Void) throws {
        try trash(file)
        let extra = file.deletingPathExtension()
        if extra != file, FileManager.default.fileExists(atPath: extra.path) { try? trash(extra) }
    }

    func row(_ id: String, in project: String) -> SessionRow? {
        let r = rows(for: project)
        return (r.active + r.archived).first { $0.id == id }
    }

    // MARK: Projects

    /// ⌘O and the + button: open the picker with Cursor's recent projects.
    func addProjectViaPanel() { showTasks = false; ReviewStore.shared.isShown = false; ProjectCreator.shared.isShown = false; showPicker = true }

    /// Soft, well-separated hues for the project tabs, in the order they are handed out.
    static let tabHues: [Double] = [0.58, 0.07, 0.36, 0.78, 0.50, 0.95, 0.14, 0.68, 0.0, 0.25]

    /// Gives each open project without a color (or sharing one with an earlier tab) the first
    /// palette slot that no other open project uses, so open tabs never share a shade.
    func assignTabColors() {
        var colors = tabColors
        var used = Set<Int>()
        var pending: [String] = []
        for p in projects {   // keep existing colors unless an earlier tab already has it
            if let slot = colors[p.path], !used.contains(slot) { used.insert(slot) } else { pending.append(p.path) }
        }
        for path in pending {
            let slot = (0..<Self.tabHues.count).first { !used.contains($0) } ?? used.count % Self.tabHues.count
            colors[path] = slot; used.insert(slot)
        }
        if colors != tabColors { tabColors = colors }
    }

    func tint(for project: Project) -> Color {
        let slot = tabColors[project.path] ?? 0
        return Color(hue: Self.tabHues[slot % Self.tabHues.count], saturation: 0.55, brightness: 0.85)
    }

    /// Pick any folder with the macOS open panel.
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = tr("Add")
        panel.message = tr("Choose the project folder")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { addProject(url.path, via: "folder") }
    }

    func addProject(_ path: String, via: String) {
        let p = normPath(path)
        if !projects.contains(where: { normPath($0.path) == p }) {
            projects.append(Project(path: p))
            save()
            askKind(of: p)
        }
        select(project: p, via: via)
    }

    /// `via`: what took you there, for the activity log.
    func select(project path: String, via: String) {
        guard !isHidden(path) else { ActivityLog.write("project-hidden", project: path, "via=\(via)"); return }
        if path != currentPath {
            ActivityLog.write("project", project: path, "via=\(via)", "from=\(currentPath ?? "-")")
            if ProjectOpens.counts(via: via) { opens.times[normPath(path), default: 0] += 1 }
        }
        currentPath = path
        manualAt = nil
        if let id = selection[path] { attention.remove(id) }
        save()
        rescan(path)
        refreshPreviewIfNeeded()
        wakeVisible()
    }

    func selectProject(index: Int) {
        guard shownProjects.indices.contains(index) else { return }
        select(project: shownProjects[index].path, via: "number")
    }

    func close(project: Project) {
        let open = terminals.values.filter { $0.project == project.path && $0.running }
        if !open.isEmpty {
            let a = NSAlert()
            a.messageText = tr("Close \(project.name)?")
            a.informativeText = tr("It has \(open.count == 1 ? tr("1 session open") : tr("\(open.count) sessions open")) here. They will be closed; the conversations are not lost.")
            a.addButton(withTitle: tr("Close Project"))
            a.addButton(withTitle: tr("Cancel"))
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        for t in terminals.values where t.project == project.path { t.stop(); terminals[t.sessionId] = nil }
        sleeping = sleeping.filter { $0.value.project != project.path }
        projects.removeAll { $0.path == project.path }
        if currentPath == project.path {
            currentPath = shownProjects.first?.path
            ActivityLog.write("project", project: currentPath ?? "-", "via=closed", "from=\(project.path)")
        }
        save()
    }

    /// ⌘W / ⌘⇧W: go to the next or previous project, wrapping around.
    func cycleProject(back: Bool) {
        let projects = shownProjects
        guard projects.count > 1, let cur = currentPath,
              let i = projects.firstIndex(where: { $0.path == cur }) else { return }
        let n = projects.count
        select(project: projects[(i + (back ? n - 1 : 1)) % n].path, via: "next-project")
    }

    /// ⌃Tab / ⌃⇧Tab: go to the project's next or previous session, wrapping around.
    /// Cycles through the active ones; if there are none, through all.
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

    // MARK: Sessions

    /// Section of the manual shown in the center, instead of the session; nil: closed.
    var manualAt: String?
    /// Where you left it.
    var manualLast: String?
    var manualScale = UserDefaults.standard.object(forKey: "manualScale") as? Double ?? 1 { didSet { defaults.set(manualScale, forKey: "manualScale") } }
    /// Text of the list of changes; while you don't touch it, like the chat's.
    var changelogScale = UserDefaults.standard.object(forKey: "changelogScale") as? Double ?? UserDefaults.standard.object(forKey: "fontScale") as? Double ?? 1 { didSet { defaults.set(changelogScale, forKey: "changelogScale") } }
    /// The card that explains a button when the mouse rests on it, and after how many seconds.
    var explainsButtons = UserDefaults.standard.object(forKey: "explainsButtons") as? Bool ?? true { didSet { defaults.set(explainsButtons, forKey: "explainsButtons") } }
    var explainAfter = UserDefaults.standard.object(forKey: "explainAfter") as? Double ?? 4 { didSet { defaults.set(explainAfter, forKey: "explainAfter") } }

    /// The project's threads, in the center instead of the session.
    private(set) var showThreads = false
    func toggleThreads() {
        showThreads = !showThreads || FlowStore.shared.panel != nil || manualAt != nil
        FlowStore.shared.panel = nil
    }

    func select(session id: String?, in project: String) {
        selection[project] = id
        showThreads = false
        FlowStore.shared.panel = nil
        if let id { attention.remove(id) }
        // Closed terminals that are no longer shown are released.
        for (k, t) in terminals where !t.running && k != id { terminals[k] = nil }
        save()
        refreshPreviewIfNeeded()
        updateBadge()
        wakeVisible()
    }

    /// Click in the session list: selects it and opens it right away. If it is running somewhere else
    /// it only shows its messages, because two copies at once could lose some.
    func clicked(_ id: String, in project: String) {
        FlowStore.shared.panel = nil
        showThreads = false
        if selection[project] != id { select(session: id, in: project) }
        guard remotes[id]?.isCloud != true, terminals[id]?.running != true, sleeping[id] == nil, !isOpenElsewhere(id),
              let row = row(id, in: project) else { return }
        launch(id: id, project: project, cwd: row.cwd, resume: true, kind: row.kind)
    }

    func open(_ row: SessionRow, project: String) {
        if let r = remotes[row.id], r.isCloud {
            select(session: row.id, in: project)
            if let u = r.url.flatMap(URL.init) { NSWorkspace.shared.open(u) }
            return
        }
        if let t = terminals[row.id], t.running { select(session: row.id, in: project); return }
        if case .elsewhere(let place, _) = row.state {
            let a = NSAlert()
            a.messageText = tr("This session is open in \(place)")
            a.informativeText = tr("If you open it here as well, the two copies can overwrite each other and lose messages. The safe option is to close it there first.")
            a.addButton(withTitle: tr("Cancel"))
            a.addButton(withTitle: tr("Open Here Anyway"))
            guard a.runModal() == .alertSecondButtonReturn else { return }
        }
        launch(id: row.id, project: project, cwd: row.cwd, resume: true, kind: row.kind)
    }

    /// Without `kind`, the agent chosen for this project.
    func newSession(_ chosen: AgentKind? = nil) {
        guard let project = currentPath else { addProjectViaPanel(); return }
        let kind = chosen ?? agent(for: project)
        switch place(for: project) {
        case .ssh(let host): newSession(kind, on: host); return
        case .cloud where Cloud.supports(kind):
            if let task = askTask(kind) { startInCloud(kind, task: task, project: project) }
            return
        default: break // Codex has no cloud from here: this Mac
        }
        guard isInstalled(kind) else { return }
        launch(id: UUID().uuidString.lowercased(), project: project, cwd: project, resume: false, kind: kind)
    }

    // MARK: Sessions on another machine

    /// Machines for those sessions, as you would write them after `ssh`, separated by commas; empty: none.
    var remoteHost = "" { didSet { defaults.set(remoteHost, forKey: "remoteHost") } }
    var remoteHosts: [String] { Remote.hosts(remoteHost) }
    /// Where each of them is seen on this Mac.
    var remoteDisks: [String: RemoteDisk] = [:] {
        didSet { defaults.set(remoteDisks.mapValues { ["folder": $0.folder, "command": $0.command] }, forKey: "remoteDisks") }
    }
    /// Whether new sessions on a server take your rules, skills and memory, and clone the project.
    /// Off until you choose it: with it, the agents don’t ask before using a session’s folder on a server.
    var serverTrusts = false { didSet { defaults.set(serverTrusts, forKey: "serverTrusts") } }
    var serverCopies = true { didSet { defaults.set(serverCopies, forKey: "serverCopies") } }
    var serverClones = true { didSet { defaults.set(serverClones, forKey: "serverClones") } }
    private func serverSetup(_ r: RemoteSession) -> [String] {
        let s = ServerSetup(id: r.id, host: r.host, project: r.project, folder: r.dir, copies: serverCopies && r.kind == .claude, clones: serverClones)
        guard s.copies || s.clones, let me = Bundle.main.executablePath, let d = try? JSONEncoder().encode(s) else { return [] }
        return [me, ServerSetup.flag, d.base64EncodedString()]
    }
    func addRemoteHost(_ h: String) {
        guard Remote.isValidHost(h), !remoteHosts.contains(h) else { return }
        remoteHost = (remoteHosts + [h]).joined(separator: ", ")
    }
    func removeRemoteHost(_ h: String) { remoteHost = remoteHosts.filter { $0 != h }.joined(separator: ", ") }
    private(set) var remotes: [String: RemoteSession] = [:] {
        didSet { if let d = try? JSONEncoder().encode(Array(remotes.values)) { defaults.set(d, forKey: "remoteSessions") } }
    }

    /// Claude's path: the one in Settings or your terminal's.
    var claudeProgram: String {
        let custom = claudePathOverride.trimmingCharacters(in: .whitespaces)
        return !custom.isEmpty && FileManager.default.isExecutableFile(atPath: custom) ? custom : ShellEnv.get().claude
    }

    /// Where new sessions of each project run (`RunPlace`), as last chosen.
    var places: [String: String] = [:] { didSet { defaults.set(places, forKey: "runPlaces") } }
    func place(for project: String) -> RunPlace {
        let p = places[project].flatMap(RunPlace.init) ?? .mac
        guard case .ssh(let host) = p else { return p }
        if host.isEmpty { return remoteHosts.first.map { .ssh($0) } ?? .mac }
        return remoteHosts.contains(host) ? p : .mac
    }

    /// Agent of each project's new sessions (`AgentKind`), as last chosen.
    var agents: [String: String] = [:] { didSet { defaults.set(agents, forKey: "runAgents") } }
    func agent(for project: String) -> AgentKind {
        let k = agents[project].flatMap(AgentKind.init) ?? .claude
        // Local models are only on servers.
        return k == .local && place(for: project).host?.isEmpty != false ? .claude : k
    }
    /// Local model last chosen on each server.
    var localModels: [String: String] = [:] { didSet { defaults.set(localModels, forKey: "localModels") } }
    /// The one ⌘N starts.
    var newSessionAgent: AgentKind { currentPath.map { agent(for: $0) } ?? .claude }

    /// Everywhere a session can run.
    var runPlaces: [RunPlace] { [.mac] + remoteHosts.map { .ssh($0) } + [.cloud] }
    /// Where ⌘N starts it; Codex has no cloud from here.
    var newSessionPlace: RunPlace {
        let p = currentPath.map { place(for: $0) } ?? .mac
        return p == .cloud && !Cloud.supports(newSessionAgent) ? .mac : p
    }
    /// Starts one and keeps the choice for the project's next ones.
    func newSession(_ kind: AgentKind, at place: RunPlace) {
        guard let project = currentPath else { addProjectViaPanel(); return }
        agents[project] = kind.rawValue
        places[project] = place.rawValue
        newSession()
    }

    /// Where a new session of that agent would run: nil = this Mac, empty = the cloud.
    func newSessionHost(_ kind: AgentKind) -> String? {
        let p = currentPath.map { place(for: $0) } ?? .mac
        return p == .cloud && !Cloud.supports(kind) ? nil : p.host
    }

    /// What to run in a terminal instead of the agent (creating a cloud session, bringing one here).
    @ObservationIgnored private var commands: [String: TerminalCommand] = [:]

    func startInCloud(_ kind: AgentKind, task: String, project: String, title: String? = nil, session: String? = nil) {
        let id = UUID().uuidString.lowercased()
        remotes[id] = RemoteSession(id: id, project: project, host: "", kind: kind, light: terminalIsLight,
                                    title: title ?? String(task.replacingOccurrences(of: "\n", with: " ").prefix(60)))
        commands[id] = Cloud.create(kind, task: task, session: session, claude: claudeProgram)
        launch(id: id, project: project, cwd: project, resume: false, kind: kind)
    }

    /// The program that creates a cloud session ended: keep its address or, if it failed, leave its message on screen.
    private func cloudCreated(_ t: TerminalSession) {
        guard let c = Cloud.created(t.output) else { return }
        remotes[t.sessionId]?.url = c.url
        if let title = c.title { remotes[t.sessionId]?.title = title }
        remotes[t.sessionId]?.modified = Date()
        commands[t.sessionId] = nil
        terminals[t.sessionId] = nil
        tick += 1
    }

    /// Copies a cloud conversation (and its branch) to this Mac and opens it.
    func bringHere(_ r: RemoteSession) {
        guard let url = r.url else { return }
        let id = UUID().uuidString.lowercased()
        commands[id] = TerminalCommand(path: claudeProgram,
                                       args: ["--teleport", Cloud.sessionId(url), "--settings", "{\"theme\":\"\(resolvedClaudeTheme)\"}"], opensSession: true)
        launch(id: id, project: r.project, cwd: r.project, resume: false)
    }

    func scannedSession(_ id: String) -> ScannedSession? {
        for list in scanned.values { if let s = list.first(where: { $0.id == id }) { return s } }
        return nil
    }

    func projectPath(of s: ScannedSession) -> String { projects.first { isInside(s.cwd, $0.path) }?.path ?? s.cwd }

    func continueInCloud(_ s: ScannedSession) {
        let kind = s.kind ?? .claude, name = title(of: s)
        let draft = kind == .claude ? Cloud.handoff(title: name, messages: scanner.queue.sync { scanner.preview(file: s.file) }) : tr("Go on where you left off.")
        guard let task = askTask(kind, prefill: draft) else { return }
        startInCloud(kind, task: task, project: projectPath(of: s), title: name, session: kind == .cursor ? s.id : nil)
    }

    /// Copies a conversation to the other machine and goes on with it there.
    func continueOnHost(_ s: ScannedSession, host: String) {
        let project = projectPath(of: s)
        DispatchQueue.global(qos: .userInitiated).async {
            let mine = ServerSetup.pending(project)
            DispatchQueue.main.async { MainActor.assumeIsolated { AppStore.shared.continueOnHost(s, host: host, ask: true, mine: mine) } }
        }
    }
    func continueOnHost(_ s: ScannedSession, host: String, ask: Bool, mine: (branch: String, uncommitted: Int, unpushed: Int)? = nil) {
        let name = title(of: s)
        if ask {
            var text = [tr("The conversation is copied and goes on there. The one on this Mac is closed, not deleted.")]
            if !serverClones || mine == nil { text.append(tr("The project's files aren't copied: its folder there is a different one.")) }
            else {
                text.append(tr("The project is cloned there from its repository, unless it already has a folder there."))
                if let mine, let p = BringBack.pending(mine.uncommitted, mine.unpushed) { text.append(tr("⚠️ Only on this Mac: \(p). To have it there, cancel, commit and push.")) }
            }
            let a = NSAlert()
            a.messageText = tr("Continue “\(name)” on \(host)?")
            a.informativeText = text.joined(separator: "\n\n")
            a.addButton(withTitle: tr("Continue"))
            a.addButton(withTitle: tr("Cancel"))
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        let kind = s.kind ?? .claude, project = projectPath(of: s)
        let data: Data, id: String, receive: (RemoteSession) -> String
        do {
            if kind == .claude {
                let f = try scanner.queue.sync { try Scanner.forked(file: s.file, atUserUuid: nil, title: name) }
                (id, data) = (f.id, f.data)
                receive = { Remote.receive($0, claudeId: f.id) }
            } else if kind == .cursor {
                let new = UUID().uuidString.lowercased()
                (id, data) = (new, try CursorMove.pack(id: s.id, as: new, said: s.file, title: name))
                receive = { CursorMove.receive($0.dir, id: new) }
            } else {
                guard let r = s.file.path.range(of: "/.codex/sessions/") else { return }
                (id, data) = (UUID().uuidString.lowercased(), try Data(contentsOf: s.file))
                receive = { Remote.receive($0, codexId: s.id, path: String(s.file.path[r.upperBound...])) }
            }
        } catch {
            let e = NSAlert(); e.messageText = tr("Couldn't copy to \(host)"); e.informativeText = (error as? BringBack.Failure)?.text ?? error.localizedDescription; e.runModal()
            return
        }
        let r = RemoteSession(id: id, project: project, host: host, kind: kind, light: terminalIsLight, title: name, named: true,
                              folder: Remote.sessionFolder(project: project, id: id), fresh: true)
        Remote.run("/usr/bin/ssh", Remote.sshOptions + ["-o", "BatchMode=yes", host, receive(r)], input: data) { out in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let store = AppStore.shared
                    guard out != nil else {
                        let e = NSAlert()
                        e.messageText = tr("Couldn't copy to \(host)")
                        e.informativeText = tr("Check the connection (does it need a VPN?) and try again.")
                        e.runModal()
                        return
                    }
                    store.stop(s.id)
                    store.remotes[id] = r
                    store.launch(id: id, project: project, cwd: project, resume: true, kind: kind)
                }
            }
        }
    }

    /// The other way: a conversation of a server goes on here.
    func continueHere(_ r: RemoteSession, ask: Bool = true) {
        guard !r.isCloud else { return }
        let project = r.project
        DispatchQueue.global(qos: .userInitiated).async {
            let found = BringBack.ask("look", r).flatMap(BringBack.parse)
            let branch = ServerSetup.git(project, ["symbolic-ref", "--short", "HEAD"])
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let store = AppStore.shared
                    guard let there = found?.there else { store.notBrought(r, tr("Its conversation was not found, or there is no connection (does it need a VPN?).")); return }
                    guard !there.working else { store.notBrought(r, tr("It is working or waiting for your permission there. Try again when it finishes.")); return }
                    guard FileManager.default.fileExists(atPath: project) else { store.notBrought(r, tr("The project's folder is not on this Mac.")); return }
                    if ask {
                        let a = NSAlert()
                        a.messageText = tr("Continue “\(r.title ?? tr("New Session"))” on this Mac?")
                        a.informativeText = BringBack.question(there, host: r.host, branchHere: branch)
                        a.addButton(withTitle: tr("Continue"))
                        a.addButton(withTitle: tr("Cancel"))
                        guard a.runModal() == .alertFirstButtonReturn else { return }
                    }
                    store.takeHere(r)
                }
            }
        }
    }

    private func takeHere(_ r: RemoteSession) {
        let title = r.title ?? tr("New Session"), project = r.project
        DispatchQueue.global(qos: .userInitiated).async {
            var id: String?, failed = tr("Check the connection (does it need a VPN?) and try again.")
            if let (there, d) = BringBack.ask("take", r).flatMap(BringBack.parse) {
                if there.working { failed = tr("It is working or waiting for your permission there. Try again when it finishes.") } else {
                    do {
                        if r.kind == .cursor { id = try CursorMove.save(d, there: there, project: project, title: title) } else {
                            let c = try BringBack.copy(d, kind: r.kind, there: there, project: project, title: title)
                            try BringBack.save(c, kind: r.kind, there: there, project: project)
                            id = c.id
                        }
                    } catch { failed = (error as? BringBack.Failure)?.text ?? error.localizedDescription }
                }
            }
            DispatchQueue.main.async { [id, failed] in
                MainActor.assumeIsolated {
                    let store = AppStore.shared
                    guard let id else { store.notBrought(r, failed); return }
                    MacAccess.shared.bringMemory(r)
                    // Closed there; opening it from the list resumes it.
                    store.stop(r.id)
                    Remote.end(r)
                    store.launch(id: id, project: project, cwd: project, resume: true, kind: r.kind)
                }
            }
        }
    }

    private func notBrought(_ r: RemoteSession, _ why: String) {
        let e = NSAlert()
        e.messageText = tr("Couldn't bring it from \(r.host)"); e.informativeText = why
        e.runModal()
    }

    func newSession(_ kind: AgentKind, on host: String) {
        guard let project = currentPath else { addProjectViaPanel(); return }
        let id = UUID().uuidString.lowercased()
        remotes[id] = RemoteSession(id: id, project: project, host: host, kind: kind, light: terminalIsLight, folder: Remote.sessionFolder(project: project, id: id), fresh: true, model: kind == .local ? localModels[host] : nil)
        launch(id: id, project: project, cwd: project, resume: false, kind: kind)
    }

    /// Name the program gives the conversation, unless you named it.
    func remoteTitle(_ title: String, for id: String) {
        guard let r = remotes[id], !r.named, r.title != title else { return }
        remotes[id]?.title = title
        tick += 1
    }

    func remoteActivity(_ id: String) { remotes[id]?.modified = Date() }

    private func renameRemote(_ r: RemoteSession) {
        let a = NSAlert()
        a.messageText = tr("Rename Session")
        let field = NSTextField(string: r.title ?? "")
        field.frame = NSRect(x: 0, y: 0, width: 320, height: 24)
        a.accessoryView = field
        a.addButton(withTitle: tr("Rename"))
        a.addButton(withTitle: tr("Cancel"))
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        remotes[r.id]?.named = !name.isEmpty
        if !name.isEmpty { remotes[r.id]?.title = name }
        tick += 1
    }

    private func deleteRemote(_ r: RemoteSession, title: String) {
        let a = NSAlert()
        a.messageText = r.isCloud ? tr("Remove “\(title)” from the list?") : tr("End “\(title)” on \(r.host)?")
        a.informativeText = r.isCloud ? tr("The session goes on in the cloud; you can archive or delete it on its web page.") : tr("Whatever it is doing stops and it disappears from this list. The conversation and its files stay on \(r.host).")
        a.alertStyle = .warning
        a.addButton(withTitle: r.isCloud ? tr("Remove") : tr("End"))
        a.addButton(withTitle: tr("Cancel"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if !r.isCloud {
            MacAccess.shared.bringMemory(r)
            Remote.end(r)
            try? FileManager.default.removeItem(atPath: ServerSetup.reports + "/\(r.id).json")
        }
        commands[r.id] = nil
        terminals[r.id]?.stop()
        terminals[r.id] = nil
        remotes[r.id] = nil
        localArchived.remove(r.id)
        toReview.remove(r.id)
        attention.remove(r.id)
        for (p, sel) in selection where sel == r.id { selection[p] = nil }
        saveOpenSessions()
        save()
        tick += 1
    }

    // MARK: Night

    /// Starts the session of a long task, or goes on with the one that was cut, without changing what you are looking at. nil: it can't.
    func startNight(_ n: NightTask, _ w: NightWay) -> String? {
        if w.host.isEmpty { guard w.agent == .claude ? !claudeProgram.isEmpty : AgentProgram.command(w.agent, id: nil, env: ShellEnv.get().env) != nil else { return nil } }
        else { guard remoteHosts.contains(w.host) else { return nil } }
        let text = NightRules.instructions(n), flags = NightRules.flags(w.agent, canEdit: n.setup.canEdit)
        if !projects.contains(where: { $0.path == n.project }) {
            // Without going to it or asking anything: you may be asleep.
            projects.append(Project(path: n.project))
            save()
        }
        if let id = n.session {
            forgetCut(id)
            sleeping[id] = nil
            if let t = terminals[id], t.running {
                // On a server it never stopped.
                if t.remote == nil { setReopening(t, opening: flags + ["--", text]); t.stop() }
                return id
            }
            if remotes[id] != nil || file(of: id, in: n.project) != nil {
                quietly(n.project) { launch(id: id, project: n.project, cwd: n.project, resume: true, kind: w.agent, opening: flags + ["--", text]) }
                return id
            }
        }
        let id = UUID().uuidString.lowercased()
        if w.host.isEmpty {
            let name = w.agent == .claude ? ["--name", n.name] : []
            quietly(n.project) { launch(id: id, project: n.project, cwd: n.project, resume: false, kind: w.agent, opening: flags + name + ["--", text]) }
        } else {
            remotes[id] = RemoteSession(id: id, project: n.project, host: w.host, kind: w.agent, light: terminalIsLight, title: n.name, named: true,
                                        folder: Remote.sessionFolder(project: n.project, id: id), fresh: true)
            quietly(n.project) { launch(id: id, project: n.project, cwd: n.project, resume: false, kind: w.agent, opening: flags + ["--", text]) }
        }
        return id
    }

    /// A new session in a project, on this Mac or on a server, without changing what you are looking at.
    func startQuietly(_ kind: AgentKind, project: String, host: String?) -> String {
        let id = UUID().uuidString.lowercased()
        if let host { remotes[id] = RemoteSession(id: id, project: project, host: host, kind: kind, light: terminalIsLight, folder: Remote.sessionFolder(project: project, id: id), fresh: true) }
        quietly(project) { launch(id: id, project: project, cwd: project, resume: false, kind: kind) }
        return id
    }

    /// Opens as a session, with a name, a conversation that had none. False: it isn't there.
    func adopt(_ id: String, name: String, project: String) -> Bool {
        guard projects.contains(where: { $0.path == project }), terminals[id] == nil, file(of: id, in: project) != nil else { return false }
        quietly(project) { launch(id: id, project: project, cwd: project, resume: true, opening: ["--name", name]) }
        attention.insert(id); updateBadge()
        return true
    }

    private func usualMode(_ kind: AgentKind) -> [String] {
        NightRules.usualMode(kind, settings: try? Data(contentsOf: Paths.home.appendingPathComponent(".claude/settings.json")))
    }

    /// Until you write in it, its conversation still says that it refuses by itself: opened again (asleep, or after a restart), it is told once more.
    private func modeAfterNight(_ id: String, _ project: String, _ kind: AgentKind) -> [String] {
        guard kind != .cursor, NightStore.shared.origin(id) != nil, !NightStore.shared.isDoing(id), !NightStore.shared.keeps(id) else { return [] }
        if remotes[id] != nil { return usualMode(kind) }
        guard let f = file(of: id, in: project), let d = try? Data(contentsOf: f, options: .alwaysMapped), NightRules.refuses(d, kind) else { return [] }
        return usualMode(kind)
    }

    /// Its work ended: the session opens again as any other, without the limits it had, and waits for you.
    func endNight(_ id: String, asks: Bool) {
        guard let t = terminals[id], t.running, !t.unidentified, !t.draft.hasDraft, !asks else { attention.insert(id); return }
        let mode = usualMode(t.kind)
        if let r = remotes[id] { reopenThere(t, r, opening: mode, calls: true) } else { setReopening(t, opening: mode, calls: true); t.stop() }
    }

    /// The last thing said in a session of this Mac.
    func lastAnswer(_ id: String) -> String? {
        guard remotes[id] == nil, let t = terminals[id], let f = file(of: id, in: t.project) ?? file(of: id, in: t.cwd) else { return nil }
        return messages(of: t.kind, file: f).last { $0.kind == .assistant }?.text
    }

    func quietly(_ project: String, _ start: () -> Void) {
        let was = (selection[project], showThreads, manualAt)
        start()
        // With nothing chosen in the project, the new one is as good as any.
        if let s = was.0 { selection[project] = s }
        showThreads = was.1; manualAt = was.2
        save()
    }

    /// Gives new Codex and Cursor sessions their real id as soon as the program has chosen it.
    private func identifyNewSessions() {
        for t in terminals.values where t.unidentified && t.running {
            // Claude publishes its own id, but only once the brought conversation is open.
            let found = t.kind == .claude ? live.first { $0.pid == t.pid }?.sessionId : AgentProgram.sessionId(kind: t.kind, pid: t.pid)
            guard let id = found, terminals[id] == nil else { continue }
            commands[t.sessionId] = nil
            let old = t.sessionId
            t.identify(id)
            DayStore.shared.move(old, to: id)
            Journal.shared.move(old, to: id)
            NightStore.shared.move(old, to: id)
            PhoneServer.shared.moved(old, to: id)
            live.removeAll { $0.pid == t.pid } // comes back with its real id
            terminals[old] = nil
            terminals[id] = t
            for (p, s) in selection where s == old { selection[p] = id }
            if attention.remove(old) != nil { attention.insert(id) }
            if toReview.remove(old) != nil { toReview.insert(id) }
            save()
            tick += 1
            rescan(t.project)
        }
    }

    /// `opening`: more arguments for a new session (its first message, among them). They are not used again when it resumes.
    /// `expected`: it was open when Hypercoder quit.
    func launch(id: String, project: String, cwd: String, resume: Bool, kind: AgentKind = .claude, opening given: [String] = [], expected: Bool = false) {
        let opening = resume && given.isEmpty ? modeAfterNight(id, project, kind) : given
        if let r = remotes[id], !r.isCloud { RemoteLinks.shared.opening(id, expected: expected) }
        showThreads = false
        manualAt = nil
        ActivityLog.write(resume ? "session-open" : "session-new", project: project, "id=\(id)", "agent=\(kind.rawValue)", "cwd=\(cwd)", "current=\(currentPath ?? "-")")
        let t = TerminalSession(sessionId: id, project: project, cwd: cwd, kind: kind, remote: remotes[id])
        t.command = commands[id]
        if let r = remotes[id], r.fresh == true {
            t.setup = serverSetup(r)
            remotes[id]?.fresh = nil
        }
        t.applyFont(scale: fontScale)
        t.onExit = { t in
            MainActor.assumeIsolated {
                let s = AppStore.shared
                // Already resumed in another terminal: this is just the old process ending.
                guard s.terminals[t.sessionId] === t else { return }
                RemoteLinks.shared.closed(t.sessionId)
                s.attention.remove(t.sessionId)
                s.lastStatus[t.sessionId] = nil
                s.handledPrompt[t.sessionId] = nil
                if t.remote?.isCloud == true {
                    // Its last lines may still be on their way to the screen.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { AppStore.shared.cloudCreated(t) } }
                    s.tick += 1
                    return
                }
                if s.selection[t.project] != t.sessionId || s.sleeping[t.sessionId] != nil { s.terminals[t.sessionId] = nil }
                s.tick += 1
                s.rescan(t.project)
            }
        }
        sleeping[id] = nil
        terminals[id] = t
        t.start(resume: resume, opening: opening)
        selection[project] = id
        attention.remove(id)
        save()
        tick += 1
    }

    /// Closes a session open here; false if you chose to leave it running.
    @discardableResult
    func stop(_ id: String) -> Bool {
        if sleeping.removeValue(forKey: id) != nil { return true }
        guard let t = terminals[id], t.running else { return true }
        // On another machine closing only disconnects: the session goes on there.
        if t.remote == nil, state(of: id) == .working {
            let a = NSAlert()
            a.messageText = tr("This session is working")
            a.informativeText = tr("Closing it now interrupts what it is doing. The conversation is not lost.")
            a.addButton(withTitle: tr("Cancel"))
            a.addButton(withTitle: tr("Close Anyway"))
            guard a.runModal() == .alertSecondButtonReturn else { return false }
        }
        t.stop()
        return true
    }

    /// Whether that live process is one of the sessions opened in this app.
    func runsHere(_ l: LiveInfo) -> Bool {
        terminals.values.contains { $0.running && $0.pid == l.pid }
    }

    // MARK: Sleep (free the memory of idle sessions)

    /// Closes a session's process and keeps it in the lists; it resumes when you go back to it.
    func putToSleep(_ id: String) {
        guard let t = terminals[id], t.running, t.kind == .claude, t.remote == nil else { return }
        sleeping[id] = SleepingSession(id: id, project: t.project, cwd: t.cwd, pid: t.pid, since: Date())
        attention.remove(id)
        t.stop()
        saveOpenSessions()
        tick += 1
    }

    /// Every 10 s: sleeps the sessions that have been idle for a while and have nothing to lose.
    private func sleepIdleSessions() {
        let minutes = sleepMinutes
        guard minutes > 0, !inspecting else { return }
        let due = terminals.values.filter { t in
            t.running && t.kind == .claude && t.remote == nil && t.sessionId != visibleSession && !attention.contains(t.sessionId) && !NightStore.shared.isDoing(t.sessionId) && !PhoneServer.shared.isWatching(t.sessionId)
                && SleepPolicy.isDue(minutes: minutes, lastActivity: [t.lastUsed, statusDate(t)])
        }
        guard !due.isEmpty else { return }
        inspecting = true
        inspect(due) { found in
            let s = AppStore.shared
            s.inspecting = false
            for (t, info) in found where t.running && t.sessionId != s.visibleSession && !PhoneServer.shared.isWatching(t.sessionId)
                && s.blockers(t, info).isEmpty
                && SleepPolicy.isDue(minutes: minutes, lastActivity: [t.lastUsed, s.statusDate(t), info.lastWrite]) {
                s.putToSleep(t.sessionId)
            }
        }
    }

    /// Right click → sleep now. Says why not if something would be lost.
    func sleepNow(_ id: String) {
        guard let t = terminals[id], t.running else { return }
        inspect([t]) { found in
            let s = AppStore.shared
            guard let (t, info) = found.first else { return }
            let why = s.blockers(t, info)
            guard !why.isEmpty else {
                // The one on screen would wake up at once: leave it first.
                if s.selection[t.project] == id { s.selection[t.project] = nil; s.save() }
                s.putToSleep(id)
                return
            }
            let a = NSAlert()
            a.messageText = tr("This session can't sleep right now")
            a.informativeText = why.map { "• " + $0.text }.joined(separator: "\n")
            a.runModal()
        }
    }

    /// Resumes the session on screen if it was asleep. Waits a moment, so passing through with ⌃Tab wakes nothing.
    private func wakeVisible() {
        guard let id = visibleSession, sleeping[id] != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            MainActor.assumeIsolated {
                let s = AppStore.shared
                guard s.visibleSession == id, let z = s.sleeping[id] else { return }
                // Its old process is still ending: wait for it.
                if s.terminals[id] != nil || kill(z.pid, 0) == 0 && s.live.contains(where: { $0.pid == z.pid && $0.sessionId == id }) { s.wakeVisible(); return }
                if s.isOpenElsewhere(id) { s.sleeping[id] = nil; return }
                s.launch(id: id, project: z.project, cwd: z.cwd, resume: true)
            }
        }
    }

    private func statusDate(_ t: TerminalSession) -> Date {
        let at = live.first { $0.pid == t.pid }?.statusUpdatedAt ?? 0
        return at > 0 ? Date(timeIntervalSince1970: at / 1000) : Date()
    }

    /// Reads what each session is running and has written, off the main thread.
    private func inspect(_ list: [TerminalSession], then done: @escaping @MainActor ([(TerminalSession, SessionInspection)]) -> Void) {
        let asks = list.map { (pid: $0.pid, file: file(of: $0.sessionId, in: $0.project)) }
        DispatchQueue.global(qos: .utility).async {
            let infos = asks.map { SessionInspection.read(pid: $0.pid, file: $0.file) }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(Array(zip(list, infos))) } }
        }
    }

    private func blockers(_ t: TerminalSession, _ info: SessionInspection) -> [StopBlocker] {
        SleepPolicy.blockers(status: live.first { $0.pid == t.pid }?.status, draft: t.draft.hasDraft,
                             hasHistory: file(of: t.sessionId, in: t.project) != nil, scheduled: info.scheduled,
                             children: info.children, sessionStarted: info.started)
    }

    // MARK: Restart (new version or language)

    /// Restarts with the same sessions. If any would lose something, asks whether to wait for it.
    func requestRestart() {
        if restartPending { restartPending = false; return }
        guard FlowStore.shared.confirmStop() else { return }
        inspect(terminals.values.filter { $0.running && $0.remote == nil }) { found in
            let s = AppStore.shared
            let busy = found.map { ($0.0, s.blockers($0.0, $0.1)) }.filter { !$0.1.isEmpty }
            guard !busy.isEmpty else { s.restartNow(); return }
            let a = NSAlert()
            a.messageText = tr("Some sessions would lose something on restart")
            a.informativeText = busy.prefix(8).map { t, why in
                "• \(s.row(t.sessionId, in: t.project)?.title ?? tr("Session")): " + why.map(\.text).joined(separator: ", ")
            }.joined(separator: "\n") + "\n\n" + tr("Conversations are not lost and the sessions reopen. Scheduled tasks are not recovered.")
            a.addButton(withTitle: tr("Restart When They Finish"))
            a.addButton(withTitle: tr("Cancel"))
            a.addButton(withTitle: tr("Restart Now"))
            switch a.runModal() {
            case .alertFirstButtonReturn: s.restartPending = true
            case .alertThirdButtonReturn: s.restartNow()
            default: break
            }
        }
    }

    /// While waiting: restarts once only timers are left (they may never end; the alert already said so).
    private func restartIfReady() {
        guard FlowStore.shared.running.isEmpty, NightStore.shared.work == nil, NightStore.shared.goalsAtWork.isEmpty else { return }
        inspect(terminals.values.filter { $0.running && $0.remote == nil }) { found in
            let s = AppStore.shared
            guard s.restartPending, found.allSatisfy({ s.blockers($0.0, $0.1).allSatisfy { $0 == .scheduled || $0 == .noHistory } }) else { return }
            s.restartNow()
        }
    }

    private func restartNow() {
        restartPending = false
        guard !restarting else { return }
        guard Relauncher.openAfterExit() else { NSSound.beep(); return }
        restarting = true
        NSApp.terminate(nil)
    }

    func reopen(_ id: String) {
        guard let t = terminals[id], !t.running else { return }
        terminals[id] = nil
        launch(id: id, project: t.project, cwd: t.cwd, resume: !t.unidentified, kind: t.kind)
    }

    /// Fork: a new session branching off this one (from the end or from one of your messages), opened alongside.
    func fork(_ id: String, in project: String, atUserUuid: String? = nil) {
        guard let row = row(id, in: project), row.kind == .claude, let file = row.file else {
            let a = NSAlert(); a.messageText = tr("Only Claude sessions with messages can be forked"); a.runModal(); return
        }
        let title = "Fork · " + row.title + (atUserUuid == nil ? "" : " " + tr("(from a point)"))
        do {
            let newId = try scanner.queue.sync { try Scanner.fork(file: file, atUserUuid: atUserUuid, title: title) }
            launch(id: newId, project: project, cwd: row.cwd, resume: true, kind: .claude)
            rescan(project)
        } catch {
            let e = NSAlert(); e.messageText = tr("Could not fork"); e.informativeText = error.localizedDescription; e.runModal()
        }
    }

    func rename(_ row: SessionRow) {
        if let r = remotes[row.id] { renameRemote(r); return }
        guard row.kind == .claude else {
            let a = NSAlert()
            a.messageText = tr("Only Claude sessions can be renamed")
            a.informativeText = tr("Those from \(row.kind.label) are renamed in \(row.kind.label) itself.")
            a.runModal()
            return
        }
        guard let file = row.file else {
            let a = NSAlert()
            a.messageText = tr("It can't be renamed yet")
            a.informativeText = tr("This session has no saved messages yet. Write something to it and try again.")
            a.runModal()
            return
        }
        let a = NSAlert()
        a.messageText = tr("Rename Session")
        a.informativeText = tr("The new name also shows in claude -r and in Cursor.")
        let field = NSTextField(string: row.title)
        field.frame = NSRect(x: 0, y: 0, width: 320, height: 24)
        a.accessoryView = field
        a.addButton(withTitle: tr("Rename"))
        a.addButton(withTitle: tr("Cancel"))
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != row.title else { return }
        do {
            try scanner.queue.sync { try Scanner.appendTitle(name, sessionId: row.id, file: file) }
        } catch {
            let e = NSAlert()
            e.messageText = tr("Could not rename")
            e.informativeText = error.localizedDescription
            e.runModal()
        }
        if let p = currentPath { rescan(p) }
    }

    // MARK: Preview

    /// A session's .jsonl file, if it exists yet.
    func file(of id: String, in project: String) -> URL? {
        if let f = scanned[project]?.first(where: { $0.id == id })?.file { return f }
        let t = terminals[id]
        let dir = normPath(t?.cwd ?? project).map { ($0.isASCII && ($0.isLetter || $0.isNumber)) ? String($0) : "-" }.joined()
        let guess = Paths.projects.appendingPathComponent(dir).appendingPathComponent(id + ".jsonl")
        return FileManager.default.fileExists(atPath: guess.path) ? guess : nil
    }

    /// Rereads the selected session's conversation if its file changed.
    func refreshPreviewIfNeeded() {
        guard let p = currentPath, let id = selection[p] else { return }
        readConversation(id, in: p)
    }

    func readConversation(_ id: String, in p: String) {
        guard let file = file(of: id, in: p) else { return }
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
            case .local: msgs = []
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

    // MARK: Chat view

    func setUsualChatMode(_ on: Bool) {
        usualChatMode = on
        defaults.set(on, forKey: "chatMode")
    }
    func setChatMode(_ on: Bool) {
        if isQuickChat(currentPath) { quickChatMode = on; defaults.set(on, forKey: "quickChatMode") } else { setUsualChatMode(on) }
        tick += 1
    }

    /// Slash commands that open menus or screens of their own in the terminal.
    private static let interactiveCommands: Set<String> = [
        "model", "config", "settings", "resume", "permissions", "agents", "mcp", "plugin", "plugins", "login", "logout",
        "memory", "hooks", "ide", "theme", "status", "cost", "context", "doctor", "help", "diff", "bg", "effort",
        "focus", "tui", "voice", "rewind", "export", "usage", "add-dir", "output-style", "statusline", "terminal-setup",
        "vim", "keybindings", "privacy-settings", "upgrade", "release-notes", "changelog", "todos", "tasks", "fork"]

    /// Types the message into the session, as if typed in the terminal, and sends it.
    /// `images`: pasted one by one as paths, which the agents turn into attached images; it takes them a moment.
    func send(_ text: String, images: [URL], to id: String) {
        guard let t = terminals[id], t.running, !Outbox.shared.takes(text, images: images, for: t) else { return }
        send(now: text, images: images, to: t)
    }

    /// Without waiting for the agent to be ready.
    func send(now text: String, images: [URL], to t: TerminalSession) {
        guard !images.isEmpty else { return write(text, to: t) }
        let pastes = t.view.getTerminal().bracketedPasteMode
        for (n, f) in images.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3 * Double(n)) { t.view.send(txt: pastes ? "\u{1b}[200~" + f.path + "\u{1b}[201~ " : f.path + " ") }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3 * Double(images.count) + 0.4) { [weak self] in self?.write(text, to: t) }
    }

    func send(_ text: String, to id: String) { send(text, images: [], to: id) }

    private func write(_ text: String, to t: TerminalSession) {
        guard t.running else { return }
        let id = t.sessionId
        let msg = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty else { return }
        t.lastUsed = Date()
        let term = t.view.getTerminal()
        if term.bracketedPasteMode && msg.count > 2000 {
            t.view.paste(text: msg) { t.view.sendReturn() }
        } else {
            if term.bracketedPasteMode && msg.contains("\n") {
                t.view.send(txt: "\u{1b}[200~" + msg + "\u{1b}[201~")
            } else {
                t.view.send(txt: msg.replacingOccurrences(of: "\n", with: " "))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { t.view.sendReturn() }
        }
        attention.remove(id)
        if msg.hasPrefix("/") {
            let name = msg.dropFirst().split(separator: " ").first.map(String.init) ?? ""
            if id == visibleSession, Self.interactiveCommands.contains(name.lowercased()) { setChatMode(false) }
        }
    }

    /// Esc: interrupts whatever Claude is doing.
    func interrupt(_ id: String) { terminals[id]?.view.send([0x1b]) }

    /// Answers a terminal question with options by pressing its number.
    func answer(_ id: String, option: String) {
        guard let t = terminals[id] else { return }
        if let shown = prompts[id], shown.chosen != nil {
            // Only if it is still asking the same.
            guard let now = t.menuPrompt, now.question == shown.question, now.options.map(\.label) == shown.options.map(\.label),
                  let from = now.chosen, let to = now.options.firstIndex(where: { $0.key == option }) else { return }
            for n in 0..<abs(to - from) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08 * Double(n)) { t.view.send(txt: to > from ? "\u{1b}[B" : "\u{1b}[A") }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08 * Double(abs(to - from)) + 0.15) {
                // It is about permissions: Enter only on the one you pressed.
                if t.menuPrompt?.chosen == to { t.view.sendReturn() }
                t.clearDraft()
            }
            prompts[id] = nil
            return
        }
        t.view.send(txt: option)
        t.clearDraft()   // a menu key, not unsent text
        prompts[id] = nil
    }

    private func updatePrompts() {
        guard let p = currentPath, let id = selection[p], let t = terminals[id], t.running else { return }
        let found = promptShown(by: t)
        if prompts[id] != found { prompts[id] = found }
    }

    func promptShown(by t: TerminalSession) -> TerminalPrompt? {
        t.menuPrompt ?? TerminalPrompt.detect(in: t.view.getTerminal())
            // It waits for something that can't be read here: at least, say so.
            ?? (t.saysItWaits ? TerminalPrompt(question: tr("Claude is asking for something that can only be answered in the terminal."), options: []) : nil)
    }

    // MARK: Notifications

    func snoozedChanged(_ id: String) { updateBadge() }

    func snoozeEnded(_ id: String, _ z: DayPlan.Snooze) {
        if terminals[id]?.running == true, visibleSession != id { attention.insert(id) }
        updateBadge()
        notify(sessionId: id, project: tab(of: z.cwd), title: z.title, body: tr("You had snoozed it until now. What’s next?"))
        // A reminder nobody sees is no use.
        if !isHidden(z.cwd) { showRightPanel = true; foldedGroups.remove("returned") }
    }

    func limitReached(_ id: String, minutes: Int) {
        guard let project = currentPath else { return }
        notify(sessionId: id, project: project, body: tr("\(minutes) minutes today: that's the maximum you set."))
    }

    /// A session on a server is missing something of this Mac. Seen on screen, the number is enough.
    func macNotice(_ n: MacNotice, id: String) {
        guard let r = remotes[id], !NSApp.isActive || visibleSession != id else { return }
        notify(sessionId: id, project: r.project, title: r.title, body: n.title + (n.path.isEmpty ? "" : ": " + n.shown))
    }

    // MARK: Connection of a session on a server

    func linkNotice(_ r: RemoteSession, _ text: String) {
        guard !NSApp.isActive || visibleSession != r.id else { return }
        notify(sessionId: r.id, project: r.project, title: r.title, body: text)
    }
    func forgetStatus(_ id: String) { lastStatus[id] = nil; handledPrompt[id] = nil }

    /// After a cut: it looks at what was left half done and goes on.
    func goOn(_ t: TerminalSession) {
        t.view.send(txt: tr("The connection was cut and you were restarted. Check what was left half done and go on from there, without repeating what is already done."))
        // Apart, so that it isn't taken for pasted text.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { MainActor.assumeIsolated { t.view.send(txt: "\r") } }
    }
    func startAgain(_ r: RemoteSession) {
        RemoteLinks.shared.dismiss(r.id)
        newSession(r.kind, on: r.host)
    }

    private func tab(of cwd: String) -> String { projects.first { isInside(cwd, $0.path) }?.path ?? cwd }

    private func notify(sessionId: String, project: String, title given: String? = nil, body: String? = nil) {
        guard Bundle.main.bundleIdentifier != nil, !DebugSnapshot.isOn, !isHidden(project) else { return }
        let title = row(sessionId, in: project)?.title ?? given ?? tr("Session")
        let c = UNMutableNotificationContent()
        c.title = title
        c.subtitle = ProjectNames.shown(project)
        c.body = body ?? tr("\((terminals[sessionId]?.kind ?? .claude).label) has finished or needs you.")
        c.sound = .default
        c.userInfo = ["sessionId": sessionId, "project": project]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: sessionId + "-\(Date().timeIntervalSince1970)", content: c, trigger: nil))
    }

    func goalEnded(_ id: String, project: String) {
        guard !NSApp.isActive || visibleSession != id else { return }
        notify(sessionId: id, project: project, body: tr("The goal is finished."))
    }

    func show(sessionId: String, project: String) {
        guard !isHidden(project) else { return }
        if projects.contains(where: { $0.path == project }) { select(project: project, via: "show-session") }
        select(session: sessionId, in: project)
        if !DebugSnapshot.isOn { NSApp.activate(ignoringOtherApps: true) }
    }

    // MARK: Quit

    func confirmQuit() -> Bool {
        if restarting { return true }
        guard FlowStore.shared.confirmStop() else { return false }
        // The ones on another machine go on there.
        let open = terminals.values.filter { $0.running && $0.remote == nil }
        guard !open.isEmpty else { return true }
        let working = open.filter { state(of: $0.sessionId) == .working }
        let a = NSAlert()
        a.messageText = open.count == 1 ? tr("1 session is open") : tr("\(open.count) sessions are open")
        var info = tr("Quitting Hypercoder closes them. The conversations are not lost: you resume them when you come back.")
        if !working.isEmpty {
            let names = working.compactMap { row($0.sessionId, in: $0.project)?.title }.prefix(5).map { "• " + $0 }.joined(separator: "\n")
            info = (working.count == 1 ? tr("One is working and will be interrupted:") : tr("\(working.count) are working and will be interrupted:"))
                + "\n\(names)\n\n" + info
        }
        a.informativeText = info
        a.addButton(withTitle: tr("Cancel"))
        a.addButton(withTitle: tr("Quit and Close Them"))
        return a.runModal() == .alertSecondButtonReturn
    }

    // MARK: Text size

    static let minScale = 0.7, maxScale = 2.0

    /// Right panel indicators: limits, session and daily tokens, project git.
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
        if ticks % 4 == 1 || (currentPath.flatMap { selection[$0] }.map { sessionTokens[$0] == nil } ?? false), let p = currentPath, let id = selection[p], let f = file(of: id, in: p), f.pathExtension == "jsonl" {
            let codex = f.path.contains("/.codex/")
            DispatchQueue.global(qos: .utility).async {
                let u = codex ? CodexCounter.shared.session(f) : TokenCounter.shared.update(f).session
                DispatchQueue.main.async { MainActor.assumeIsolated { if AppStore.shared.sessionTokens[id] != u { AppStore.shared.sessionTokens[id] = u } } }
            }
        }
        if ticks % 120 == 5 || (todayTokens.messages == 0 && ticks % 20 == 5) {
            DispatchQueue.global(qos: .utility).async {
                let t = TokenCounter.shared.today()
                DispatchQueue.main.async { MainActor.assumeIsolated { if AppStore.shared.todayTokens != t { AppStore.shared.todayTokens = t } } }
            }
        }
        if ticks % 10 == 5 || (codexUsage == nil && ticks % 2 == 1), let p = currentPath, shownAgent(p) == .codex || FlowStore.shared.panel == .usage || NightStore.shared.work != nil {
            DispatchQueue.global(qos: .utility).async {
                let u = CodexCounter.shared.overview()
                DispatchQueue.main.async { MainActor.assumeIsolated { if AppStore.shared.codexUsage != u { AppStore.shared.codexUsage = u } } }
            }
        }
        if let p = currentPath, ticks % 30 == 7 || (git[p] == nil && ticks % 4 == 3) {
            DispatchQueue.global(qos: .utility).async {
                let g = GitStatus.read(p)
                DispatchQueue.main.async { MainActor.assumeIsolated { if AppStore.shared.git[p] != g { AppStore.shared.git[p] = g } } }
            }
        }
    }

    /// Pulls and pushes the project's changes (pull --rebase + push), after asking.
    func syncGit(_ project: String) {
        guard let g = git[project], g.isRepo else { return }
        let a = NSAlert()
        a.messageText = tr("Sync “\(ProjectNames.shown(project))” with GitHub")
        a.informativeText = tr("Branch \(g.branch). Pulls the remote changes (git pull --rebase) and pushes yours (git push). Uncommitted changes are not touched.")
        a.addButton(withTitle: tr("Sync"))
        a.addButton(withTitle: tr("Cancel"))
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
                        e.messageText = tr("Could not sync")
                        e.informativeText = String((pull.0 != 0 ? pull.1 : push.1).suffix(800))
                        e.runModal()
                    }
                }
            }
        }
    }

    /// Whether it goes under “Waiting for you”: not looked at yet, asking for something, or finished less than half an hour ago.
    func waits(_ l: LiveInfo) -> Bool {
        WaitingMark.of(l, attention: attention.contains(l.sessionId), kept: waitingUntil[l.sessionId], now: Date().timeIntervalSince1970) != nil
    }

    /// What has to be kept of it when its program is closed and opened again.
    private func waitingMark(_ id: String) -> Double? {
        let now = Date().timeIntervalSince1970
        if attention.contains(id) { return WaitingMark.always }
        guard let l = live.first(where: { $0.sessionId == id && runsHere($0) }) else { return waitingUntil[id].flatMap { $0 > now ? $0 : nil } }
        return WaitingMark.of(l, attention: false, kept: waitingUntil[id], now: now)
    }

    /// Opened again: it goes back under “Waiting for you”.
    private func keepWaiting(_ id: String, _ mark: Double) {
        if mark >= WaitingMark.always, id != visibleSession { attention.insert(id); updateBadge() }
        else { waitingUntil[id] = min(mark, Date().timeIntervalSince1970 + WaitingMark.recent) }
    }

    /// Right panel list, in the same order: cut, working, back today, waiting for you, idle.
    func activityOrder() -> [LiveInfo] {
        let all = live.filter { !$0.isAutomatic && !hiddenAsArchived($0.sessionId) && !isHidden($0.cwd) && !DayStore.shared.isSnoozed($0.sessionId) }.sorted { idleSince($0) > idleSince($1) }
        func works(_ l: LiveInfo) -> Bool { l.status == "busy" || NightStore.shared.isWorking(l.sessionId) }
        func waiting(_ l: LiveInfo) -> Bool { !works(l) && waits(l) }
        let back = shownReturned.map(\.id), cut = shownCut.map(\.info.sessionId).filter { !back.contains($0) }, rest = all.filter { !cut.contains($0.sessionId) && !back.contains($0.sessionId) }
        func these(_ ids: [String]) -> [LiveInfo] { ids.compactMap { id in all.first { $0.sessionId == id } } }
        return these(cut) + rest.filter(works) + these(back) + rest.filter(waiting) + rest.filter { !works($0) && !waiting($0) }
    }

    /// ⌥⌘↓ / ⌥⌘↑: next / previous open session in any project (the right panel list).
    func cycleActivity(back: Bool) {
        let list = activityOrder()
        guard !list.isEmpty else { return }
        let cur = currentPath.flatMap { selection[$0] }
        let i = list.firstIndex { $0.sessionId == cur }
        let n = list.count
        let next = i.map { ($0 + (back ? n - 1 : 1)) % n } ?? 0
        jump(to: list[next].sessionId, cwd: list[next].cwd)
    }

    /// Jumps to a session in any project (opening its tab if needed).
    func jump(to sessionId: String, cwd: String) {
        guard !isHidden(cwd) else { return }
        let target = projects.first { isInside(cwd, $0.path) }?.path ?? {
            // A session working in a worktree belongs to its repository's tab.
            let folder = repoFolder(normPath(cwd))
            addProject(folder, via: "jump"); return folder
        }()
        select(project: target, via: "jump")
        select(session: sessionId, in: target)
        rescan(target)
        tick += 1
    }

    /// Reopens the sessions open here (unless working) so they pick up the current theme.
    func reopenForTheme() {
        for t in terminals.values where t.needsTheme(light: terminalIsLight) && !t.unidentified && state(of: t.sessionId) != .working {
            if let r = remotes[t.sessionId] { reopenThere(t, r) } else { reopen(t) }
        }
    }

    /// Codex only looks at the terminal's colors when it starts. It resumes in a moment and without asking anything,
    /// so it is reopened by itself as soon as it has nothing to lose.
    private func reopenCodexForTheme() {
        let list = terminals.values.filter { $0.kind == .codex && $0.remote == nil && !$0.unidentified && $0.needsTheme(light: terminalIsLight) && state(of: $0.sessionId) != .working }
        guard !list.isEmpty else { return }
        inspect(Array(list)) { found in
            let s = AppStore.shared
            for (t, info) in found where t.needsTheme(light: s.terminalIsLight) && s.blockers(t, info).allSatisfy({ $0 == .noHistory }) { s.reopen(t) }
        }
    }

    /// The program on the other machine keeps its theme while it lives: it is ended there and resumed.
    private func reopenThere(_ t: TerminalSession, _ r: RemoteSession, opening: [String] = [], calls: Bool = false) {
        let before = t.onExit, light = terminalIsLight
        setReopening(t, opening: opening, calls: calls) { AppStore.shared.remotes[r.id]?.light = light }
        Remote.end(r) { ok in
            guard !ok else { return } // the connection closes by itself, and that reopens it
            DispatchQueue.main.async { MainActor.assumeIsolated { if t.running { t.onExit = before } } }
        }
    }

    private func reopen(_ t: TerminalSession) {
        setReopening(t)
        t.stop()
    }

    /// When its program ends, it opens again without changing what you are looking at.
    /// `opening`: more arguments for it. `calls`: it is marked as waiting for you.
    private func setReopening(_ t: TerminalSession, opening: [String] = [], calls: Bool = false, first: @escaping @MainActor () -> Void = {}) {
        let (id, project, cwd, kind) = (t.sessionId, t.project, t.cwd, t.kind)
        let mark = waitingMark(id)
        t.onExit = { _ in
            MainActor.assumeIsolated {
                let s = AppStore.shared
                let shown = s.selection[project]
                first()
                s.terminals[id] = nil
                s.quietly(project) { s.launch(id: id, project: project, cwd: cwd, resume: true, kind: kind, opening: opening) }
                if calls { s.attention.insert(id); s.updateBadge() }
                if let shown, shown != id { s.selection[project] = shown; s.save() }
                if !calls, let mark { s.keepWaiting(id, mark) }
            }
        }
    }

    /// Reopens the Claude sessions with nothing to lose, so they change view; the rest change when they are next opened.
    private func reopenForView() {
        let list = terminals.values.filter { $0.running && $0.kind == .claude && $0.remote == nil && !$0.unidentified && $0.onlyResults != onlyResults }
        guard !list.isEmpty else { return }
        inspect(Array(list)) { found in
            let s = AppStore.shared
            for (t, info) in found where t.running && t.onlyResults != s.onlyResults && s.blockers(t, info).isEmpty { s.reopen(t) }
        }
    }

    func applyTerminalLook() {
        for t in terminals.values { t.applyFont(scale: fontScale) }
    }

    func zoom(_ step: Int) {
        // 99: just apply and save the current value (used by the Settings slider).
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

    // MARK: State on quit and launch

    /// Saves which sessions were open or asleep here, to bring them back next time.
    func saveOpenSessions() {
        // A session without messages has nothing to resume.
        let open = terminals.values.filter { $0.running && !$0.unidentified && $0.remote?.isCloud != true && sleeping[$0.sessionId] == nil && ($0.kind != .claude || $0.remote != nil || file(of: $0.sessionId, in: $0.project) != nil) }
            .map { ["id": $0.sessionId, "project": $0.project, "cwd": $0.cwd, "kind": $0.kind.rawValue] }
        let asleep = sleeping.values.map(\.saved)
        defaults.set(open + asleep, forKey: "openSessions")
        defaults.set(open.reduce(into: [String: Double]()) { d, s in if let id = s["id"], let m = waitingMark(id) { d[id] = m } }, forKey: "waitingSessions")
        defaults.set(usualChatMode, forKey: "chatMode")
    }

    /// Reopens the sessions that were open when Hypercoder quit (except those now open elsewhere).
    /// The ones asleep stay asleep, unless one is on screen.
    func restoreOpenSessions() {
        guard let saved = defaults.array(forKey: "openSessions") as? [[String: String]], !saved.isEmpty else { return }
        let waited = defaults.dictionary(forKey: "waitingSessions") as? [String: Double] ?? [:]
        let keepSelection = selection
        let onScreen = visibleSession
        let busyElsewhere = Set(live.map(\.sessionId))
        for s in saved {
            guard let id = s["id"], let project = s["project"], terminals[id] == nil, !busyElsewhere.contains(id),
                  projects.contains(where: { $0.path == project }) else { continue }
            let cwd = s["cwd"] ?? project
            if s["asleep"] == "1", id != onScreen {
                sleeping[id] = SleepingSession(id: id, project: project, cwd: cwd, pid: 0, since: SleepingSession.since(saved: s))
                continue
            }
            launch(id: id, project: project, cwd: cwd, resume: true,
                   kind: AgentKind(rawValue: s["kind"] ?? "claude") ?? .claude, expected: true)
        }
        selection = keepSelection
        for (id, mark) in waited where terminals[id] != nil && mark > Date().timeIntervalSince1970 { keepWaiting(id, mark) }
        save()
        tick += 1
    }

    func stopAll() { terminals.values.forEach { $0.stop() } }
}

/// Panel font size (tabs, lists, right panel): ⌥⌘+ / ⌥⌘-.
@MainActor func fs(_ size: CGFloat) -> CGFloat { typeScale(size) * CGFloat(AppStore.shared.panelScale) }
/// Content font size (chat, preview): ⌘+ / ⌘- and the A A buttons.
@MainActor func fc(_ size: CGFloat) -> CGFloat {
    // Chat reading: body text goes from 13 to 15 pt.
    let base = AppStore.shared.style.lectura && size >= 12.5 && size <= 14 ? 15 : size
    return typeScale(base) * CGFloat(AppStore.shared.fontScale)
}

/// Until when a session counts as waiting for you (seconds since 1970); nil: it doesn't.
enum WaitingMark {
    /// Until you look at it or answer.
    static let always = 4_000_000_000.0
    /// One you have already seen, after its last answer.
    static let recent = 30.0 * 60

    /// `kept`: what it had before being reopened. It counts until you write in it: then its own dates say it.
    static func of(_ l: LiveInfo, attention: Bool, kept: Double?, now: Double) -> Double? {
        if l.status == "busy" { return nil }
        if attention || l.status != "idle" { return always }
        let until = l.promptedAt > 0 ? l.statusUpdatedAt / 1000 + recent : kept ?? 0
        return until > now ? until : nil
    }
}
