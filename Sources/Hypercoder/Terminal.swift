import AppKit
import SwiftUI
import SwiftTerm

/// Environment of a regular terminal: your login shell's (PATH, keys, etc.).
enum ShellEnv {
    private static let lock = NSLock()
    private static var cached: (env: [String: String], claude: String)?

    /// Path of a program according to your terminal's PATH.
    static func which(_ name: String, env: [String: String]) -> String? {
        for dir in (env["PATH"] ?? "").split(separator: ":") {
            let p = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    static func preload() {
        DispatchQueue.global(qos: .userInitiated).async { _ = get() }
    }

    static func get() -> (env: [String: String], claude: String) {
        lock.lock(); defer { lock.unlock() }
        if let c = cached { return c }
        let c = compute()
        cached = c
        return c
    }

    private static func compute() -> (env: [String: String], claude: String) {
        var env = ProcessInfo.processInfo.environment
        var claude = ""
        let shell = env["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: shell)
        p.arguments = ["-lic", "printf '\\n__HC_CLAUDE__%s\\n' \"$(command -v claude)\"; printf '__HC_ENV__\\n'; env -0"]
        p.standardInput = FileHandle.nullDevice
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        if (try? p.run()) != nil {
            let deadline = Date().addingTimeInterval(8)
            var data = Data()
            let reader = DispatchQueue(label: "hc.env")
            let done = DispatchSemaphore(value: 0)
            reader.async { data = out.fileHandleForReading.readDataToEndOfFile(); done.signal() }
            if done.wait(timeout: .now() + deadline.timeIntervalSinceNow) == .timedOut { p.terminate() } else { p.waitUntilExit() }
            if let s = String(data: data, encoding: .utf8) {
                if let r = s.range(of: "__HC_CLAUDE__") {
                    claude = String(s[r.upperBound...].prefix { $0 != "\n" })
                }
                if let r = s.range(of: "__HC_ENV__\n") {
                    var shellEnv: [String: String] = [:]
                    for item in s[r.upperBound...].split(separator: "\0") {
                        guard let eq = item.firstIndex(of: "=") else { continue }
                        shellEnv[String(item[..<eq])] = String(item[item.index(after: eq)...])
                    }
                    if shellEnv["PATH"] != nil { env = shellEnv }
                }
            }
        }
        // So Claude doesn't think it's being launched by another Claude.
        for k in env.keys where k == "CLAUDECODE" || k.hasPrefix("CLAUDE_CODE_ENTRYPOINT") || k.hasPrefix("CLAUDE_CODE_SSE") || k.hasPrefix("CLAUDE_JOB") {
            env.removeValue(forKey: k)
        }
        for k in ["TERM_PROGRAM", "TERM_PROGRAM_VERSION", "TERM_SESSION_ID", "ITERM_SESSION_ID", "_", "SHLVL", "OLDPWD", "PWD"] { env.removeValue(forKey: k) }
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        if env["LANG"] == nil { env["LANG"] = "en_US.UTF-8" }
        if claude.isEmpty || !claude.hasPrefix("/") {
            let fallback = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/claude").path
            claude = FileManager.default.isExecutableFile(atPath: fallback) ? fallback : "/opt/homebrew/bin/claude"
        }
        return (env, claude)
    }
}

/// Terminal with file drag-and-drop and image pasting for Claude Code.
final class HCTerminalView: LocalProcessTerminalView {
    /// The clipboard; tests use one of their own.
    static var board = NSPasteboard.general

    /// Sees what goes to the program, to know whether there is unsent text.
    var onInput: ((ArraySlice<UInt8>) -> Void)?

    /// tmux asks what terminal this is once, when it connects. Later questions come from the program inside it,
    /// and tmux would type those answers into its message box.
    private var answered = Set<String>()

    override func send(source: TerminalView, data: ArraySlice<UInt8>) {
        if remoteHost != nil, let r = Remote.reply(data) {
            if answered.insert(r).inserted { super.send(source: source, data: data) }
            return
        }
        // Ctrl+V makes the program look for an image in the clipboard of its machine, which isn't this one.
        if remoteHost != nil, Remote.isControlV(data) {
            let files = clipboardFiles()
            if !files.isEmpty { give(files); return }
        }
        if data.elementsEqual([13]) || data.elementsEqual("\u{1b}[13u".utf8) {
            if !passing, holdsReturn?() == true { return }
            pasted = []
        } else if data.first == 3 { pasted = [] } else if data.starts(with: "\u{1b}[200~".utf8) {
            pasted.append(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\u{1b}[200~", with: "").replacingOccurrences(of: "\u{1b}[201~", with: ""))
        }
        onInput?(data)
        super.send(source: source, data: data)
    }

    /// Return is about to send what is written: true, not yet.
    var holdsReturn: (() -> Bool)?
    private var passing = false
    /// The long texts pasted since the last Return: the box only says how many lines they have.
    private(set) var pasted: [String] = []

    /// A Return of the app, not yours.
    func sendReturn() {
        passing = true
        send(txt: "\r")
        passing = false
    }

    /// Adds a long text to the box, and goes on once the program has taken it.
    func paste(text: String, then: @escaping () -> Void) {
        send(txt: getTerminal().bracketedPasteMode ? "\u{1b}[200~" + text + "\u{1b}[201~" : text.replacingOccurrences(of: "\n", with: " "))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 + Double(text.count) / 40_000, execute: then)
    }

    /// Claude's finished answers, to write next to each one when it ended.
    var turns: [FinishedTurn] = [] { didSet { if turns != oldValue { updateTurnTimes() } } }
    private var timeLabels: [TurnTimeLabel] = []
    private var timesQueued = false

    /// Any change on screen (output, scrolling, size) goes through here.
    override func viewWillDraw() {
        super.viewWillDraw()
        linkHover?.contentChanged()
        guard !timesQueued, !turns.isEmpty || !timeLabels.isEmpty else { return }
        timesQueued = true
        DispatchQueue.main.async { [weak self] in
            self?.timesQueued = false
            self?.updateTurnTimes()
        }
    }

    private func updateTurnTimes() {
        let term = getTerminal()
        let cell = caretFrame.height
        var found: [(row: Int, date: Date)] = []
        if cell > 0, !turns.isEmpty {
            let rows = (0..<term.rows).map { term.getLine(row: $0)?.translateToString(trimRight: true) ?? "" }
            found = FinishedTurn.labels(rows: rows, turns: turns).map { ($0.key, $0.value) }.sorted { $0.row < $1.row }
        }
        while timeLabels.count < found.count {
            let l = TurnTimeLabel(labelWithString: "")
            timeLabels.append(l)
            addSubview(l)
        }
        for (i, l) in timeLabels.enumerated() {
            guard i < found.count else { if !l.isHidden { l.isHidden = true }; continue }
            let text = "✓ " + finishedText(found[i].date)
            if l.stringValue != text { l.stringValue = text }
            let font = NSFont.systemFont(ofSize: max(9, self.font.pointSize * 0.8))
            if l.font != font { l.font = font }
            let color = nativeForegroundColor.withAlphaComponent(0.5)
            if l.textColor != color { l.textColor = color }
            let size = l.intrinsicContentSize
            let right = min(frame.width - 18, getOptimalFrameSize().width)
            let y = frame.height - cell * CGFloat(found[i].row + 1) + (cell - size.height) / 2
            let f = NSRect(x: (right - size.width - 6).rounded(), y: y.rounded(), width: size.width + 6, height: size.height)
            if l.frame != f { l.frame = f }
            if l.isHidden { l.isHidden = false }
        }
    }

    /// Folder the relative paths on screen start from.
    var linkFolder = ""
    private(set) var linkHover: LinkHover?
    /// Press on a link, kept from the program until it's clear whether it is a click or a drag.
    private var pressed: (event: NSEvent, target: LinkTarget)?
    /// Text whose paths were last looked for in the other machine, not to work them out on every move of the mouse.
    var lookedText: [Character] = []
    var lookedPaths: Set<String> = []
    /// Click on something not yet known to be a link, because the other machine hadn't answered.
    private var early: (row: Int, col: Int, at: Date)?

    /// The other machine has answered which files exist.
    func foundThere() {
        linkHover?.recheck()
        guard let e = early else { return }
        early = nil
        if Date().timeIntervalSince(e.at) < 4, let l = link(row: e.row, col: e.col) { open(l.target) }
    }

    private func open(_ target: LinkTarget) {
        guard case .remote(let e) = target, let host = remoteHost else { target.open(); return }
        func say(_ title: String, _ text: String) -> NSAlert { let a = NSAlert(); a.messageText = title; a.informativeText = text; return a }
        let name = (e.path as NSString).lastPathComponent
        if e.isFolder {
            doing.append(tr("Opening \(name)…"))
            RemoteDisk.open(e.path, on: host) { [weak self] in self?.doing.removeFirst() }
            return
        }
        if e.size > 500_000_000 {
            let a = say(tr("Download \(name)?"), tr("It takes \(ByteCountFormatter.string(fromByteCount: Int64(e.size), countStyle: .file))."))
            a.addButton(withTitle: tr("Download")); a.addButton(withTitle: tr("Cancel"))
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        doing.append(tr("Downloading \(name)…"))
        RemoteFiles.of(host).download(e) { [weak self] file in
            self?.doing.removeFirst()
            guard let file else { say(tr("Could not download \(name)"), tr("Check the connection (does it need a VPN?) and try again.")).runModal(); return }
            if let i = LinkTarget.intercept { i(.file(file.path)) } else { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        linkHover = LinkHover(self)
    }

    // A click on a link opens it. Claude Code takes the clicks in full screen, so they are caught before.
    override func mouseDown(with event: NSEvent) {
        pressed = nil
        if event.clickCount == 1, event.modifierFlags.isDisjoint(with: [.shift, .option, .control]),
           let c = cell(at: event), let l = link(row: c.row, col: c.col) {
            pressed = (event, l.target)
            window?.makeFirstResponder(self)
            return
        }
        early = remoteHost != nil && event.clickCount == 1 ? cell(at: event).map { ($0.row, $0.col, Date()) } : nil
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if let p = pressed {
            let a = p.event.locationInWindow, b = event.locationInWindow
            guard hypot(a.x - b.x, a.y - b.y) > 4 else { return }
            pressed = nil
            super.mouseDown(with: p.event) // selecting text that starts on a link
        }
        early = nil
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if let p = pressed { pressed = nil; open(p.target); return }
        super.mouseUp(with: event)
    }

    override func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        if let t = target(written: link) { open(t) }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Set when the program runs on another machine: files are copied there first.
    var remoteHost: String?

    func give(_ files: [URL]) {
        guard let host = remoteHost else { send(txt: files.map { shellQuote($0.path) }.joined(separator: " ") + " "); return }
        doing.append(tr("Copying to \(host)…"))
        Remote.upload(files, to: host) { [weak self] paths in
            self?.doing.removeFirst()
            guard let self, let paths else {
                let a = NSAlert()
                a.messageText = tr("Couldn't copy to \(host)")
                a.informativeText = tr("Check the connection (does it need a VPN?) and try again.")
                a.runModal()
                return
            }
            // As a paste, Claude attaches an image instead of writing its path.
            let pastes = self.getTerminal().bracketedPasteMode
            for p in paths { self.send(txt: pastes ? "\u{1b}[200~" + self.shellQuote(p) + "\u{1b}[201~ " : self.shellQuote(p) + " ") }
        }
    }

    /// What is under way with the other machine: it takes a moment, so it is said on screen.
    private var doing: [String] = [] {
        didSet {
            guard let last = doing.last else { copyLabel.removeFromSuperview(); return }
            copyLabel.stringValue = " " + last + " "
            copyLabel.sizeToFit()
            copyLabel.setFrameOrigin(NSPoint(x: bounds.maxX - copyLabel.frame.width - 24, y: isFlipped ? 4 : bounds.maxY - copyLabel.frame.height - 4))
            addSubview(copyLabel)
        }
    }
    private lazy var copyLabel: TurnTimeLabel = {
        let l = TurnTimeLabel(labelWithString: "")
        l.font = .systemFont(ofSize: 12, weight: .semibold)
        l.textColor = .white
        l.drawsBackground = true
        l.backgroundColor = .controlAccentColor
        return l
    }()

    /// The copied files or, if there are none, the copied image.
    private func clipboardFiles() -> [URL] {
        if let urls = Self.board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { return urls }
        return Self.board.string(forType: .string) == nil ? clipboardImage().map { [$0] } ?? [] : []
    }

    /// The clipboard's image as a file, to copy it to the other machine.
    private func clipboardImage() -> URL? {
        let pb = Self.board
        guard let png = pb.data(forType: .png) ?? pb.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) else { return nil }
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("hypercoder-\(UUID().uuidString.prefix(8)).png")
        return (try? png.write(to: f)) == nil ? nil : f
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL], !urls.isEmpty else { return false }
        give(urls)
        return true
    }

    override func paste(_ sender: Any) {
        let pb = Self.board
        // Files first: Finder also puts their names as text.
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            give(urls)
            return
        }
        if pb.string(forType: .string) == nil {
            if pb.canReadItem(withDataConformingToTypes: [NSPasteboard.PasteboardType.png.rawValue, NSPasteboard.PasteboardType.tiff.rawValue]) {
                if remoteHost != nil { if let f = clipboardImage() { give([f]) }; return }
                send([0x16]) // Ctrl+V: Claude Code reads the image from the clipboard
                return
            }
        }
        super.paste(sender)
    }

    private func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// A Claude Code session open inside Hypercoder.
@MainActor
final class TerminalSession: NSObject, LocalProcessTerminalViewDelegate {
    private(set) var sessionId: String
    /// New Codex or Cursor session whose real id isn't known yet (`sessionId` is provisional).
    private(set) var unidentified = false
    /// Runs on another machine: the process here is just the SSH connection.
    let remote: RemoteSession?
    func identify(_ id: String) { sessionId = id; unidentified = false }
    let project: String
    let cwd: String
    let view: HCTerminalView
    private(set) var pid: Int32 = 0
    var running = false
    var onExit: ((TerminalSession) -> Void)?
    /// Last time it was on screen or received something from you.
    var lastUsed = Date()
    private(set) var draft = DraftTracker()
    func clearDraft() { draft = DraftTracker() }
    /// It has already been ready to be written to (Outbox).
    var opened = false

    /// What is written in the agent's box, as its terminal shows it.
    var boxText: String { Suggest.written(in: screenRows) }
    var hasBox: Bool { Suggest.boxRow(in: screenRows) != nil }
    /// From the top of that box to the bottom of the terminal.
    var boxHeight: CGFloat {
        let rows = screenRows
        guard let r = Suggest.boxRow(in: rows) else { return 0 }
        // With the line above it.
        return min(CGFloat(rows.count - r + 1), CGFloat(rows.count) / 2) * view.bounds.height / CGFloat(max(1, rows.count))
    }
    private var screenRows: [String] {
        let t = view.getTerminal()
        return (0..<t.rows).map { t.getLine(row: $0)?.translateToString(trimRight: true) ?? "" }
    }

    /// The whole screen as text, without the empty lines at the end.
    var screenText: String {
        var rows = screenRows
        while rows.last?.isEmpty == true { rows.removeLast() }
        return rows.joined(separator: "\n")
    }

    func shows(_ text: String) -> Bool { screenRows.contains { $0.contains(text) } }

    let kind: AgentKind

    // Codex and Cursor don't publish what they are doing, but they spin a wheel in the terminal's title while they work.
    private var status = AgentStatus.idle
    private var statusAt = Date().timeIntervalSince1970 * 1000
    private var promptedAt = 0.0
    private var asked = false

    enum AgentStatus: String { case idle, busy, waiting }

    /// «⠋ …» working · «[ ! ] Action Required | …» (Codex) or «? Action required - ⠋ - …» (Cursor) asking for permission.
    nonisolated static func agentStatus(title: String) -> AgentStatus {
        if title.prefix(24).range(of: "action required", options: .caseInsensitive) != nil { return .waiting }
        return title.unicodeScalars.first.map { (0x2801...0x28FF).contains($0.value) } ?? false ? .busy : .idle
    }

    private func titleChanged(_ title: String) {
        if title.hasPrefix(RemoteLink.mark) {
            guard remote != nil else { return }
            RemoteLinks.shared.take(title, self, working: status == .busy)
            // Opened again: what it was doing before no longer counts.
            if case .resumed = RemoteLinks.shared.all[sessionId]?.news { status = .idle; AppStore.shared.forgetStatus(sessionId) }
            return
        }
        // They also spin it while starting; that isn't work you asked for.
        guard kind != .claude || remote != nil else { return }
        let new = Self.agentStatus(title: title)
        // Claude's mark is ours, so its name can also be read while it works.
        if let r = remote, !r.isCloud, new == .idle || (new == .busy && kind == .claude), let name = Remote.sessionTitle(title, folder: (r.dir as NSString).lastPathComponent, host: r.host) {
            AppStore.shared.remoteTitle(name, for: sessionId)
        }
        guard asked else { return }
        guard new != status else { return }
        statusAt = Date().timeIntervalSince1970 * 1000
        if status == .idle { promptedAt = statusAt }
        status = new
        if remote != nil { AppStore.shared.remoteActivity(sessionId) }
    }

    /// Whether Claude has ever published this session: from then on, what it publishes is what counts.
    private var published = false

    /// Local Claude session that is running but still unpublished after a while: it is waiting for an answer to open.
    func openingQuestion(published pids: Set<Int32>) -> LiveInfo? {
        guard running, kind == .claude, remote == nil else { return nil }
        if pids.contains(pid) { published = true }
        guard Self.isStuckOpening(published: published, seconds: Date().timeIntervalSince1970 - statusAt / 1000) else { return nil }
        return LiveInfo(pid: pid, sessionId: sessionId, cwd: cwd, status: AgentStatus.waiting.rawValue, kind: "", entrypoint: "cli", name: nil, nameSource: nil,
                        promptedAt: 0, statusUpdatedAt: statusAt)
    }
    /// What it asks before starting, if it is on screen.
    var openingPrompt: TerminalPrompt? {
        guard running, !published, kind == .claude, remote == nil, command == nil else { return nil }
        return TerminalPrompt.menu(in: screenRows)
    }
    /// A question whose options have no numbers: before starting, or later (computer use, for example) while Claude says it waits.
    var menuPrompt: TerminalPrompt? {
        if let p = openingPrompt { return p }
        return saysItWaits ? TerminalPrompt.menu(in: screenRows) : nil
    }
    /// Claude publishes that it is waiting for an answer.
    var saysItWaits: Bool {
        guard running, kind == .claude, remote == nil, command == nil else { return false }
        return AppStore.shared.live.first { $0.pid == pid }?.status == AgentStatus.waiting.rawValue
    }
    nonisolated static func isStuckOpening(published: Bool, seconds: Double) -> Bool { !published && seconds >= 10 }

    /// The same data Claude publishes about its own sessions.
    var liveInfo: LiveInfo {
        var status = status
        // An older Claude may not publish that it is asking for something: look for the menu on screen.
        if kind == .claude, status == .idle, asked, TerminalPrompt.detect(in: view.getTerminal()) != nil { status = .waiting }
        return LiveInfo(pid: pid, sessionId: sessionId, cwd: cwd, status: status.rawValue, kind: "", entrypoint: "cli", name: nil, nameSource: nil,
                        promptedAt: promptedAt, statusUpdatedAt: statusAt, agent: kind, host: remote?.host)
    }

    /// Color theme of this terminal.
    private(set) var isLight = false
    /// Its program can go from light to dark while open: Claude with its «auto» theme asks the terminal for its background
    /// when told that it changed, and Cursor watches the system's by itself.
    private var followsTheme = false

    /// Changes to light or dark without reopening, if the program can.
    func follow(light: Bool) {
        guard running, isLight != light, followsTheme, kind != .cursor || AppStore.shared.claudeTheme == "auto" else { return }
        isLight = light
        applyColors()
        if kind == .claude { view.send(txt: "\u{1b}[?997;\(light ? 2 : 1)n") }
    }
    /// It has to be reopened to take the current theme. A cloud session only shows how it was created.
    func needsTheme(light: Bool) -> Bool { running && remote?.isCloud != true && isLight != light }

    func applyColors() {
        func c(_ hex: UInt32) -> SwiftTerm.Color {
            SwiftTerm.Color(red: UInt16((hex >> 16) & 0xff) * 257, green: UInt16((hex >> 8) & 0xff) * 257, blue: UInt16(hex & 0xff) * 257)
        }
        if isLight {
            view.nativeBackgroundColor = terminalCardLight
            view.nativeForegroundColor = NSColor(calibratedRed: 0.12, green: 0.12, blue: 0.14, alpha: 1)
            view.installColors([
                c(0x1F1F24), c(0xC4314B), c(0x2E7D4F), c(0x9A6700), c(0x2F6FDB), c(0x8E44C4), c(0x177E8C), c(0x6E6E78),
                c(0x55555F), c(0xD9485F), c(0x3A9A63), c(0xB07A00), c(0x4A84E6), c(0xA35BD6), c(0x1E96A6), c(0x9A9AA4),
            ])
        } else {
            view.nativeBackgroundColor = terminalCardDark
            view.nativeForegroundColor = NSColor(calibratedWhite: 0.92, alpha: 1)
            view.installColors([
                c(0x2A2A31), c(0xE5787F), c(0x9CCB86), c(0xE8C37A), c(0x6FA8F2), c(0xC792EA), c(0x5FC4CF), c(0xD6D6DC),
                c(0x5C5C68), c(0xF0959B), c(0xB5DDA0), c(0xF2D49A), c(0x93C0F7), c(0xD8B0F2), c(0x8AD8E0), c(0xF4F4F7),
            ])
        }
        (view.superview?.superview as? TerminalHost.Frame)?.setCard(light: isLight)
    }

    init(sessionId: String, project: String, cwd: String, kind: AgentKind = .claude, remote: RemoteSession? = nil) {
        self.kind = kind
        self.remote = remote
        self.sessionId = sessionId
        self.project = project
        self.cwd = cwd
        self.view = HCTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        super.init()
        view.processDelegate = self
        view.linkFolder = remote == nil ? cwd : remote!.isCloud ? "" : "~/" + remote!.dir
        view.remoteHost = remote.flatMap { $0.isCloud ? nil : $0.host }
        view.onInput = { [weak self] bytes in
            MainActor.assumeIsolated {
                self?.draft.typed(bytes)
                // Enter, plain or in the extended keyboard encoding.
                if bytes.contains(13) || bytes.starts(with: Array("\u{1b}[13".utf8)) { self?.asked = true }
            }
        }
        view.holdsReturn = { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.draft.hasDraft, Consensus.shared.isOn(self.sessionId) else { return false }
                return Consensus.shared.takes(ConsensusText.expand(self.boxText, pastes: self.view.pasted.filter { $0.contains("\n") || $0.count > 200 }), session: self, inTerminal: true)
            }
        }
        view.optionAsMetaKey = false // Option+2 = @, Option+º = \ on a Spanish keyboard
        view.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        view.lineSpacing = 1.22 // more space between lines and paragraphs (adjustable in Settings)
        view.caretColor = NSColor.systemOrange
        // Light or dark according to the theme the session opens with. It only changes while open together with
        // the program (`follow`), which colors its text according to its own theme.
        isLight = (kind == .local ? nil : remote?.light) ?? MainActor.assumeIsolated { AppStore.shared.terminalIsLight }
        applyColors()
    }

    func applyFont(scale: Double) {
        let store = AppStore.shared
        let size = (store.terminalFontSize * scale).rounded()
        if view.font.pointSize != size {
            view.font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        }
        let spacing = CGFloat(store.terminalLineSpacing)
        if abs(view.lineSpacing - spacing) > 0.001 { view.lineSpacing = spacing }
    }

    /// Runs this instead of the agent.
    var command: TerminalCommand?
    /// Runs this before connecting with the other machine.
    var setup: [String] = []

    /// Everything printed so far.
    var output: String { String(decoding: view.getTerminal().getBufferAsData(), as: UTF8.self) }

    /// It was opened showing only your last message and the result.
    private(set) var onlyResults = false

    /// Claude's focus view needs its full-screen drawing, which stays inside this terminal.
    nonisolated static func claudeSettings(theme: String, onlyResults: Bool, permissions: [String: [String]]? = nil) -> String {
        let p = permissions.flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys, .withoutEscapingSlashes]) }
        return "{\"theme\":\"\(theme)\"" + (onlyResults ? ",\"tui\":\"fullscreen\",\"viewMode\":\"focus\"" : "")
            + (p.map { ",\"permissions\":" + String(decoding: $0, as: UTF8.self) } ?? "") + "}"
    }

    func start(resume: Bool, opening: [String] = []) {
        var env = ShellEnv.get().env
        var exe: String
        var args: [String]
        if let c = command {
            (exe, args) = (c.path, c.args)
            unidentified = c.opensSession
        } else if let remote {
            (exe, args) = Remote.command(remote, setup: setup, trusts: MainActor.assumeIsolated { AppStore.shared.serverTrusts }, extra: remote.localArguments(spanish: AppLanguage.isSpanish) + opening)
            followsTheme = kind == .local // it paints with the colors of the terminal
            asked = resume || !opening.isEmpty // it may be working since before connecting
        } else if kind == .claude {
            exe = AppStore.shared.claudeProgram
            args = resume ? ["--resume", sessionId] : ["--session-id", sessionId]
            let theme = MainActor.assumeIsolated { AppStore.shared.openingTheme }
            followsTheme = theme == "auto"
            onlyResults = MainActor.assumeIsolated { AppStore.shared.onlyResults }
            let permissions = MainActor.assumeIsolated { AppStore.shared.quickChatPermissions(project) }
            args += ["--settings", Self.claudeSettings(theme: theme, onlyResults: onlyResults, permissions: permissions)] + opening
        } else {
            unidentified = !resume
            if !opening.isEmpty { asked = true } // it starts with a message already sent
            let cmd = AgentProgram.command(kind, id: resume ? sessionId : nil, env: env)
            exe = cmd?.path ?? kind.resumeCommand(id: "").program
            args = (cmd?.args ?? []) + opening
            if kind == .cursor, env["GROK_THEME"] == nil {
                let settings = try? String(contentsOf: Paths.home.appendingPathComponent(".grok/config.toml"), encoding: .utf8)
                followsTheme = MainActor.assumeIsolated { AppStore.shared.claudeTheme == "auto" }
                env["GROK_THEME"] = AgentProgram.cursorTheme(light: followsTheme ? nil : isLight, settings: settings ?? "")
                if env["GROK_THEME"] == nil { followsTheme = false }
            }
        }
        // Claude stops using the saved setting after a few sessions cut short; this one it always follows.
        if onlyResults { env["CLAUDE_CODE_NO_FLICKER"] = "1"; env["CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN"] = nil }
        let dir = FileManager.default.fileExists(atPath: cwd) ? cwd : project
        view.startProcess(executable: exe, args: args,
                          environment: env.map { "\($0.key)=\($0.value)" },
                          execName: (exe as NSString).lastPathComponent, currentDirectory: dir)
        pid = view.process.shellPid
        running = pid > 0
    }

    func stop() {
        guard running else { return }
        // Only signals: SwiftTerm's terminate() stops watching the process, so its end would never be
        // reported (onExit) nor the process reaped.
        let pid = pid
        guard pid > 0 else { return }
        kill(pid, SIGHUP)
        kill(pid, SIGTERM)
        // Still there after a while: force it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            MainActor.assumeIsolated { if let self, self.running { kill(pid, SIGKILL) } }
        }
    }

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.titleChanged(title) } }
    }
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.running = false
                self.onExit?(self)
            }
        }
    }
}

/// Hosts a session's terminal view in SwiftUI, without recreating it when switching sessions.
/// Background color of the terminal card (the same the terminal uses).
let terminalCardDark = NSColor(calibratedRed: 0.125, green: 0.125, blue: 0.14, alpha: 1)
let terminalCardLight = NSColor(calibratedRed: 0.985, green: 0.985, blue: 0.99, alpha: 1)

/// Hosts a session's terminal inside a card with margins and soft corners,
/// without recreating it when switching sessions.
struct TerminalHost: NSViewRepresentable {
    let view: NSView

    /// Outer background (like the window) and, inside it, the rounded card with the terminal.
    final class Frame: NSView {
        let card = NSView()
        static let outer: CGFloat = 10      // gap between the card and the panel
        static let innerX: CGFloat = 28     // left and right text margin
        static let innerY: CGFloat = 20     // top and bottom text margin

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            card.wantsLayer = true
            card.layer?.backgroundColor = terminalCardDark.cgColor
            card.layer?.cornerRadius = 10
            card.layer?.cornerCurve = .continuous
            card.layer?.borderWidth = 1
            card.layer?.borderColor = NSColor.white.withAlphaComponent(0.07).cgColor
            card.layer?.masksToBounds = true
            addSubview(card)
        }
        required init?(coder: NSCoder) { fatalError() }

        func setCard(light: Bool) {
            card.layer?.backgroundColor = (light ? terminalCardLight : terminalCardDark).cgColor
            card.layer?.borderColor = (light ? NSColor.black.withAlphaComponent(0.09) : NSColor.white.withAlphaComponent(0.07)).cgColor
        }

        override func layout() {
            super.layout()
            card.frame = bounds.insetBy(dx: Self.outer, dy: Self.outer)
            // Reading width: very long lines are tiring; the terminal is centered with a maximum width (Settings).
            let inner = card.bounds.insetBy(dx: Self.innerX, dy: Self.innerY)
            let maxW = CGFloat(MainActor.assumeIsolated { AppStore.shared.terminalMaxWidth })
            let w = maxW > 0 ? min(inner.width, maxW) : inner.width
            card.subviews.first?.frame = NSRect(x: inner.minX + (inner.width - w) / 2, y: inner.minY, width: w, height: inner.height)
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        }
    }

    func makeNSView(context: Context) -> NSView {
        let c = Frame()
        attach(c)
        return c
    }

    func updateNSView(_ c: NSView, context: Context) {
        attach(c)
        c.needsLayout = true // in case the reading width changes in Settings
    }

    private func attach(_ c: NSView) {
        guard let f = c as? Frame, f.card.subviews.first !== view else { return }
        f.card.subviews.forEach { $0.removeFromSuperview() }
        view.removeFromSuperview()
        view.autoresizingMask = []
        f.card.addSubview(view)
        if let tv = view as? HCTerminalView { f.setCard(light: tv.nativeBackgroundColor.brightnessComponentSafe > 0.5) }
        f.needsLayout = true
        f.layoutSubtreeIfNeeded()
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
    }
}

/// Empty area of the tab bar that moves the window (double-click to zoom).
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// A question with numbered options shown by Claude Code in the terminal (permissions, menus…).
struct TerminalPrompt: Equatable {
    let question: String
    let options: [(key: String, label: String)]
    /// What it explains under the question.
    var detail = ""
    /// Without numbers, it is answered with the arrows: the option that is chosen now.
    var chosen: Int?

    /// Claude's questions whose options have no numbers (trust this folder, permissions for computer use…):
    /// a heading under a line, an explanation, the options and «enter to confirm».
    static func menu(in rows: [String]) -> TerminalPrompt? {
        let lines = rows.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " │|╭╮╰╯")) }
        func isRule(_ l: String) -> Bool { l.count > 3 && l.allSatisfy { "─━▔".contains($0) } }
        guard let end = lines.lastIndex(where: { $0.lowercased().contains("enter to confirm") }),
              let mark = lines[..<end].lastIndex(where: { $0.hasPrefix("❯") }) else { return nil }
        func isOption(_ i: Int) -> Bool { lines.indices.contains(i) && i < end && !lines[i].isEmpty && !isRule(lines[i]) }
        var a = mark, b = mark
        while isOption(a - 1) { a -= 1 }
        while isOption(b + 1) { b += 1 }
        let options = lines[a...b].map { $0.hasPrefix("❯") ? $0.dropFirst().trimmingCharacters(in: .whitespaces) : $0 }
        // With boxes to tick, Enter alone doesn't choose.
        guard options.count > 1, !options.contains(where: { l in ["[", "☐", "☑", "◯", "◉"].contains { l.hasPrefix($0) } }) else { return nil }
        let top = lines[..<a].lastIndex(where: isRule).map { $0 + 1 } ?? 0
        let said = lines[top..<a].filter { !$0.isEmpty }
        return TerminalPrompt(question: said.first ?? "", options: options.enumerated().map { (key: "\($0.offset + 1)", label: $0.element) },
                              detail: said.dropFirst().joined(separator: "\n"), chosen: mark - a)
    }

    static func == (a: TerminalPrompt, b: TerminalPrompt) -> Bool {
        a.question == b.question && a.detail == b.detail && a.chosen == b.chosen && a.options.map(\.key) == b.options.map(\.key) && a.options.map(\.label) == b.options.map(\.label)
    }

    private static let optionRE = try! NSRegularExpression(pattern: "^[\\s│|]*(❯|>)?\\s*(\\d{1,2})[.)]\\s+(.+?)[\\s│|]*$")

    /// Looks in the last visible lines for a block of 2+ consecutive options, one marked with ❯.
    static func detect(in term: Terminal) -> TerminalPrompt? {
        let rows = term.rows
        var lines: [String] = []
        for r in max(0, rows - 30)..<rows {
            lines.append(term.getLine(row: r)?.translateToString(trimRight: true) ?? "")
        }
        var best: (start: Int, opts: [(String, String)], marked: Bool)?
        var i = 0
        while i < lines.count {
            var opts: [(String, String)] = []
            var marked = false
            var j = i
            while j < lines.count {
                let l = lines[j]
                let ns = l as NSString
                guard let m = optionRE.firstMatch(in: l, range: NSRange(location: 0, length: ns.length)) else { break }
                if m.range(at: 1).location != NSNotFound { marked = true }
                opts.append((ns.substring(with: m.range(at: 2)), ns.substring(with: m.range(at: 3))))
                j += 1
            }
            if opts.count >= 2, marked { best = (i, opts, marked) }
            i = max(j, i + 1)
        }
        guard let b = best else { return nil }
        // The question: the last non-empty line before the options.
        var q = ""
        var k = b.start - 1
        while k >= 0 {
            let t = lines[k].trimmingCharacters(in: CharacterSet(charactersIn: " │|╭╮╰╯─"))
            if !t.isEmpty { q = t; break }
            k -= 1
        }
        let clean: (String) -> String = { $0.replacingOccurrences(of: "\\s{2,}", with: " · ", options: .regularExpression) }
        return TerminalPrompt(question: q, options: b.opts.map { (key: $0.0, label: clean($0.1)) })
    }
}

extension NSColor {
    var brightnessComponentSafe: CGFloat { (usingColorSpace(.deviceRGB) ?? self).brightnessComponent }
}
