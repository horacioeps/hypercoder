import Foundation
import Testing
@testable import Hypercoder

private func scanned(custom: String? = nil, ai: String? = nil, first: String? = nil, last: String? = nil) -> ScannedSession {
    ScannedSession(id: "12345678-aaaa", cwd: "/w/p", file: URL(fileURLWithPath: "/x.jsonl"), modified: Date(),
                   customTitle: custom, aiTitle: ai, firstPrompt: first, lastPrompt: last)
}

private func live(name: String?, source: String?) -> LiveInfo {
    LiveInfo(pid: 1, sessionId: "12345678-aaaa", cwd: "/w/p", status: "idle", kind: "", entrypoint: "cli", name: name, nameSource: source,
             promptedAt: 0, statusUpdatedAt: 0)
}

@Suite struct TitleTests {
    @Test func yourNameWinsThenClaudesThenThePrompts() {
        let auto = live(name: "apps-mac-os-8a", source: "auto"), mine = live(name: "Mío", source: "user")
        #expect(AppStore.title(of: scanned(custom: "Menu bar", ai: "x"), live: mine) == "Menu bar")
        #expect(AppStore.title(of: scanned(ai: "De Claude"), live: mine) == "Mío")
        #expect(AppStore.title(of: scanned(ai: "De Claude"), live: auto) == "De Claude")
        #expect(AppStore.title(of: scanned(first: "a", last: "b"), live: auto) == "apps-mac-os-8a")
        #expect(AppStore.title(of: scanned(first: "a", last: "b\nc"), live: nil) == "b c")
        #expect(AppStore.title(of: scanned(first: "a"), live: nil) == "a")
        #expect(AppStore.title(of: scanned(), live: nil).contains("12345678"))
    }
}

@Suite struct ArchiveTests {
    private func row(_ s: RowState) -> SessionRow { SessionRow(id: "a", title: "", cwd: "", modified: Date(), file: nil, state: s) }

    @Test func archivedHereHidesUnlessRunningHere() {
        #expect(AppStore.isArchived(row(.archived), here: ["a"], inCursor: [], runningHere: false))
        #expect(AppStore.isArchived(row(.elsewhere("Cursor", busy: true)), here: ["a"], inCursor: [], runningHere: false))
        #expect(!AppStore.isArchived(row(.idleHere), here: ["a"], inCursor: [], runningHere: true))
    }

    @Test func archivedInCursorHidesOnlyWhileInactive() {
        #expect(AppStore.isArchived(row(.archived), here: [], inCursor: ["a"], runningHere: false))
        #expect(!AppStore.isArchived(row(.asleep), here: [], inCursor: ["a"], runningHere: false))
        #expect(!AppStore.isArchived(row(.archived), here: [], inCursor: ["b"], runningHere: false))
    }
}

@Suite struct SleepTests {
    let start = Date(timeIntervalSince1970: 1_000_000)

    private func blockers(_ status: String? = "idle", draft: Bool = false, history: Bool = true, scheduled: Bool = false,
                          children: [ChildProcess] = []) -> [StopBlocker] {
        SleepPolicy.blockers(status: status, draft: draft, hasHistory: history, scheduled: scheduled, children: children, sessionStarted: start)
    }

    @Test func onlyAQuietSessionCanSleep() {
        #expect(blockers() == [])
        #expect(blockers("busy") == [.working])
        #expect(blockers(nil) == [.working])
        #expect(blockers("waiting") == [.asking])
        #expect(blockers(draft: true) == [.draft])
        #expect(blockers(history: false) == [.noHistory])
        #expect(blockers(scheduled: true) == [.scheduled])
    }

    @Test func helpersCanBeClosedButRunningCommandsCannot() {
        let boot = start.addingTimeInterval(3), later = start.addingTimeInterval(900)
        #expect(blockers(children: [ChildProcess(name: "caffeinate", started: later), ChildProcess(name: "sourcekit-lsp", started: later),
                          ChildProcess(name: "node", started: boot)]) == [])
        #expect(blockers(children: [ChildProcess(name: "node", started: later)]) == [.background])
        #expect(blockers(children: [ChildProcess(name: "zsh", started: boot)]) == [.background])
    }

    @Test func theLatestActivityCounts() {
        let now = start
        let hourAgo = now.addingTimeInterval(-3600), justNow = now.addingTimeInterval(-60)
        #expect(SleepPolicy.isDue(minutes: 30, lastActivity: [hourAgo, hourAgo], now: now))
        #expect(!SleepPolicy.isDue(minutes: 30, lastActivity: [hourAgo, justNow], now: now))
        #expect(!SleepPolicy.isDue(minutes: 0, lastActivity: [hourAgo], now: now))
        #expect(!SleepPolicy.isDue(minutes: 30, lastActivity: [], now: now))
    }

    @Test func draftFollowsTheKeyboard() {
        func after(_ keys: String...) -> Bool {
            var d = DraftTracker()
            for k in keys { d.typed(ArraySlice(Array(k.utf8))) }
            return d.hasDraft
        }
        #expect(after("h", "o"))
        #expect(!after("h", "\r"))
        #expect(!after("hola\r"))
        #expect(after("h", "\\", "\r"))                      // "\" + Return: new line, still unsent
        #expect(!after("\u{1b}[A", "\u{1b}[I"))              // arrow, focus
        #expect(after("\u{1b}[200~pegado\u{1b}[201~"))
        #expect(!after("h", "\u{03}"))
    }

    @Test func seesARunningChildProcess() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sleep"); p.arguments = ["20"]
        try p.run()
        defer { p.terminate() }
        let info = SessionInspection.read(pid: getpid(), file: nil)
        #expect(info.children.contains { $0.name == "sleep" })
        #expect(info.started < Date())
    }
}

@Suite struct UpdateTests {
    private func stamp(_ n: UInt64) -> BundleStamp { BundleStamp(inode: n, size: 1, modified: 1) }

    @Test func needsTheNewAppToSettle() {
        var w = UpdateWatcher(atLaunch: stamp(1))
        w.check(stamp(1)); #expect(!w.available)
        w.check(nil); #expect(!w.available)          // being replaced
        w.check(stamp(2)); #expect(!w.available)     // just appeared
        w.check(stamp(2)); #expect(w.available)
        w.check(stamp(1)); w.check(stamp(1)); #expect(!w.available)
    }

    @Test func withoutABundleItNeverWarns() {
        var w = UpdateWatcher(atLaunch: nil)
        w.check(stamp(2)); w.check(stamp(2))
        #expect(!w.available)
    }
}

@Suite struct PathAndAgeTests {
    @Test func aFolderDoesNotContainItsLookalike() {
        #expect(isInside("/w/app/src", "/w/app"))
        #expect(isInside("/w/app/", "/w/app"))
        #expect(!isInside("/w/app-2", "/w/app"))
    }

    @Test func agesUseTheShortestUnit() {
        func age(_ s: Double) -> String { compactAge(Date().addingTimeInterval(-s)) }
        #expect(age(125) == "2m")
        #expect(age(7300) == "2h")
        #expect(age(3 * 86_400 + 5) == "3d")
        #expect(age(65 * 86_400) == "2mo")
    }

    @Test func aSessionShowsItsProjectEvenInAWorktree() {
        let wt = "/a/Repo/.claude/worktrees/fix"
        #expect(projectName(of: wt, projects: ["/a", "/a/Repo"]) == "Repo")
        #expect(projectName(of: wt, projects: []) == "Repo")
        #expect(projectName(of: "/b/Other", projects: ["/a/Repo"]) == "Other")
    }

    @Test func tabsOfDeletedWorktreesBecomeTheirRepository() {
        let dead = "/a/Repo/.claude/worktrees/old", alive = "/a/Repo/.claude/worktrees/new"
        #expect(withoutDeadWorktrees(["/b", dead, "/a/Repo", alive], exists: { $0 != dead }) == ["/b", "/a/Repo", alive])
        #expect(withoutDeadWorktrees(["/gone"], exists: { _ in false }) == ["/gone"])
    }
}

@Suite struct TurnTimeTests {
    let first = Date(timeIntervalSince1970: 1000), second = Date(timeIntervalSince1970: 2000)

    private var turns: [FinishedTurn] {
        var a = PreviewMessage(id: 2, kind: .assistant, text: "Hecho.\n\nEstá subido a `main`. Mira [la nota](nota.md).")
        a.finished = first
        var b = PreviewMessage(id: 5, kind: .assistant, text: "Enviado a **Rui**, con Marta en copia.")
        b.finished = second
        return FinishedTurn.from([PreviewMessage(id: 1, kind: .user, text: "hazlo"), a,
                                  PreviewMessage(id: 3, kind: .user, text: "envía AvePark"),
                                  PreviewMessage(id: 4, kind: .tools, text: "Usó 1 herramienta"), b])
    }

    @Test func eachAnswerGetsItsTimeInTheBlankRowBelowIt() {
        let rows = ["  Hecho.", "", "  Está subido a main. Mira la nota.", "", "❯ envía AvePark", "", "● Enviado a Rui, con Marta en", "  copia.", "", "────── Título ─", "❯ ", "──────"]
        #expect(FinishedTurn.labels(rows: rows, turns: turns) == [3: first, 8: second])
    }

    @Test func nothingIsShownWhenItIsNotSureOrClaudeAlreadySaysIt() {
        #expect(FinishedTurn.labels(rows: ["  otra cosa", "", "❯ /model"], turns: turns).isEmpty)
        #expect(FinishedTurn.labels(rows: ["  copia.", "✻ Cogitated for 1s · done 9:58 PM", "", "────", "❯ "], turns: turns).isEmpty)
        #expect(FinishedTurn.labels(rows: ["  copia.", "────", "❯ "], turns: turns).isEmpty)
    }
}

@Suite struct TabsTests {
    @Test func theLongestNamesShrinkFirstAndTheSelectedOneDoesNot() {
        #expect(TabsLayout.widths(ideal: [50, 200, 100], keep: 1, total: 400) == [50, 200, 100])
        #expect(TabsLayout.widths(ideal: [50, 200, 100], keep: nil, total: 250) == [50, 100, 100])
        #expect(TabsLayout.widths(ideal: [50, 200, 180], keep: 1, total: 340) == [50, 200, 90])
        #expect(TabsLayout.widths(ideal: [200, 200, 200], keep: 0, total: 210) == [200, 34, 34])
    }
}

@Suite struct AgentStatusTests {
    @Test func theTitleTellsWhatTheAgentIsDoing() {
        func status(_ t: String) -> TerminalSession.AgentStatus { TerminalSession.agentStatus(title: t) }
        #expect(status("⠴ - Responding - Números - grok") == .busy)
        #expect(status("⠋ Garden notes") == .busy)
        #expect(status("[ ! ] Action Required | Ejecuta comando") == .waiting)
        #expect(status("[ . ] Action Required | Ejecuta comando") == .waiting)
        #expect(status("? Action required - ⠙ - Delete the named file") == .waiting)
        #expect(status("Números - grok") == .idle)
        #expect(status("A long session name about an action required by the bank") == .idle)
        #expect(status("") == .idle)
    }
}

@Suite struct MemoryListTests {
    @Test func largestProjectFirstWithItsSessions() {
        func live(_ pid: Int32, _ cwd: String) -> LiveInfo {
            LiveInfo(pid: pid, sessionId: "s\(pid)", cwd: cwd, status: "idle", kind: "", entrypoint: "cli", name: nil, nameSource: nil, promptedAt: 0, statusUpdatedAt: 0)
        }
        var m = MemorySnapshot()
        m.app = 50
        m.perProject = ["/a": 30, "/b": 90, "/c": 0]
        m.perSession = ["s1": 30, "s2": 20, "s3": 70]
        let l = MemoryPart.list(m, projects: ["/a", "/b", "/c"], live: [live(1, "/a"), live(2, "/b"), live(3, "/b/x")])
        #expect(l.map(\.project) == ["/b", nil, "/a", "/c"])
        #expect(l[0].sessions.map(\.bytes) == [70, 20])
        #expect(l[3].sessions.isEmpty)
    }
}

@Suite struct GoldenRatioTests {
    @Test func onByDefaultAndBackAfterDraggingAPanel() {
        #expect(StyleFlags.classic.proporcion && StyleFlags.apple.proporcion)
        var s = StyleFlags.apple
        s.proporcion = false
        #expect(s.toSave(panelsDragged: true).proporcion)
        #expect(!s.toSave(panelsDragged: false).proporcion)
    }
}

@Suite struct ShortTitleTests {
    @Test func longMessagesAreCutAfterAWord() {
        #expect(shortTitle(" Water the\ngarden ") == "Water the garden")
        #expect(shortTitle("Water the garden now", max: 16) == "Water the…")
        #expect(shortTitle("Water the garden now", max: 17) == "Water the garden…")
        #expect(shortTitle(String(repeating: "a", count: 200)).count == 90)
    }
}

@Suite struct RemoteTests {
    @Test func onlyPlainMachineNamesReachSSH() {
        for ok in ["labserver", "me@server.example.org", "10.0.0.3"] { #expect(Remote.isValidHost(ok)) }
        for bad in ["", "-oProxyCommand=x", "a b", "a;b", "$(x)"] { #expect(!Remote.isValidHost(bad)) }
    }
    @Test func projectFoldersAreSafeThere() {
        #expect(Remote.folder(for: "/x/Documentación personal") == "Documentacion-personal")
        #expect(Remote.folder(for: "/x/a'; rm -rf b") == "a-rm--rf-b")
        #expect(Remote.folder(for: "/x/..") == "project")
    }
    @Test func titlesComeFromTheTerminal() {
        func t(_ s: String) -> String? { Remote.sessionTitle(s, folder: "Garden", host: "labserver") }
        #expect(t("✳ Buscar convocatorias") == "Buscar convocatorias")
        #expect(t("Números del 1 al 5 - grok") == "Números del 1 al 5")
        for none in ["✳ Claude Code", "Garden", "labserver", "me@labserver: ~", "~/hypercoder", ""] { #expect(t(none) == nil) }
    }
    @Test func automaticAnswersAreToldFromTyping() {
        func k(_ s: String) -> String? { Remote.reply(Array(s.utf8)[...]) }
        #expect(k("\u{1b}[?65;20;1c") == "da1" && k("\u{1b}[>65;20;1c") == "da2" && k("\u{1b}P>|SwiftTerm 1.21.0\u{1b}\\") == "dcs")
        #expect(k("\u{1b}]10;rgb:1/1/1\u{1b}\\") == "osc10" && k("\u{1b}]11;rgb:f/f/f\u{1b}\\") == "osc11")
        for typed in ["c", "hola", "\u{1b}", "\u{1b}[A", "\u{1b}[13;2u", "\u{1b}[200~abc\u{1b}[201~"] { #expect(k(typed) == nil) }
    }
    @Test func cursorFollowsTheThemeUnlessYouChoseOne() {
        #expect(AgentProgram.cursorTheme(light: true, settings: "[ui]\npermission_mode = \"x\"\nauto_light_theme = \"y\"") == "grokday")
        #expect(AgentProgram.cursorTheme(light: false, settings: "") == "groknight")
        #expect(AgentProgram.cursorTheme(light: nil, settings: "") == "auto")
        #expect(AgentProgram.cursorTheme(light: true, settings: "[ui]\n theme = \"tokyonight\"") == nil)
    }
    @Test func controlVInEveryEncoding() {
        func v(_ s: String) -> Bool { Remote.isControlV(Array(s.utf8)[...]) }
        #expect(v("\u{16}") && v("\u{1b}[118;5u") && v("\u{1b}[27;5;118~"))
        for other in ["v", "\u{3}", "\u{1b}[118;5:3u", "a\u{16}", ""] { #expect(!v(other)) }
    }
    @Test func claudesMarksInTheTitleAreUnderstood() {
        #expect(TerminalSession.agentStatus(title: "⠋ ✳ Garden notes") == .busy)
        #expect(TerminalSession.agentStatus(title: "? Action required - ✳ Garden notes") == .waiting)
        #expect(TerminalSession.agentStatus(title: "✳ Garden notes") == .idle)
        #expect(Remote.sessionTitle("⠋ ✳ Garden notes", folder: "Garden", host: "labserver") == "Garden notes")
    }
    @Test func theScriptIsValidBash() throws {
        let p = Process(), i = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/bash"); p.arguments = ["-n"]; p.standardInput = i
        try p.run()
        i.fileHandleForWriting.write(Data(Remote.script.utf8)); try i.fileHandleForWriting.close()
        p.waitUntilExit()
        #expect(p.terminationStatus == 0)
    }
}

@Suite struct CloudTests {
    @Test func addressIsReadEvenIfTheTerminalCutsIt() {
        let c = Cloud.created("Created cloud session: Arreglar el\n login\nView: https://claude.ai/code/session_014L3UU\nN1i3?from=cli&m=0\nResume with: claude --teleport session_014L3UUN1i3")
        #expect(c?.url == "https://claude.ai/code/session_014L3UUN1i3" && c?.title == "Arreglar el login")
        #expect(Cloud.created("Creating cloud agent\n{\"bcId\":\"bc-1\",\"url\":\"https://cursor.com/agents/bc-1\",\"branch\":\"main\"}")?.url == "https://cursor.com/agents/bc-1")
        #expect(Cloud.created("Error: Not uploading this working tree") == nil)
        #expect(Cloud.sessionId("https://claude.ai/code/session_01") == "session_01")
    }
    @Test func theTaskIsNeverTakenAsAnOption() {
        #expect(Cloud.create(.claude, task: "--help", claude: "/c").args == ["--cloud=--help"])
        #expect(Cloud.create(.cursor, task: "-x", session: "s", claude: "/c").args.suffix(2) == ["--session=s", "--message=-x"])
    }
    @Test func sessionsSavedBeforeTheCloudStillLoad() throws {
        let old = #"[{"id":"a","project":"/p","host":"labserver","kind":"codex","light":false,"named":false,"modified":1}]"#
        let r = try JSONDecoder().decode([RemoteSession].self, from: Data(old.utf8))
        #expect(r.first?.isCloud == false && r.first?.url == nil)
    }
    @Test func newCursorFormat() {
        let l = #"{"role":"user","message":{"content":[{"type":"text","text":"<timestamp>x</timestamp>\n<user_query>\nhola\n</user_query>"}]}}"# + "\n"
            + #"{"role":"assistant","message":{"content":[{"type":"text","text":"Voy"},{"type":"tool_use","name":"Read"}]}}"#
        let m = CursorCLISessions.newMessages(Data(l.utf8))
        #expect(m.map(\.role) == ["user", "assistant", "tool"] && m.first?.text == "hola")
        let active = Data(#"[{"session_id":"s1","pid":42},{"session_id":"s2","pid":43}]"#.utf8)
        #expect(AgentProgram.cursorActive(active, among: [1, 43]) == "s2" && AgentProgram.cursorActive(active, among: [7]) == nil)
    }
}

@Suite struct ProjectListTests {
    @Test @MainActor func heightFitsTheProjectsUnlessDragged() {
        #expect(ProjectList.height(content: 180, row: 30, dragged: 0, panel: 1000) == 180)
        #expect(ProjectList.height(content: 900, row: 30, dragged: 0, panel: 1000) == 400)
        #expect(ProjectList.height(content: 180, row: 30, dragged: 300, panel: 1000) == 300)
        #expect(ProjectList.height(content: 180, row: 30, dragged: 5, panel: 1000) == 30)
        #expect(ProjectList.height(content: 180, row: 30, dragged: 900, panel: 1000) == 700)
    }
}

@Suite struct WhereTests {
    @Test func saysAgentAndPlace() {
        #expect(whereText(.codex, host: "labserver") == "Codex · labserver")
        #expect(whereText(.claude, host: nil).hasPrefix("Claude · "))
        let cloud = whereText(.cursor, host: "")
        #expect(cloud.hasPrefix("Cursor CLI · ") && cloud != whereText(.cursor, host: nil))
    }
}

@Suite struct ProjectOrderTests {
    private func live(_ id: String, prompted: Double, status: Double) -> LiveInfo {
        LiveInfo(pid: 1, sessionId: id, cwd: "/p", status: "busy", kind: "", entrypoint: "cli", name: nil, nameSource: nil, promptedAt: prompted, statusUpdatedAt: status)
    }
    private func file(_ id: String, _ t: Double) -> ScannedSession {
        ScannedSession(id: id, cwd: "/p", file: URL(fileURLWithPath: "/x"), modified: Date(timeIntervalSince1970: t))
    }
    @Test func mostRecentFirstAndTheRestStay() {
        #expect(AppStore.ordered(["a", "b", "c", "d"], by: ["c": 5, "b": 9]) == ["b", "c", "a", "d"])
    }
    @Test func aWorkingSessionCountsByItsTurnsNotItsLines() {
        #expect(AppStore.lastActivity(of: "/p", scanned: [file("s", 900)], live: [live("s", prompted: 100_000, status: 200_000)]) == 200)
    }
    @Test func writingToAnArchivedSessionBringsItBack() {
        #expect(!AppStore.usedAgain(live("s", prompted: 0, status: 900), archivedAt: nil)) // just opened
        #expect(AppStore.usedAgain(live("s", prompted: 500, status: 900), archivedAt: nil))
        #expect(!AppStore.usedAgain(live("s", prompted: 500, status: 900), archivedAt: 600)) // from before archiving it
    }
    @Test func reopeningASessionIsNotActivity() {
        #expect(AppStore.lastActivity(of: "/p", scanned: [file("s", 50)], live: [live("s", prompted: 0, status: 900_000)]) == 50)
        #expect(AppStore.lastActivity(of: "/q", scanned: [], live: [live("s", prompted: 1, status: 900_000)]) == 0)
    }
}

@Suite struct NewSessionPaneTests {
    @Test func placesAreSavedAndRead() {
        for p in [RunPlace.mac, .cloud, .ssh("labserver")] { #expect(RunPlace(rawValue: p.rawValue) == p) }
        #expect(RunPlace(rawValue: "ssh") == .ssh("")) // from before there could be several
        #expect(RunPlace(rawValue: "moon") == nil)
    }
    @Test func severalMachines() {
        #expect(Remote.hosts("labserver") == ["labserver"])
        #expect(Remote.hosts(" labserver, me@other;labserver -oProxy=x ") == ["labserver", "me@other"])
        #expect(Remote.hosts("").isEmpty)
        #expect(Remote.configured("Host lab lab.example.org\n  HostName x\nHost *\nhost\tother\n") == ["lab", "other"])
    }
    @Test func readsWhatAMachineHas() {
        let out = "Welcome!\nhc|tmux||missing\nhc|codex|codex-cli 0.180.0-alpha.5.1|no\nhc|cursor||missing\nhc|claude|2.1.357 (Claude Code)|yes\n"
        let i = PlaceInfo.parse(out)
        #expect(i?.tmux == false)
        #expect(i?.agents == [.codex: AgentInfo(version: "0.180.0-alpha.5.1", account: .no), .cursor: AgentInfo(), .claude: AgentInfo(version: "2.1.357", account: .yes)])
        #expect(PlaceInfo.parse("Welcome!") == nil)
    }
    @Test func signedInOrNot() {
        #expect(AgentInfo.account("{\n  \"loggedIn\": true") == .yes)
        #expect(AgentInfo.account("{\n  \"loggedIn\": false") == .no)
        #expect(AgentInfo.account("Logged in using ChatGPT") == .yes)
        #expect(AgentInfo.account("Not logged in") == .no)
        #expect(AgentInfo.account("Error loading configuration") == .unknown)
    }
}

@Suite struct ProjectKindTests {
    @Test func theClosestLabelledFolderCounts() {
        let kinds: [String: ProjectKind] = ["/w": .work, "/w/music": .personal]
        #expect(ProjectKind.of("/w", kinds: kinds) == .work)
        #expect(ProjectKind.of("/w/tool/src", kinds: kinds) == .work)
        #expect(ProjectKind.of("/w/music/loops", kinds: kinds) == .personal)
        #expect(ProjectKind.of("/other", kinds: kinds) == nil) // hidden too
        #expect(ProjectKind.of("/work", kinds: kinds) == nil)
    }
    @Test func suggestsByFolder() {
        #expect(ProjectKind.guess("/Users/me/Documents/Personal/Home") == .personal)
        #expect(ProjectKind.guess("/Users/me/work/personality") == .work)
    }
}

@Suite struct ThreadTests {
    private func s(_ id: String, _ t: Double, _ m: String) -> SessionThread {
        SessionThread(id: id, created: Date(timeIntervalSince1970: t), messages: m.map { ThreadMessage(uuid: String($0), text: "") })
    }
    @Test func childrenLeaveTheirParentWhereTheyPart() {
        // b parts from a after 2 messages, c from b after 4, d from a at its end; x is another conversation.
        let trees = ThreadTree.build([s("c", 3, "12BCz"), s("a", 1, "1234"), s("x", 9, "9"), s("b", 2, "12BC"), s("d", 4, "1234"), s("empty", 5, "")])
        #expect(trees.count == 2)
        let t = trees.first { $0.id == "a" }!
        #expect(t.lanes.map(\.id) == ["a", "d", "b", "c"])
        #expect(t.lanes.map(\.parent) == [nil, "a", "a", "b"])
        #expect(t.lanes.map(\.start) == [0, 4, 2, 4])
        #expect(t.lanes.map(\.own.count) == [4, 0, 2, 1])
        #expect(t.lanes.map(\.depth) == [0, 1, 1, 2])
    }
    @Test func readsYourMessagesAndTheirAnswers() {
        let lines = [
            #"{"type":"user","uuid":"u1","timestamp":"2026-12-25T10:00:00Z","message":{"role":"user","content":"hola"}}"#,
            #"{"type":"assistant","uuid":"a1","message":{"content":[{"type":"text","text":"primera"}]}}"#,
            #"{"type":"user","uuid":"r1","message":{"content":[{"tool_use_id":"t","type":"tool_result","content":"x"}]}}"#,
            #"{"type":"assistant","uuid":"a2","message":{"content":[{"type":"text","text":"segunda"}]}}"#,
            #"{"type":"user","uuid":"m","isMeta":true,"message":{"content":"interno"}}"#,
            #"{"type":"user","uuid":"u2","message":{"content":[{"type":"text","text":"otra"}]}}"#,
        ]
        let d = Data(lines.joined(separator: "\n").utf8)
        let m = ThreadReader.messages(d)
        #expect(m.map(\.uuid) == ["u1", "u2"])
        #expect(ThreadReader.answer(d, after: m[0].offset) == "segunda")
        #expect(ThreadReader.answer(d, after: m[1].offset) == nil)
    }
}

@Suite struct SleepingSinceTests {
    @Test func sinceSurvivesARestart() {
        let z = SleepingSession(id: "a", project: "/p", cwd: "/p", pid: 1, since: Date(timeIntervalSince1970: 1_000))
        #expect(SleepingSession.since(saved: z.saved) == z.since)
        #expect(SleepingSession.since(saved: ["id": "a", "asleep": "1"]) == nil)
    }
    @Test func withoutASavedDateItSaysTheAgeOfTheLastMessage() {
        let hours = Date().addingTimeInterval(-3 * 3600 - 60), days = Date().addingTimeInterval(-2 * 86_400 - 60)
        var z = SleepingSession(id: "a", project: "/p", cwd: "/p", pid: 1)
        let bare = z.label(lastMessage: nil), old = z.label(lastMessage: days)
        z.since = hours
        let known = z.label(lastMessage: days)
        #expect(bare.isEmpty)
        #expect(old.hasSuffix("2d"))
        #expect(known == "3h")
    }
}

@Suite struct TaskSourceTests {
    private func task(_ text: String, _ path: String, notes: String? = nil) -> FaenaTask {
        FaenaTask(id: text, path: path, line: 1, raw: "- [ ] " + text, text: text, notes: notes)
    }
    private let projects = [TaskMatch.Candidate(path: "/p/Garden", names: ["Garden"]), .init(path: "/p/Garden tools", names: ["Garden tools"]),
                            .init(path: "/p/web", names: ["Mi página", "web"])]

    @Test func findsTheProject() {
        #expect(TaskMatch.project(of: task("Buy seeds", "Notes/Garden.md"), among: projects) == "/p/Garden")
        #expect(TaskMatch.project(of: task("GARDEN TOOLS · Sharpen", "Daily/2026-01-01.md"), among: projects) == "/p/Garden tools")
        #expect(TaskMatch.project(of: task("Plan", "Notes/Ideas for the garden.md"), among: projects) == "/p/Garden")
        #expect(TaskMatch.project(of: task("Colores", "Notes/Mi pagina.md"), among: projects) == "/p/web")
        #expect(TaskMatch.project(of: task("Look at the web", "Notes/The web.md"), among: projects) == nil)
    }
    @Test func listsTheCurrentProjectAndSearchesEverything() {
        let a = task("Water", "Garden.md"), b = task("Prune", "Garden.md"), c = task("Water bill", "Home.md")
        let owner = TaskMatch.know([a, b, c], among: projects)
        #expect(TaskMatch.list("", tasks: [c, a, b], known: owner, current: "/p/Garden") == [.note(path: "Garden.md", tasks: [a, b]), .task(a), .task(b)])
        #expect(TaskMatch.list("WATER", tasks: [c, a, b], known: owner, current: "/p/Garden") == [.task(a), .task(c)])
        #expect(TaskMatch.list("", tasks: [c, a, b], known: owner, current: nil).isEmpty)
    }
    @Test func isTypedInPiecesWithoutSendingIt() {
        #expect(TaskMatch.keystrokes("abcde\nf @g\n\u{1b}é", piece: 3) == ["abc", "de", "\u{1b}\r", "f @", "g ", "\u{1b}\r", "é"])
    }
    @Test func thePromptHasTheTaskItsNotesAndWhereItIs() {
        let t = task("Water [[Garden|the garden]] [▶ Claude: x](cursor://anthropic.claude-code/open?session=11111111-1111-4111-8111-111111111111)", "Garden.md", notes: "  Twice a week\n\n")
        let lines = TaskSource.task(t).prompt.split(separator: "\n")
        #expect(lines.count == 3 && lines[0].contains("Water the garden") && lines[1] == "Twice a week" && lines[2].hasSuffix("Garden.md"))
    }
}

@Suite struct HandoffTests {
    @Test func readsTheRequestOnceAndDropsOldOnes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let task = #"{"id":"a","path":"N.md","line":3,"raw":"- [ ] Water","text":"Water"}"#
        try #"{"project":"/p","prompt":"-x\nWater","mode":"auto","effort":"low","name":"Water","task":\#(task)}"#
            .write(to: dir.appendingPathComponent("1.json"), atomically: true, encoding: .utf8)
        try "no".write(to: dir.appendingPathComponent("2.json"), atomically: true, encoding: .utf8)
        let r = Handoff.take(from: dir)
        #expect(r.count == 1 && r[0].task?.line == 3)
        #expect(r[0].arguments == ["--permission-mode", "auto", "--effort", "low", "--name", "Water", "--", "-x\nWater"])
        #expect(Handoff.take(from: dir).isEmpty)
        try #"{"project":"/p","prompt":"x","mode":"--evil"}"#.write(to: dir.appendingPathComponent("3.json"), atomically: true, encoding: .utf8)
        #expect(Handoff.take(from: dir, now: Date().addingTimeInterval(200)).isEmpty)
        #expect(SessionRequest(project: "/p", prompt: "x", mode: "--evil").arguments == ["--", "x"])
    }
}

@Suite struct IdleSinceTests {
    private func live(prompted: Double) -> LiveInfo {
        LiveInfo(pid: 1, sessionId: "a", cwd: "/p", status: "idle", kind: "", entrypoint: "cli", name: nil, nameSource: nil, promptedAt: prompted, statusUpdatedAt: 9_000)
    }
    @Test func reopeningIsNotUsing() {
        #expect(AppStore.idleSince(live(prompted: 0), lastMessage: Date(timeIntervalSince1970: 4)) == 4_000)
        #expect(AppStore.idleSince(live(prompted: 8_000), lastMessage: Date(timeIntervalSince1970: 4)) == 9_000)
        #expect(AppStore.idleSince(live(prompted: 0), lastMessage: nil) == 9_000)
    }
}

@Suite struct ClaudeSettingsTests {
    @Test func areValidJSON() throws {
        func read(_ only: Bool) throws -> [String: String]? { try JSONSerialization.jsonObject(with: Data(TerminalSession.claudeSettings(theme: "dark", onlyResults: only).utf8)) as? [String: String] }
        #expect(try read(false) == ["theme": "dark"])
        #expect(try read(true) == ["theme": "dark", "tui": "fullscreen", "viewMode": "focus"])
    }
}

@Suite struct EndedSessionTests {
    private func closed(_ id: String, hoursAgo: Double, now: Date) -> EndedSession {
        EndedSession(info: LiveInfo(pid: 1, sessionId: id, cwd: "/p", status: "idle", kind: "", entrypoint: "cli", name: nil, nameSource: nil,
                                    promptedAt: 0, statusUpdatedAt: 0, agent: .codex), at: now.addingTimeInterval(-hoursAgo * 3600))
    }
    @Test func staysADayUnlessOpenedAgain() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let list = [closed("a", hoursAgo: 1, now: now), closed("b", hoursAgo: 5, now: now), closed("c", hoursAgo: 23, now: now), closed("d", hoursAgo: 25, now: now)]
        #expect(EndedSession.recent(list, open: ["b"], now: now).map(\.info.sessionId) == ["a", "c"])
        #expect(EndedSession.recent((0..<40).map { closed("s\($0)", hoursAgo: 1, now: now) }, open: [], now: now).count == 30)
    }
    @Test func survivesARestart() throws {
        let list = [closed("a", hoursAgo: 1, now: Date(timeIntervalSince1970: 1_000_000))]
        #expect(try JSONDecoder().decode([EndedSession].self, from: JSONEncoder().encode(list)) == list)
    }
}

@Suite struct OpeningQuestionTests {
    @Test func onlyASessionNeverPublishedIsStuck() {
        #expect(!TerminalSession.isStuckOpening(published: false, seconds: 3))
        #expect(TerminalSession.isStuckOpening(published: false, seconds: 30))
        #expect(!TerminalSession.isStuckOpening(published: true, seconds: 30))
    }
}

@Suite struct OpeningPromptTests {
    private let trust = ["", "────────────────", " Trust this folder?", " /w/Garden", " Files here can run code without asking.", "",
                         " ❯ No, continue without its permissions", "   Yes, I trust this folder", "", " enter to confirm · esc to cancel", "", ""]
    @Test func readsAQuestionWithoutNumbers() throws {
        let p = try #require(TerminalPrompt.menu(in: trust))
        #expect(p.question == "Trust this folder?" && p.detail == "/w/Garden\nFiles here can run code without asking.")
        #expect(p.options.map(\.label) == ["No, continue without its permissions", "Yes, I trust this folder"] && p.chosen == 0)
        var moved = trust; moved[6] = "   No, continue without its permissions"; moved[7] = " ❯ Yes, I trust this folder"
        #expect(TerminalPrompt.menu(in: moved)?.chosen == 1)
    }
    @Test func readsTheOneOfComputerUse() throws {
        let p = try #require(TerminalPrompt.menu(in: ["❯ Look at the app", "", "────────", "  Computer use needs macOS permissions", "", "   Accessibility: ✘ not granted", "",
                                                      "   ❯ Open System Settings → Accessibility", "     Try again", "", "  enter to confirm · esc to cancel"]))
        #expect(p.question == "Computer use needs macOS permissions" && p.options.map(\.label) == ["Open System Settings → Accessibility", "Try again"] && p.chosen == 0)
    }
    @Test func theBoxIsNotAQuestion() {
        #expect(TerminalPrompt.menu(in: ["────", "❯ Try something", "────", " auto mode on"]) == nil)
        #expect(TerminalPrompt.menu(in: ["────", " Servers", "", "❯ [x] one", "  [ ] two", "", "enter to confirm"]) == nil)
    }
}

@Suite struct DayPlanTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Madrid")!; return c }
    private func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    @Test func snoozeOptions() {
        let friday = at("2026-12-25T11:00:00+01:00"), monday = at("2026-12-28T08:00:00+01:00")
        #expect(SnoozeOption.hour.date(from: friday, calendar: cal) == at("2026-12-25T12:00:00+01:00"))
        #expect(SnoozeOption.tomorrow.date(from: friday, calendar: cal) == at("2026-12-26T09:00:00+01:00"))
        #expect(SnoozeOption.monday.date(from: friday, calendar: cal) == at("2026-12-28T09:00:00+01:00"))
        #expect(SnoozeOption.monday.date(from: monday.addingTimeInterval(7200), calendar: cal) == at("2027-01-04T09:00:00+01:00"))
        // Just after midnight, tomorrow is the next day.
        #expect(SnoozeOption.tomorrow.date(from: at("2026-12-25T00:30:00+01:00"), calendar: cal) == at("2026-12-26T09:00:00+01:00"))
    }
    @Test func moreSnoozeOptions() {
        let sunday = at("2026-12-27T17:02:00+01:00")
        #expect(SnoozeOption.laterToday.date(from: sunday, calendar: cal) == at("2026-12-27T20:00:00+01:00"))
        #expect(SnoozeOption.twoDays.date(from: sunday, calendar: cal) == at("2026-12-29T09:00:00+01:00"))
        #expect(SnoozeOption.monday.date(from: sunday, calendar: cal) == at("2026-12-28T09:00:00+01:00"))
        #expect(SnoozeOption.monday.date(from: at("2026-12-28T08:00:00+01:00"), calendar: cal) == at("2027-01-04T09:00:00+01:00"))
        #expect(SnoozeOption.week.date(from: sunday, calendar: cal) == at("2027-01-03T09:00:00+01:00"))
    }
    @Test func mostUsedSnoozes() {
        var c = cal; c.firstWeekday = 2; c.minimumDaysInFirstWeek = 4
        let friday = at("2026-12-25T11:00:00+01:00"), nextWed = at("2026-12-30T08:30:00+01:00")
        let wed = SnoozeRule.from(friday, to: nextWed, calendar: c), tomorrow = SnoozeRule.from(friday, to: at("2026-12-26T09:00:00+01:00"), calendar: c)
        #expect(wed == SnoozeRule(weekday: 4, time: 510) && tomorrow == SnoozeRule(days: 1, time: 540))
        #expect(wed.date(from: friday, calendar: c) == nextWed)
        #expect(wed.date(from: at("2026-12-30T11:00:00+01:00"), calendar: c) == at("2027-01-06T08:30:00+01:00"))
        // Farther than next week, it counts in days.
        #expect(SnoozeRule.from(friday, to: at("2027-01-08T09:00:00+01:00"), calendar: c).days == 14)
        var l: [SnoozeUse] = []
        for r in [wed, tomorrow, tomorrow, SnoozeRule(days: 0, time: 60)] { l = SnoozeUse.adding(r, to: l, now: friday) }
        #expect(SnoozeUse.top(l, now: friday, calendar: c).map(\.rule) == [tomorrow, wed]) // «today at 1:00» has already gone
    }
    @Test func monthsStartOnTheirWeekday() {
        var c = cal; c.firstWeekday = 2
        let m = SnoozeMonth.from(at("2026-12-27T17:00:00+01:00"), calendar: c)
        #expect(m.map(\.blanks) == [1, 4, 0] && m.map(\.days.count) == [31, 31, 28])
    }
    @Test func itStaysBackUntilYouWriteInIt() throws {
        let nine = at("2026-12-28T09:00:00+01:00")
        var p = DayPlan()
        p.snoozed["a"] = .init(until: nine, title: "Garden", cwd: "/x")
        _ = p.due(nine.addingTimeInterval(7200))
        #expect(p.snoozed.isEmpty && p.returned?["a"]?.at == nine)
        func live(_ prompted: Date) -> LiveInfo {
            LiveInfo(pid: 1, sessionId: "a", cwd: "/x", status: "idle", kind: "", entrypoint: "cli", name: nil, nameSource: nil,
                     promptedAt: prompted.timeIntervalSince1970 * 1000, statusUpdatedAt: 0)
        }
        p.takeUp(live: [live(nine.addingTimeInterval(-60))])
        #expect(p.returned?.count == 1)
        p.takeUp(live: [live(nine.addingTimeInterval(7300))])
        #expect(p.returned?.isEmpty == true)
        // A plan saved by an earlier version still opens.
        let old = #"{"snoozed":{},"day":"2026-12-28","limits":{"a":30},"spent":{},"warned":[]}"#
        #expect(try JSONDecoder().decode(DayPlan.self, from: Data(old.utf8)).limits == ["a": 30])
    }
    @Test func writingInASnoozedOneBringsItBack() throws {
        let t = at("2026-12-28T09:00:00+01:00")
        var p = DayPlan()
        for id in ["a", "b"] { p.snoozed[id] = .init(until: t.addingTimeInterval(86_400), title: "Garden", cwd: "/x", at: t) }
        func live(_ id: String, _ status: String, _ prompted: Double, _ agent: AgentKind = .claude) -> LiveInfo {
            LiveInfo(pid: 1, sessionId: id, cwd: "/x", status: status, kind: "", entrypoint: "cli", name: nil, nameSource: nil,
                     promptedAt: t.addingTimeInterval(prompted).timeIntervalSince1970 * 1000, statusUpdatedAt: 0, agent: agent)
        }
        var rested: Set<String> = []
        // Snoozed while it worked: it goes on, and stays snoozed.
        let first = p.resumed(live: [live("a", "busy", -60), live("b", "busy", 0, .codex)], rested: &rested)
        let ended = p.resumed(live: [live("a", "idle", -60), live("b", "idle", 30, .codex)], rested: &rested)
        #expect(first.isEmpty && ended.isEmpty)
        #expect(p.resumed(live: [live("a", "busy", 90), live("b", "busy", 30, .codex)], rested: &rested) == ["a", "b"])
        // Saved by an earlier version, without when.
        let old = #"{"snoozed":{"a":{"until":1,"title":"Garden","cwd":"/x"}},"day":"","limits":{},"spent":{},"warned":[]}"#
        #expect(try JSONDecoder().decode(DayPlan.self, from: Data(old.utf8)).snoozed["a"]?.at == nil)
    }
    @Test func lastThingSaidWithoutMarks() {
        let m = [PreviewMessage(id: 1, kind: .user, text: "Water it"), PreviewMessage(id: 2, kind: .assistant, text: "**Done.** See `log` and [the map](https://x.org)\n\n- Roses: *dry*\n# Next"), PreviewMessage(id: 3, kind: .tools, text: "x")]
        #expect(LastSaid.from(m) == LastSaid(you: "Water it", agent: "Done. See log and the map Roses: *dry* Next"))
    }
    @Test func limitWarnsOnceAndIsForToday() {
        var p = DayPlan()
        p.startDay(at("2026-12-25T11:00:00+01:00"), calendar: cal)
        p.setLimit(1, for: "a")
        let warnings = [p.add(50, to: "a"), p.add(10, to: "a"), p.add(10, to: "a")]
        #expect(warnings == [false, true, false])
        p.setLimit(2, for: "a")
        #expect(!p.isOver("a"))
        let again = p.add(60, to: "a")
        #expect(again)
        p.snoozed["a"] = .init(until: at("2026-12-26T09:00:00+01:00"), title: "", cwd: "")
        p.startDay(at("2026-12-26T00:01:00+01:00"), calendar: cal)
        #expect(p.limits.isEmpty && p.spent.isEmpty)
        let early = p.due(at("2026-12-26T08:59:00+01:00")).map(\.id), onTime = p.due(at("2026-12-26T09:00:00+01:00")).map(\.id)
        #expect(early.isEmpty && onTime == ["a"] && p.snoozed.isEmpty)
    }
}

@Suite struct FaenaTests {
    private func t(_ text: String, start: String? = nil) -> FaenaTask { FaenaTask(id: text, path: "a.md", line: 1, raw: "", text: text, start: start) }
    private let s1 = "78997911-5b79-4771-9550-3c4fe28268aa", s2 = "00000000-5b79-4771-9550-3c4fe28268aa"

    @Test func linksLiveInTheText() {
        let one = t(t("Llamar a [[Ana López|Ana]] #work").linked(to: s1, project: "Uno [x]"))
        let two = t(one.linked(to: s2, project: "Dos"))
        #expect(two.sessions == [s1, s2])
        #expect(two.title == "Llamar a Ana #work")
        #expect(two.unlinked(from: s2) == one.text)
        #expect(one.unlinked(from: s1) == "Llamar a [[Ana López|Ana]] #work")
    }
    @Test func waitingSurvivesARestart() {
        func l(_ status: String, asked: Double = 0, at: Double = 0) -> LiveInfo {
            LiveInfo(pid: 1, sessionId: "s", cwd: "/x", status: status, kind: "", entrypoint: "cli", name: nil, nameSource: nil, promptedAt: asked * 1000, statusUpdatedAt: at * 1000)
        }
        func m(_ i: LiveInfo, _ attention: Bool = false, _ kept: Double? = nil) -> Double? { WaitingMark.of(i, attention: attention, kept: kept, now: 10_000) }
        #expect(m(l("idle"), true) == WaitingMark.always && m(l("waiting")) == WaitingMark.always) // not seen yet, or asking for something
        #expect(m(l("busy"), true, WaitingMark.always) == nil)
        #expect(m(l("idle", asked: 9_000, at: 9_500)) == 11_300 && m(l("idle", asked: 100, at: 200)) == nil) // seen: half an hour
        #expect(m(l("idle"), false, 11_300) == 11_300 && m(l("idle"), false, 9_999) == nil && m(l("idle")) == nil) // just reopened: what it had
        #expect(m(l("idle", asked: 100, at: 200), false, 11_300) == nil) // you wrote in it after that
    }
    @Test func shortCodes() {
        #expect(ShortCode.full(s1) == "m8qe2myuznuq" && ShortCode.session(s1) == "SH-m8qe2m") // the same as Faena's server
        #expect(ShortCode.session(s1.uppercased()) == ShortCode.session(s1) && ShortCode.session(s2) != ShortCode.session(s1))
        func p(_ s: String) -> String? { ShortCode.parse(s).map { "\($0.kind) \($0.code)" } }
        #expect(p(" SH-M8QE2M ") == "session m8qe2m" && p("tf ab12cd") == "task ab12cd")
        #expect(p("shop-list") == nil && p("sh-ab") == nil && p("tfx") == nil && p("SH-una frase") == nil)
        func link(_ s: String) -> String? { URL(string: s).flatMap(ShortCode.session(in:)) }
        #expect(link(ShortCode.link(s1)) == s1)
        #expect(link("hypercoder://session/" + s1 + "?prompt=x") == nil && link("hypercoder://session/../x") == nil && link("hypercoder://start/" + s1) == nil && link("https://session/" + s1) == nil)
        #expect(SessionFinder.alike([s1, s2]).isEmpty)
    }
    @Test func codesOfTasks() {
        let old = "Water [▶ Claude: Garden](cursor://anthropic.claude-code/open?session=\(s1)) #home"
        #expect(t(old).sessions == [s1] && t(old).title == "Water #home" && t(old).unlinked(from: s1) == "Water #home")
        #expect(t("Prune").linked(to: s1, project: "Garden") == "Prune [▶ SH-m8qe2m: Garden](hypercoder://session/\(s1))")
        var a = t(t("Prune").linked(to: s1, project: "Garden")); a.uid = "ab12cd"
        let b = t("Sow")
        #expect(FaenaRules.search("TF-AB12CD", in: [b, a]) == [a] && FaenaRules.search("sh-m8qe2m", in: [b, a]) == [a] && FaenaRules.search("sh-zzzzzz", in: [b, a]).isEmpty)
        #expect(FaenaRules.codes([:], tasks: [a, b]) == [s1: "ab12cd"])
        // Finished: it stays. Open and no longer linked: it goes. Linked to another one: the new one.
        #expect(FaenaRules.codes([s1: "ab12cd"], tasks: [b]) == [s1: "ab12cd"])
        var c = b; c.uid = "ab12cd"
        #expect(FaenaRules.codes([s1: "ab12cd"], tasks: [c]).isEmpty)
        #expect(FaenaRules.codes([s1: "zz99zz"], tasks: [a]) == [s1: "ab12cd"])
        #expect(TaskSource.task(a).prompt.contains("TF-ab12cd"))
    }
    @Test func followsFaenaDates() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Madrid")!
        let today = ISO8601DateFormatter().date(from: "2026-12-25T11:00:00+01:00")!
        let nine = ISO8601DateFormatter().date(from: "2026-12-28T09:00:00+01:00")!
        func c(_ b: String??, _ n: String?) -> FaenaRules.Change { FaenaRules.change(before: b, now: n, today: today, calendar: cal) }
        #expect(c(nil, "2026-12-28") == .none)
        #expect(c(.some("2026-12-28"), "2026-12-28") == .none)
        #expect(c(.some("2026-12-25"), "2026-12-28") == .snooze(until: nine))
        #expect(c(.some(nil), "2026-12-28") == .snooze(until: nine))
        #expect(c(.some("2026-12-28"), "2026-12-25") == .wake)
    }
    @Test func searchServerAndToken() {
        #expect(FaenaRules.search("critica bano", in: [t("Baño: lista crítica"), t("Otra")]).count == 1)
        #expect(FaenaRules.server("https://x.org/")?.absoluteString == "https://x.org")
        #expect(FaenaRules.server("http://x.org") == nil && FaenaRules.server("http://127.0.0.1:8770") != nil && FaenaRules.server("") == nil)
        #expect(FaenaRules.token(inEnvFile: "A=1\nexport FAENA_TOKEN='abc'\n") == "abc")
    }
}

@Suite struct ActivityLogTests {
    @Test func oneLinePerEvent() {
        let l = ActivityLog.line("session-new", project: "/w/a\tb", ["id=1", "cwd=/w\nx"])
        #expect(l.split(separator: "\t").dropFirst().joined(separator: "|") == "session-new|/w/a b|id=1|cwd=/w x\n")
    }

    @Test func appendsAndSetsAsideWhenBig() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("logs/a.log")
        for t in ["uno\n", "dos\n", "tres\n"] { ActivityLog.append(t, to: f, limit: 6) }
        #expect(try String(contentsOf: f, encoding: .utf8) == "tres\n")
        #expect(try String(contentsOf: f.appendingPathExtension("1"), encoding: .utf8) == "uno\ndos\n")
    }

    @Test func longProjectNamesAreShortened() {
        #expect(shortened("Website", to: 14) == "Website")
        #expect(shortened("Annual report 2026", to: 14) == "Annual report…")
    }
}

@Suite struct ProjectHistoryRules {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    private func build(_ c: [String], _ uses: [(folder: String, at: Date)], open: [String] = [], created: [String: Double] = [:]) -> ProjectHistory {
        ProjectHistory.build(candidates: c, uses: uses, open: open, now: now) { p in (created[p].map(ago), nil) }
    }

    @Test func recentNewestFirstAndUnusedOldestFolderFirst() {
        let h = build(["/a", "/b", "/c", "/d", "/e"], [("/a", ago(5)), ("/b", ago(1)), ("/c", ago(40)), ("/d/sub", ago(31))],
                      created: ["/c": 100, "/d": 300, "/e": 200])
        #expect(h.recent.map(\.path) == ["/b", "/a"])
        #expect(h.unused.map(\.path) == ["/d", "/e", "/c"])
        #expect(h.unused[1].opened == nil)
    }

    @Test func timesOpenedStartFromTheLog() {
        func l(_ event: String, _ p: String, _ via: String, day: Int) -> String { "2026-12-\(day)T10:00:00.000+01:00\t\(event)\t\(p)\t\(via)\tfrom=-\n" }
        let o = ProjectOpens.fromLog(l("session-open", "/a", "id=1", day: 20) + l("project", "/b", "via=jump", day: 21) + l("project", "/a", "via=click", day: 21) + l("project", "/b", "via=picker", day: 22)
            + l("project", "/a", "via=closed", day: 22) + l("project", "/a", "via=next-project", day: 23) + l("project", "-", "via=hidden", day: 23) + "cut\tline\n")
        #expect(o.ranking.map(\.path) == ["/b", "/a"] && o.ranking.map(\.times) == [2, 1])
        #expect(o.since == (try? Date.ISO8601FormatStyle().parse("2026-12-20T09:00:00Z")))
    }

    @Test func windowsClosedTogetherKeepCursorsOrder() {
        #expect(build(["/a", "/b"], [("/b", ago(2).addingTimeInterval(20)), ("/a", ago(2))]).recent.map(\.path) == ["/a", "/b"])
    }

    @Test func aFolderWithSomethingInUseInsideIsNeverOffered() {
        // The parent of a project in use, and of one open here.
        let h = build(["/all", "/all/x", "/more", "/box", "/box/old"], [("/all/x", ago(3)), ("/all", ago(90))], open: ["/more/y"])
        #expect(h.recent.map(\.path) == ["/all/x"])
        #expect(h.unused.map(\.path) == ["/box", "/box/old"])
        #expect(h.unused.map(\.inside) == [1, 0])
        #expect(build(["/a", "/a/old"], [("/a", ago(1)), ("/a/old", ago(50))]).unused.map(\.partOf) == ["/a"])
    }

    @Test func whichFoldersCanBeProjects() {
        for p in ["/u/h", "/u", "/tmp/x", "/u/h/.ssh", "/u/h/Library/Mobile/x", "/u/h/Documents", "/u/h/p/.build/checkouts/q", "/u/hh/x"] {
            #expect(!ProjectHistory.isProjectFolder(p, home: "/u/h"), "\(p)")
        }
        for p in ["/u/h/p", "/u/h/Documents/p", "/u/h/work/Library"] { #expect(ProjectHistory.isProjectFolder(p, home: "/u/h"), "\(p)") }
    }
}

@Suite struct CutSessionTests {
    private func live(_ id: String, pid: Int32 = 1, _ status: String = "busy", prompted: Double = 1_000, host: String? = nil) -> LiveInfo {
        LiveInfo(pid: pid, sessionId: id, cwd: "/p", status: status, kind: "", entrypoint: "cli", name: nil, nameSource: nil,
                 promptedAt: prompted, statusUpdatedAt: 0, host: host)
    }
    private func cut(_ id: String, pid: Int32 = 1, at: Double = 100) -> CutSession {
        CutSession(info: live(id, pid: pid), title: id, at: Date(timeIntervalSince1970: at))
    }
    @Test func workingIsBusyOrHalfwayAskingOnThisMac() {
        #expect(WorkRecord.isWorking(live("a")) && WorkRecord.isWorking(live("a", "waiting")))
        #expect(!WorkRecord.isWorking(live("a", "idle")) && !WorkRecord.isWorking(live("a", "waiting", prompted: 0)))
        #expect(!WorkRecord.isWorking(live("a", host: "labserver")))
    }
    @Test func onlyWhatStoppedIsCut() {
        let r = WorkRecord(working: [cut("goes on", pid: 7), cut("dead", pid: 8), cut("again", pid: 9, at: 300)], cut: [cut("older", at: 50), cut("again", at: 40)])
        #expect(r.cutNow(live: [live("goes on", pid: 7)]).map(\.title) == ["again", "dead", "older"])
    }
    @Test func staysUntilYouWriteInIt() {
        #expect(WorkRecord.pending([cut("a")], live: [live("a", pid: 5, "idle", prompted: 0)]).count == 1)
        #expect(WorkRecord.pending([cut("a")], live: [live("a", pid: 5, prompted: 101_000)]).isEmpty)
    }
    @Test func survivesOnDisk() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/working.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        #expect(WorkRecord.read(file) == WorkRecord())
        WorkRecord(working: [cut("a")]).write(to: file)
        let r = WorkRecord(working: [cut("b")], cut: [cut("a")])
        r.write(to: file)
        #expect(WorkRecord.read(file) == r)
    }
}

@Suite struct ChangelogTests {
    @Test func bothLanguagesListEveryVersionUpToThisOne() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func text(_ path: String) throws -> String { try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) }
        let en = Release.parse(try text("Resources/en.lproj/CHANGELOG.md")), es = Release.parse(try text("Resources/es.lproj/CHANGELOG.md"))
        #expect(en.first?.version == (try text("VERSION")).trimmingCharacters(in: .whitespacesAndNewlines))
        #expect(en.map { "\($0.version) \($0.date) \($0.changes.count)" } == es.map { "\($0.version) \($0.date) \($0.changes.count)" })
        #expect(en.allSatisfy { !$0.changes.isEmpty && $0.date.count == 10 })
        // Each change ends with its section of the manual, `{#chat}`: it is its topic in the list.
        let known = Set(ManualBook(try text("Resources/en.lproj/MANUAL.md")).sections.map(\.id))
        for r in en { for c in r.changes { #expect(known.contains(c.topic), "\(r.version): \(c.text)") } }
        #expect(en.map { $0.changes.map(\.topic) } == es.map { $0.changes.map(\.topic) })
    }

    @Test func theSearchLooksInTextVersionAndTopic() {
        let all = Release.parse("## 0.2.0 · 2026-01-02\n\n- Press **Dictar** to speak {#chat}\n- Faster {#start}\n\n## 0.1.0 · 2026-01-01\n\n- First")
        func found(_ q: String, _ t: Set<String>? = nil) -> [String] { Release.find(q, topics: t, in: all) { $0 == "chat" ? "Writing" : "" }.flatMap(\.changes).map(\.text) }
        #expect(all[0].changes[1] == .init(text: "Faster", topic: "start") && all[1].changes[0].topic == "")
        #expect(found("díctar speak").count == 1 && found("writing").count == 1 && found("0.2").count == 2 && found("dictar faster").isEmpty)
        #expect(found("", ["start"]) == ["Faster"] && found("").count == 3)
        #expect(Release.plain("Press **Dictar**") == "Press Dictar")
        let marked = Release.styled("Díctalo: `dictalo`", marking: "dictalo x")
        #expect(marked.runs.filter { $0.backgroundColor != nil }.count == 2)
    }
}

@Suite struct ManualTests {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static func book(_ language: String) throws -> ManualBook {
        ManualBook(try String(contentsOf: root.appendingPathComponent("Resources/\(language).lproj/MANUAL.md"), encoding: .utf8))
    }

    @Test func bothLanguagesHaveTheSameSections() throws {
        let en = try Self.book("en"), es = try Self.book("es")
        #expect(en.sections.count > 40)
        #expect(en.sections.map(\.id) == es.sections.map(\.id))
        #expect(en.sections.map(\.isChapter) == es.sections.map(\.isChapter))
        #expect(Set(en.sections.map(\.id)).count == en.sections.count)
        // The same paragraphs, items and rows in each.
        func shape(_ s: ManualBook.Section) -> [String] { s.blocks.map { if case .table(_, let rows) = $0 { "table \(rows.count)" } else { String(String(describing: $0).prefix(6)) } } }
        for (a, b) in zip(en.sections, es.sections) { #expect(shape(a) == shape(b), "\(a.id)") }
    }
    /// The first paragraph is shown on its own, as plain text, in the card over a button.
    @Test func everySectionStartsWithAnExplanationThatFitsInACard() throws {
        for l in ["en", "es"] {
            for s in try Self.book(l).sections {
                #expect((20...340).contains(s.summary.count), "\(l) \(s.id): \(s.summary.count)")
                #expect(!s.summary.contains { "*`[]#".contains($0) }, "\(l) \(s.id)")
            }
        }
    }
    @Test func linksAndButtonsLeadToASection() throws {
        let ids = Set(try Self.book("en").sections.map(\.id))
        for l in ["en", "es"] {
            for m in try Self.book(l).sections.map(\.text).joined().matches(of: #/\]\(#([^)]*)\)/#) { #expect(ids.contains(String(m.1)), "\(l) \(m.1)") }
        }
        var used = 0
        for f in try FileManager.default.contentsOfDirectory(at: Self.root.appendingPathComponent("Sources/Hypercoder"), includingPropertiesForKeys: nil) where f.pathExtension == "swift" {
            for line in try String(contentsOf: f, encoding: .utf8).split(separator: "\n") where !line.contains("///") {
                for call in line.matches(of: #/\.explains\(([^)]*)\)/#) {
                    for name in call.1.matches(of: #/"([a-z-]+)"/#) { used += 1; #expect(ids.contains(String(name.1)), "\(f.lastPathComponent): \(name.1)") }
                }
            }
        }
        #expect(used > 30)
    }
    @Test func searchIgnoresAccentsAndCapitals() throws {
        let es = try Self.book("es")
        #expect(es.search("SESION dormida").contains { $0.id == "sleep" })
        #expect(es.search("   ").isEmpty)
    }
    @Test func theCardWaitsForAStillMouse() {
        var m = StillMouse()
        let steps: [(x: Double, now: Double)] = [(10, 0), (11, 3.9), (10, 4), (10, 5), (10, 9), (40, 10), (40, 14)]
        let out = steps.map { m.rested(at: CGPoint(x: $0.x, y: 10), now: $0.now, for: 4) }
        #expect(out == [false, false, true, true, false, false, true])
        m.cancel()
        let after = m.rested(at: CGPoint(x: 40, y: 10), now: 14.5, for: 4)
        #expect(!after)
    }
    @Test func theCardStaysOnTheScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 700), size = CGSize(width: 320, height: 120)
        for b in [CGRect(x: 960, y: 670, width: 30, height: 20), CGRect(x: 5, y: 5, width: 30, height: 20), CGRect(x: 700, y: 0, width: 290, height: 700)] {
            let f = CGRect(origin: Explainer.place(size, by: b, mouse: CGPoint(x: b.midX, y: b.midY), in: screen), size: size)
            #expect(screen.contains(f))
            #expect(!f.contains(CGPoint(x: b.midX, y: b.midY)))
        }
    }
}

@Suite struct ContinueWithTests {
    @Test func handOverSaysWhatWasAskedAndWhereTheRestIs() {
        let messages = [PreviewMessage(id: 1, kind: .user, text: "Water\nthe roses"), PreviewMessage(id: 2, kind: .assistant, text: "Done."),
                        PreviewMessage(id: 3, kind: .user, text: String(repeating: "a", count: 900)), PreviewMessage(id: 4, kind: .assistant, text: String(repeating: "b", count: 5000) + "END")]
        let text = HandOver.text(title: "Garden", from: .claude, messages: messages, file: URL(fileURLWithPath: "/Users/x/a.jsonl"))
        #expect(text.hasPrefix("Garden ("))
        #expect(text.contains("- Water the roses\n"))
        #expect(!text.contains(String(repeating: "a", count: 501)))
        #expect(text.contains("END") && !text.contains(String(repeating: "b", count: 4001)))
        #expect(text.contains("/Users/x/a.jsonl"))
        // Cursor's is a database: naming it would send the agent to read what it can't.
        #expect(!HandOver.text(title: "Garden", from: .cursor, messages: [], file: URL(fileURLWithPath: "/Users/x/store.db")).contains("store.db"))
    }
}

@Suite struct ProjectNoteTests {
    @Test func countsOnlyOpenTasks() {
        #expect(NoteRules.openTasks(in: "# Tasks\n- [ ] Water\n\t- [ ] Roses\n- [x] Prune\n* [ ] Dig\n- [ ]\ntext - [ ] no\n> - [ ] Quoted") == 4)
    }
    @Test func theNoteMostLikeTheProjectGoesFirst() {
        let notes = ["Ideas/Garden plan for 2027.md", "Work/Projects/Garden.md", "Garden.md", "Work/Kitchen.md"]
        #expect(NoteRules.candidates(notes, names: ["Garden"]) == ["Garden.md", "Work/Projects/Garden.md", "Ideas/Garden plan for 2027.md"])
        #expect(NoteRules.candidates(["Labserver.md"], names: ["lab-server"]) == ["Labserver.md"])
        #expect(NoteRules.candidates(notes, names: ["Boat"]).isEmpty)
        #expect(NoteRules.guess(["Garden tools.md", "Garden MASTER.md"], names: ["Garden"]) == "Garden MASTER.md")
        #expect(NoteRules.guess(["How I would like to plan the garden some day.md", "Garden and kitchen shopping list.md"], names: ["Garden"]) == nil)
        // A short name inside another says nothing.
        #expect(NoteRules.likeness("The art of war", "art") == 0)
    }
    @Test func linksAreReadWithoutAliasesNorDays() {
        #expect(NoteRules.links(in: "[[Roses|the roses]] [[2026-12-23]] [[Soil#Acid]] [[roses]] [[Days/2026-12-24]]") == ["Roses", "Soil"])
    }
    @Test func theOpenVaultIsUsedUnlessMacOSProtectsIt() {
        func json(_ s: String) -> Data { Data("{\"vaults\":{\(s)}}".utf8) }
        let a = #""a":{"path":"/Users/x/Notes","ts":1}"#, b = #""b":{"path":"/Users/x/Vault","ts":5}"#, c = #""c":{"path":"/Users/x/Documents/V","ts":9,"open":true}"#
        #expect(NoteRules.vault(inSettings: json([a, b, c].joined(separator: ",")), home: "/Users/x") == "/Users/x/Vault")
        #expect(NoteRules.vault(inSettings: json(c), home: "/Users/x") == nil)
        #expect(NoteRules.vault(inSettings: Data("no".utf8), home: "/Users/x") == nil)
    }
    @Test func fewTasksAreMarked() {
        #expect(NoteState.none(guess: "Garden.md").isPoor && NoteState.lost("Garden.md").isPoor)
        #expect(NoteState.note("Garden.md", tasks: 1, links: []).isPoor && !NoteState.note("Garden.md", tasks: 2, links: []).isPoor)
    }
}

@Suite struct ProjectTasksTests {
    @Test func theChosenNoteDecidesOverTheNames() throws {
        func task(_ id: String, _ path: String) throws -> FaenaTask {
            try JSONDecoder().decode(FaenaTask.self, from: Data(#"{"id":"\#(id)","path":"\#(path)","line":1,"raw":"","text":"x"}"#.utf8))
        }
        let tasks = [try task("a", "Work/Roses.md"), try task("b", "Garden.md"), try task("c", "Other.md")]
        let n = ProjectTasks.count(["/Users/x/Garden", "/Users/x/Kitchen", "/Users/x/Boat"], tasks: tasks, known: ["a": "/Users/x/Kitchen", "b": "/Users/x/Garden"],
                                   notes: ["/Users/x/Garden": "Work/Roses.md"], inNotes: ["/Users/x/Boat": 4])
        #expect(n == ["/Users/x/Garden": 2, "/Users/x/Kitchen": 0, "/Users/x/Boat": 4])
    }
}

@Suite struct PromptBarTests {
    @Test func aPhraseIsSentUnlessItEndsInDots() {
        #expect(Phrases.parse("Go on.") == ("Go on.", true))
        #expect(Phrases.parse("How would you do this: …") == ("How would you do this: ", false))
        #expect(Phrases.parse("Look at...") == ("Look at ", false))
        #expect(Phrases.read(" One \n\n  Two\n") == ["One", "Two"])
    }
    @Test func onlyClaudesTapDictationStartsWithASpace() {
        #expect(ClaudeVoice.startsWithATap(Data(#"{"voice":{"enabled":true,"mode":"tap"}}"#.utf8)))
        #expect(!ClaudeVoice.startsWithATap(Data(#"{"voice":{"enabled":true}}"#.utf8)))
        #expect(!ClaudeVoice.startsWithATap(Data(#"{"voice":{"enabled":false,"mode":"tap"}}"#.utf8)))
        #expect(!ClaudeVoice.startsWithATap(Data()))
    }
}

@Suite struct CrossReviewTests {
    @Test func theCountOfFaultsIsReadAndTakenOut() {
        #expect(CrossReview.read("FAULTS: 2\n\n1. The gate\n2. The hose") == (2, "1. The gate\n2. The hose"))
        #expect(CrossReview.read("**FAULTS: 0**\nAll good") == (0, "All good"))
        #expect(CrossReview.read("I have read it.\nFAULTS: 1\nThe gate") == (1, "I have read it.\n\nThe gate"))
        #expect(CrossReview.read("Nothing about FAULTS: 3 here") == (nil, "Nothing about FAULTS: 3 here"))
    }
    @Test func theReviewerIsAnotherAgentUnlessChosen() {
        #expect(CrossReview.reviewer(of: .claude, chosen: nil) == .codex)
        #expect(CrossReview.reviewer(of: .codex, chosen: nil) == .claude)
        #expect(CrossReview.reviewer(of: .cursor, chosen: nil) == .claude)
        #expect(CrossReview.reviewer(of: .codex, chosen: .cursor) == .cursor)
    }
}

@Suite struct JournalTests {
    private func at(_ s: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + s) }

    @Test func aPauseOrAnotherProjectStartsAStretch() {
        var r = DayRecord()
        for t in [5.0, 10, 15] { r.add(5, project: "/w/Garden", session: "a", now: at(t)) }
        r.add(5, project: "/w/Kitchen", session: "b", now: at(20))
        r.add(5, project: "/w/Garden", session: "a", now: at(25))
        r.add(5, project: "/w/Garden", session: "a", now: at(1000))
        #expect(r.stretches.map { $0.to.timeIntervalSince($0.from) } == [15, 5, 5, 5])
        #expect(r.sessions == ["a": 25, "b": 5])
        let d = DaySummary(day: "2027-01-15", sessions: [], stretches: r.stretches)
        #expect(d.switches == 2 && d.seconds == 30 && d.projects.map(\.id) == ["/w/Garden", "/w/Kitchen"])
    }

    @Test func eachAnswerCountsOnceAlsoInAFork() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func answer(_ id: String) -> String {
            #"{"cwd":"/w/Garden","type":"assistant","timestamp":"2026-12-20T12:00:00.000Z","message":{"id":"\#(id)","model":"rose","usage":{"input_tokens":10,"cache_read_input_tokens":100,"output_tokens":5}}}"# + "\n"
        }
        let parent = dir.appendingPathComponent("parent.jsonl"), fork = dir.appendingPathComponent("fork.jsonl")
        try (answer("1") + answer("1") + answer("2")).write(to: parent, atomically: true, encoding: .utf8)
        try (answer("1") + answer("2") + answer("3") + "{\"half").write(to: fork, atomically: true, encoding: .utf8)
        var seen = Set<UInt64>()
        let a = UsageScan.read(parent, nil, kind: .claude, seen: &seen, iso: iso), b = UsageScan.read(fork, nil, kind: .claude, seen: &seen, iso: iso)
        #expect(a.days["2026-12-20"] == ["rose": ModelUse(total: 230, written: 10, replies: 2, fresh: 20)])
        #expect(b.days["2026-12-20"] == ["rose": ModelUse(total: 115, written: 5, replies: 1, fresh: 10)] && b.cwd == "/w/Garden" && b.session == "fork")
        // What is added later is read from there on.
        try (answer("1") + answer("1") + answer("2") + answer("4")).write(to: parent, atomically: true, encoding: .utf8)
        #expect(UsageScan.read(parent, a, kind: .claude, seen: &seen, iso: iso).days["2026-12-20"]?["rose"]?.replies == 3)
    }

    @Test func codexNamesItsModelApartAndRepeatsCounts() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
        defer { try? FileManager.default.removeItem(at: f) }
        func count(_ total: Int, _ last: Int) -> String { #"{"timestamp":"2026-12-20T12:00:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)},"last_token_usage":{"total_tokens":\#(last),"output_tokens":1}}}}"# }
        try ([#"{"type":"session_meta","payload":{"id":"s1","cwd":"/w/Boat"}}"#, #"{"type":"turn_context","payload":{"model":"oak"}}"#, count(50, 50), count(50, 50), #"{"type":"turn_context","payload":{"model":"elm"}}"#, count(80, 30)].joined(separator: "\n") + "\n").write(to: f, atomically: true, encoding: .utf8)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var seen = Set<UInt64>()
        let u = UsageScan.read(f, nil, kind: .codex, seen: &seen, iso: iso)
        #expect(u.session == "s1" && u.cwd == "/w/Boat" && u.days["2026-12-20"]?.mapValues(\.total) == ["oak": 50, "elm": 30])
    }

    @Test func daysBeforeTheCountUseTheLogForTheChanges() {
        let went = DaySummary.went("2026-12-20T10:00:00\tproject\t/w/Garden\tvia=x\n2026-12-20T10:05:00\tproject\t/w/Boat\n2026-12-20T10:06:00\tsession-new\t/w/Boat\n2026-12-20T11:00:00\tproject\t/w/Garden\n")
        let use = FileUse(session: "a", cwd: "/w/Garden/src", days: ["2026-12-20": ["rose": ModelUse(total: 9, written: 1, replies: 1)]])
        let d = DaySummary.make("2026-12-20", files: [use], record: nil, went: went["2026-12-20"] ?? []) { $0.hasPrefix("/w/Garden") ? "/w/Garden" : $0 }
        #expect(d.switches == 2 && !d.hasTime && d.projects.map(\.id) == ["/w/Garden"] && d.use.total == 9)
        #expect(d.only { $0 != "/w/Garden" }.isEmpty)
    }
}

@Suite struct SuggestTests {
    @Test func theBoxIsReadFromTheTerminal() {
        let rule = String(repeating: "─", count: 40)
        #expect(Suggest.written(in: ["❯ an old message", "", "⏺ Done", rule + " Garden ─", "❯ water the roses and", "  then the", "", "  lawn", rule, "  Opus · ctx 11%"]) == "water the roses and then the\nlawn")
        #expect(Suggest.written(in: [rule, "❯", rule]) == "")
        #expect(Suggest.written(in: ["› old", "", "• Done", "", "› water the roses", "  and the lawn", "", "  model · ~/Garden"]) == "water the roses and the lawn")
        #expect(Suggest.written(in: ["nothing here"]) == "")
    }
    @Test func theAnswerIsReadWhateverSurroundsIt() {
        let a = Suggest.read("Here:\n```json\n{\"options\":[{\"label\":\"Roses\",\"text\":\" water\\nthe roses \"},{\"label\":\"x\",\"text\":\"\"}],\"learned\":[\"Asks briefly\"]}\n```")
        #expect(a == .init(options: [.init(label: "Roses", text: "water the roses")], learned: ["Asks briefly"]))
        #expect(Suggest.read("no") == nil && Suggest.read("{\"options\":[]}") == nil)
    }
    @Test func theSpaceGoesOnlyWhereItIsNeeded() {
        #expect(Suggest.gap("water", "the roses") == " " && Suggest.gap("water ", "the roses") == "" && Suggest.gap("", "water") == "" && Suggest.gap("water", ", then") == "")
    }
    @Test func theRequestSaysWhatWasChosen() {
        let c = Suggest.Choice(project: "Garden", written: "and", offered: ["one", "two"], chosen: 1)
        let r = Suggest.request(written: "", talk: "t", project: "Name: Garden", others: "", learned: "", choices: [c], avoid: [.init(label: "l", text: "three")])
        #expect(r.contains("Chose: two") && r.contains("- three") && r.hasSuffix("(nothing)") && !r.contains("Learned"))
        #expect(SuggestMemory.items("# T\n\nText\n- one\n  - two\n") == ["one", "two"])
    }
}

@Suite struct TypeScaleTests {
    /// `fs` and `fc` give letter sizes, up to 20 with the type scale on: a width or a height asked of them comes out tiny.
    @Test func theLetterSizesAreOnlyForLetters() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = root.appendingPathComponent("Sources/Hypercoder")
        for f in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where f.pathExtension == "swift" {
            for (n, l) in try String(contentsOf: f, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                #expect(l.firstMatch(of: #/(?:[wW]idth|[hH]eight): *-?f[sc]\(/#) == nil, "\(f.lastPathComponent):\(n + 1)")
            }
        }
    }
}

@Suite struct NewProjectTests {
    @Test func namesBecomeAFolderAndARepository() {
        let n = NewProject(name: " .Jardín / pequeño: 2 ")
        #expect(n.folder == "Jardín - pequeño- 2" && n.repoName == "Jardin-pequeno-2")
        #expect(NewProject(name: "¡¿").repoName.isEmpty && NewProject(name: "../..").folder == "-..")
        #expect(!NewProject(name: "Garden").isReady && NewProject(name: "Garden", base: "/w").isReady && !NewProject(name: "Garden", base: "/w", repo: .private).isReady)
    }
    @Test func theAccountsComeWithTheActiveOneFirst() {
        let s = "github.com\n  ✓ Logged in to github.com account rose (keyring)\n  - Active account: false\n\n  ✓ Logged in to github.com account oak-2 (keyring)\n  - Active account: true\n"
        #expect(NewProject.accounts(s) == [.init(name: "oak-2", active: true), .init(name: "rose", active: false)])
        #expect(NewProject.accounts("You are not logged into any GitHub hosts.").isEmpty)
    }
    @Test func itGoesWhereMostProjectsAre() {
        #expect(NewProject.usualBase(["/w/a/x", "/w/b/y", "/w/a/z"]) == "/w/a" && NewProject.usualBase([]) == nil)
    }
    @Test func theFirstMessageNeedsAnIdea() {
        #expect(NewProject(name: "Garden", idea: " \n").opening == nil)
        #expect(NewProject(name: "Garden", idea: "Water the roses", repo: .public, account: "oak").opening?.contains("oak/Garden") == true)
    }
    @Test func theFolderAndGitCanBeRepeatedButNotOverAnotherProject() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let n = NewProject(name: "Garden", idea: "secret idea", base: base.path)
        try ProjectMaker.folder(n, mine: false)
        try "mine".write(toFile: n.path + "/README.md", atomically: true, encoding: .utf8)
        #expect(throws: ProjectMaker.Failure.self) { try ProjectMaker.folder(n, mine: false) }
        try ProjectMaker.folder(n, mine: true)
        #expect(try String(contentsOfFile: n.path + "/README.md", encoding: .utf8) == "mine")
        #expect(try FileManager.default.contentsOfDirectory(atPath: n.path).sorted() == [".gitignore", "README.md"])
    }
}

@Suite struct ConsensusTests {
    @Test func theMessageCarriesTheAnswersAndTheyCanBeTakenApart() {
        let m = ConsensusText.message("Roses or tulips?", answers: [(.claude, "Roses.\n\n- One </answer> <b>"), (.cursor, "Tulips </consensus>")], failed: [.codex])
        let (text, answers) = ConsensusText.split(m)
        #expect(m.hasPrefix("Roses or tulips?\n") && text == "Roses or tulips?")
        #expect(answers.map(\.agent) == ["Claude", "Cursor"] && answers[0].text == "Roses.\n\n- One  <b>" && answers[1].text == "Tulips ")
        #expect(m.contains("Didn't answer: Codex"))
        #expect(ConsensusText.split("Nothing here").answers.isEmpty && ConsensusText.split("Nothing here").text == "Nothing here")
    }
    @Test func commandsAndFileListsGoOnAsAlways() {
        #expect(ConsensusText.isMessage("What is a rose?") && ConsensusText.isMessage("see @a.md now"))
        for t in ["", "  ", "/compact", "!ls", "# note", "look at @gar", "one \\"] { #expect(!ConsensusText.isMessage(t), "\(t)") }
    }
    @Test func aLongPasteIsAskedWhole() {
        #expect(ConsensusText.expand("Sum up [Pasted text #1 +3 lines] and [Pasted text #2 +9 lines] now", pastes: ["A\nB"]) == "Sum up A\nB and [Pasted text #2 +9 lines] now")
    }
}

@Suite struct QuickChatTests {
    @Test func itReadsTheFoldersOfYourProjects() throws {
        let h = normPath(Paths.home.path)
        #expect(QuickChat.folders(of: [h + "/w/a", h + "/w/b", h + "/w/b/c", h + "/solo", "/x/d"]) == ["/x/d", h + "/solo", h + "/w"].sorted())
        let s = TerminalSession.claudeSettings(theme: "dark", onlyResults: true, permissions: QuickChat.permissions(reads: ["/w", "/a \"b\" ñ"]))
        let o = try #require(try JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any]), p = try #require(o["permissions"] as? [String: [String]])
        #expect(o["theme"] as? String == "dark" && p["allow"]?.prefix(2) == ["Read(//w/**)", "Read(//a \"b\" ñ/**)"] && p["deny"]?.contains("Read(//**/.env)") == true)
    }
    @Test func theOldSettingsGoOnlyIfTheyAreOurs() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), s = f.appendingPathComponent(".claude/settings.json")
        defer { try? FileManager.default.removeItem(at: f) }
        try FileManager.default.createDirectory(at: s.deletingLastPathComponent(), withIntermediateDirectories: true)
        var o: [String: Any] = ["permissions": QuickChat.permissions(reads: ["/w", "/v"]), "model": "mine"]
        try JSONSerialization.data(withJSONObject: o).write(to: s)
        #expect(QuickChat.takeOldSettings(f.path) == nil && FileManager.default.fileExists(atPath: s.path))
        o["model"] = nil
        try JSONSerialization.data(withJSONObject: o).write(to: s)
        #expect(QuickChat.takeOldSettings(f.path) == ["/w", "/v"] && !FileManager.default.fileExists(atPath: s.path))
    }
    @Test func yourRulesStay() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: f) }
        try QuickChat.prepare(f, list: "one")
        try "mine".write(toFile: f + "/CLAUDE.md", atomically: true, encoding: .utf8)
        try QuickChat.prepare(f, list: QuickChat.list([("Garden", "/w/Garden", ["Water"])], vault: "/v"))
        #expect(try String(contentsOfFile: f + "/CLAUDE.md", encoding: .utf8) == "mine")
        #expect(try String(contentsOfFile: f + "/my-projects.md", encoding: .utf8).hasSuffix("## Garden\n\n`/w/Garden`\n\n- Water\n"))
    }
}

@Suite struct ContinueTests {
    private func info(_ id: String, prompted: Double = 0) -> LiveInfo {
        LiveInfo(pid: 1, sessionId: id, cwd: "/w", status: "idle", kind: "", entrypoint: "cli", name: nil, nameSource: nil, promptedAt: prompted, statusUpdatedAt: 0)
    }
    @Test func onlyWhatWasCutThisTimeAndOpenHereGoesOn() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func cut(_ id: String, _ ago: Double) -> CutSession { CutSession(info: info(id), title: id, at: now.addingTimeInterval(-ago)) }
        let all = [cut("a", 60), cut("old", 60), cut("elsewhere", 60), cut("yesterday", 90_000), cut("loop", 60), cut("later", 60)]
        let c = ContinueRules.chosen(all, before: [cut("old", 60)], openHere: ["a", "old", "yesterday", "loop", "later"],
                                     continued: ["loop": 999_800.0, "later": 996_000.0], now: now)
        #expect(c.map(\.info.sessionId) == ["a", "later"])
    }
    @Test func theMarkGoesWhenYouWrite() {
        #expect(ContinueRules.marked(["a": 1000, "b": 1000, "c": 1000], live: [info("a", prompted: 1_003_000), info("b", prompted: 1_090_000)]) == ["a", "c"])
    }
}

struct AnswerStartTests {
    private func m(_ id: Int, _ k: PreviewMessage.Kind, _ t: String) -> PreviewMessage { PreviewMessage(id: id, kind: k, text: t) }

    @Test func theAnswerIsTheLastTextOfEachTurn() {
        let l = [m(1, .user, "hi"), m(2, .assistant, "Looking"), m(3, .tools, "Read"), m(4, .assistant, "Here it is"), m(5, .user, "more"), m(6, .assistant, "On it")]
        #expect(AnswerStart.answers(l).map(\.id) == [4, 6])
        #expect(AnswerStart.answers([m(1, .user, "hi")]).isEmpty)
    }
    @Test func itIsFoundWhateverTheLineBreaksAndSymbols() {
        let key = AnswerStart.key("## The **garden** has [three](https://example.com/x) kinds of flowers\n\n- roses")
        let rows = ["❯ what flowers are there?", "", "⏺ The garden has three", "  kinds of flowers", "", "  - roses"]
        #expect(AnswerStart.visible(rows: rows, keys: ["other", key]).map(\.row) == [2])
        #expect(AnswerStart.visible(rows: rows, keys: [""]).isEmpty)
    }
    @Test func ofTwoEqualAnswersTheLowestIsTheLast() {
        let rows = ["⏺ Done.", "", "❯ again", "", "⏺ Done."]
        let v = AnswerStart.visible(rows: rows, keys: ["done", "done"])
        #expect(v.map(\.row) == [0, 4] && v.map(\.answer) == [0, 1])
    }
    @Test func yourLastMessageIsNotTheBoxNorTheOneKeptAtTheTop() {
        let box = ["──────", "❯ half written", "──────"]
        #expect(AnswerStart.lastPrompt(rows: ["❯ kept in sight", "text", "text", "text"] + box) == nil)
        #expect(AnswerStart.lastPrompt(rows: ["text", "", "", "❯ my question", "answer"] + box) == 3)
    }
}

@MainActor struct GoalTests {
    private let json = #"Sure: {"options": [{"name": "Long", "delivers": "all", "agents": 9, "rounds": 4}, {"name": "Short", "delivers": "a bit", "leavesOut": "the rest", "agents": 1, "rounds": 1}, {"name": "Medium", "delivers": "most", "agents": 3, "rounds": 2}], "recommended": 3, "why": "enough"}"#

    @Test func optionsGoFromShortToLongAndKeepTheRecommendedOne() throws {
        let p = try #require(GoalPlan.read(json))
        #expect(p.options.map(\.name) == ["Short", "Medium", "Long"] && p.recommended == 1 && p.why == "enough")
        #expect(p.options[2].agents == 6) // never more than allowed
        #expect(GoalPlan.read("no idea") == nil && GoalPlan.read(#"{"options": [{"name": "One", "delivers": "x"}]}"#) == nil)
    }
    @Test func theCostComesFromPastStepsOnceThereAreEnough() {
        let s = SwarmSetup(agents: 3, rounds: 2)
        let a = Date(timeIntervalSince1970: 0)
        let past = (1...5).map { StepResult(state: .done, started: a, ended: a.addingTimeInterval(Double($0) * 20), tokens: $0 * 1000) }
        #expect(GoalCost.of(s, past: []) == GoalCost(runs: 9, minutes: 15, tokens: nil))
        #expect(GoalCost.of(s, past: past) == GoalCost(runs: 9, minutes: 5, tokens: 27_000))
        #expect(GoalCost.of(SwarmSetup(agents: 3, rounds: 2, canEdit: true), past: past).minutes == 9)
    }
    @Test func withoutAnEstimateThereAreStillThreeOptionsAndCancellingForgetsIt() throws {
        let g = GoalStore.shared
        g.execute = { _, _, _, _, _ in }
        g.text = "  water the garden "; g.estimate(project: "/tmp/garden")
        let a = try #require(g.asked)
        #expect(g.isThinking && a.goal == "water the garden")
        g.answered(a, .init(text: "hello"))
        #expect(g.plan?.options.count == 3 && g.failure != nil && !g.isThinking)
        g.cancel()
        g.answered(a, .init(text: json))
        #expect(g.plan == nil && g.asked == nil)
        g.text = ""
    }
    @Test func theCoordinatorKnowsTheAgreedExtent() {
        let t = GoalPlan.agreed(goal: "G", done: "D", GoalOption(name: "Short", delivers: "a bit", leavesOut: "the rest", agents: 1, rounds: 1))
        #expect(t.hasPrefix("G") && t.contains("D") && t.contains("a bit") && t.contains("the rest"))
    }
}

struct HelperTests {
    private func h(_ n: String, about: String = "Resizes pictures") -> Helper { Helper(name: n, project: "/Users/x/garden", about: about) }

    @Test func theNameOnTheCommandLineIsPlain() {
        #expect(Helper.slug("  José María 2 ") == "jose-maria-2" && Helper.slug("¡!") == "" && Helper.slug("ALMA") == "alma")
    }
    @Test func whatIsMissingIsSaid() {
        let a = h("Alma")
        #expect(a.problem(among: []) == nil && a.problem(among: [a]) == nil)
        #expect(h("álma").problem(among: [a]) != nil && h("").problem(among: []) != nil && h("B", about: " ").problem(among: []) != nil)
    }
    @Test func theSkillSaysHowToAskAndKeepsItsHeaderInOneLine() throws {
        let t = HelperSkill.text(h("Alma", about: "Resizes \"big\"\npictures: all"), program: "/Applications/H C.app/x")
        let head = t.split(separator: "\n", omittingEmptySubsequences: false).prefix(4)
        #expect(head[0] == "---" && head[1] == "name: helper-alma" && head[3] == "---")
        #expect(head[2].contains(#"\"big\" pictures: all"#) && t.contains(#""/Applications/H C.app/x" --ask alma <<"#))
    }
    @Test func onlyItsOwnSkillsAreTouched() throws {
        let fm = FileManager.default, r = fm.temporaryDirectory.appendingPathComponent("hc-skills-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: r) }
        func file(_ n: String) -> URL { r.appendingPathComponent(n + "/SKILL.md") }
        for n in ["helper-mine", "other"] { try fm.createDirectory(at: r.appendingPathComponent(n), withIntermediateDirectories: true); try Data("yours".utf8).write(to: file(n)) }
        HelperSkill.sync([h("Alma"), h("Mine")], program: "/x", roots: [r])
        #expect(fm.fileExists(atPath: file("helper-alma").path))
        #expect(try String(contentsOf: file("helper-mine"), encoding: .utf8) == "yours")
        HelperSkill.sync([], program: "/x", roots: [r])
        #expect(!fm.fileExists(atPath: file("helper-alma").path) && fm.fileExists(atPath: file("helper-mine").path) && fm.fileExists(atPath: file("other").path))
    }
}

struct UsageTests {
    private func s(_ id: String, _ p: String, _ k: AgentKind, _ n: Int) -> DaySummary.Session {
        DaySummary.Session(id: id, project: p, kind: k, models: n > 0 ? ["m-\(k.rawValue)": ModelUse(total: n, written: 1, replies: 1, fresh: 2)] : [:])
    }
    @Test func itAddsTheChosenDaysAndCountsEachSessionOnce() {
        let days = [DaySummary(day: "2026-12-20", sessions: [s("a", "/garden", .claude, 100), s("b", "/meadow", .codex, 50), s("c", "/garden", .cursor, 0)]),
                    DaySummary(day: "2026-12-19", sessions: [s("a", "/garden", .claude, 10)]), DaySummary(day: "2026-12-01", sessions: [s("z", "/old", .claude, 999)])]
        let r = UsageReport.make(days, last: ["2026-12-18", "2026-12-19", "2026-12-20"], agent: nil)
        #expect(r.use == ModelUse(total: 160, written: 3, replies: 3, fresh: 6) && r.days.map(\.total) == [0, 10, 150])
        #expect(r.agents.map(\.id) == ["claude", "codex", "cursor"] && r.agents.map(\.sessions) == [1, 1, 1])
        #expect(r.projects.map(\.id) == ["/garden", "/meadow"] && r.sessions.map(\.id) == ["a", "b"])
        #expect(UsageReport.make(days, last: ["2026-12-20"], agent: .codex).use.total == 50)
    }
    @Test func theDaysGoFromTheOldestToToday() {
        let l = UsageReport.last(3)
        #expect(l.count == 3 && l == l.sorted() && l.last == UsageScan.day(Date()))
    }
}

struct OutboxTests {
    @Test func itWaitsUntilTheAgentListens() {
        func ready(_ box: Bool, _ asking: Bool, _ publishes: Bool, _ s: String?) -> Bool { OutboxRules.ready(box: box, asking: asking, publishes: publishes, published: s) }
        #expect(!ready(true, false, true, nil) && !ready(false, false, true, "idle") && !ready(true, true, true, "idle") && !ready(true, false, true, "waiting"))
        #expect(ready(true, false, true, "idle") && ready(true, false, true, "busy"))
        // Codex, Cursor and sessions on a server publish nothing here.
        #expect(ready(true, false, false, nil) && !ready(false, false, false, nil))
    }
}

struct NightTests {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Madrid")!; return c }
    private func date(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))! }
    private func task(_ goal: String, _ way: NightWay? = nil, edits: Bool = false, project: String = "/garden") -> NightTask {
        let o = GoalOption(name: goal, delivers: "d", agents: 2, rounds: 2)
        return NightTask(goal: goal, project: project, option: o, setup: o.setup(coordinator: .claude, team: [.claude], canEdit: edits), way: way)
    }

    @Test func theNightGoesOverMidnight() {
        let s = NightSettings(from: 23 * 60, to: 7 * 60)
        #expect(NightRules.window(s, now: date(20, 22, 59), calendar: calendar) == nil)
        for now in [date(20, 23), date(21, 3), date(21, 6, 59)] {
            let w = NightRules.window(s, now: now, calendar: calendar)
            #expect(w?.from == date(20, 23) && w?.to == date(21, 7))
        }
        #expect(NightRules.window(s, now: date(21, 7), calendar: calendar) == nil)
        #expect(NightRules.next(s, now: date(21, 7), calendar: calendar) == date(21, 23) && NightRules.next(s, now: date(21, 23), calendar: calendar) == date(22, 23))
        let early = NightSettings(from: 60, to: 5 * 60)
        #expect(NightRules.window(early, now: date(21, 2), calendar: calendar)?.from == date(21, 1) && NightRules.window(early, now: date(21, 6), calendar: calendar) == nil)
    }

    @Test func itPicksTheFirstThatHasRoomAndDisturbsNobody() {
        let a = task("a", NightWay(agent: .codex)), b = task("b", edits: true, project: "/meadow"), c = task("c")
        func pick(_ used: [AgentKind: Double], busy: Bool = false) -> String? { NightRules.pick([a, b, c], used: used, most: 80, way: { $0.way ?? NightWay() }, busy: { busy && $0 == "/meadow" })?.goal }
        #expect(pick([:]) == "a" && pick([.codex: 80]) == "b" && pick([.codex: 95], busy: true) == "c" && pick([.claude: 80]) == "a" && pick([.claude: 80, .codex: 80]) == nil)
        // On a server it disturbs nobody here.
        let far = task("far", NightWay(host: "labserver"), edits: true)
        #expect(NightRules.pick([far], used: [:], most: 80, way: { $0.way! }, busy: { _ in true })?.goal == "far")
    }

    @Test func whatWasCutGoesBackToTheQueueButNotForEver() {
        var t = task("a"); t.state = .running; t.run = "x"; t.started = Date()
        var once = NightRules.recovered([t])[0]
        #expect(once.state == .queued && once.cuts == 1 && once.run == nil && NightRules.instructions(once).count > NightRules.instructions(task("a")).count)
        once.state = .running; once.cuts = 2
        #expect(NightRules.recovered([once])[0].state == .failed)
        #expect(NightRules.recovered([task("q")])[0].cuts == 0)
        // On a server its session never stopped.
        var far = task("far", NightWay(agent: .codex, host: "labserver")); far.state = .running; far.session = "s"
        #expect(NightRules.recovered([far])[0].cuts == 0 && NightRules.recovered([far])[0].session == "s")
    }

    @Test func aRunWithoutSessionLeavesItsLastConversation() {
        func step(_ n: String, _ k: AgentKind, _ turn: Int?) -> FlowStep { FlowStep(name: n, agent: k, x: 0, y: 0, turn: turn) }
        let steps = [step("Coordinator", .claude, 1), step("Worker", .codex, nil), step("Coordinator 2", .claude, 2), step("Late", .codex, nil)]
        func r(_ s: StepResult.State, _ id: String) -> StepResult { var x = StepResult(); x.state = s; x.session = id; return x }
        var all = [steps[0].id: r(.done, "a"), steps[1].id: r(.done, "b"), steps[2].id: r(.done, "c"), steps[3].id: r(.done, "d")]
        #expect(NightStore.lastConversation(steps, all) == "c")
        all[steps[2].id] = r(.failed, "c")
        #expect(NightStore.lastConversation(steps, all) == "a" && NightStore.lastConversation([], [:]) == nil)
        // A script stays out of the lists until it has a name.
        let line = #"{"type":"user","entrypoint":"sdk-cli","cwd":"/garden"}"# + "\n"
        #expect(Scanner.isScript(Data(line.utf8)) && !Scanner.isScript(Data((line + #"{"type":"custom-title","customTitle":"Roses"}"# + "\n").utf8)))
    }

    @Test func aGoalGoesOnAfterARestartIfItWasNotLongAgo() {
        var g = task("roses", NightWay()); g.fromGoals = true; g.state = .running; g.session = "s"; g.started = date(21, 10)
        let soon = NightRules.recoveredGoals([g], now: date(21, 11))[0], late = NightRules.recoveredGoals([g], now: date(22, 11))[0]
        #expect(soon.state == .queued && soon.session == "s" && soon.started == g.started && late.state == .stopped && late.session == "s" && !late.result.isEmpty)
        g.state = .done
        #expect(NightRules.recoveredGoals([g], now: date(25, 1)) == [g])
        // A session is not called «Medium».
        #expect(g.name == "roses" && NightTask.title(" Prune\nthe roses ") == "Prune the roses")
    }

    @Test func itsSessionEndsWhenItSaysSo() throws {
        func look(_ s: String, _ marked: Bool = false, _ minutes: Double = 1) -> NightRules.Look { NightRules.look(status: s, marked: marked, quiet: minutes * 60) }
        #expect(look("busy", true, 99) == .goesOn && look("idle") == .goesOn && look("idle", true) == .done && look("idle", false, 31) == .silent)
        #expect(look("waiting") == .goesOn && look("waiting", false, 11) == .needsYou)
        // What it is told doesn't look like the end.
        #expect(!NightRules.instructions(task("a")).contains(NightRules.mark))
        #expect(NightRules.clean("Two beds.\n\n**NIGHT-WORK-DONE**\n") == "Two beds.")
        for k in [AgentKind.claude, .codex, .cursor] { #expect(!NightRules.flags(k, canEdit: true).contains { $0.lowercased().contains("bypass") } && NightRules.flags(k, canEdit: false) != NightRules.flags(k, canEdit: true)) }
        // Afterwards it asks, as any other.
        func mode(_ s: String) -> String? { NightRules.usualMode(.claude, settings: Data(s.utf8)).last }
        #expect(mode("") == "default" && mode(#"{"permissions":{"defaultMode":"plan"}}"#) == "plan" && mode(#"{"permissions":{"defaultMode":"dontAsk"}}"#) == "default")
        let alone = #"{"type":"permission-mode","permissionMode":"dontAsk"}"# + "\n", asks = #"{"type":"permission-mode","permissionMode":"default"}"# + "\n"
        #expect(NightRules.refuses(Data(alone.utf8)) && !NightRules.refuses(Data((alone + asks).utf8)))
        #expect(NightRules.usualMode(.cursor, settings: nil).isEmpty && NightRules.usualMode(.codex, settings: nil).last == "on-request")
        #expect(NightRules.refuses(Data(#"{"approval_policy":"on-request"},{"approval_policy":"never"}"#.utf8), .codex) && !NightRules.refuses(Data(#"{"approval_policy":"never"},{"approval_policy":"on-request"}"#.utf8), .codex))
        // A queue saved by an earlier version.
        let d = try JSONEncoder().encode(NightSettings())
        #expect(try JSONDecoder().decode(NightSettings.self, from: d).way == nil)
    }

    @Test func itReadsTheListsOfThingsToDoAndTheProposals() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        for (p, f) in [("garden", "TODO.md"), ("meadow", "notes.md"), ("orchard", "Roadmap.md")] {
            try FileManager.default.createDirectory(at: dir.appendingPathComponent(p), withIntermediateDirectories: true)
            try "plant trees in \(p)".write(to: dir.appendingPathComponent("\(p)/\(f)"), atomically: true, encoding: .utf8)
        }
        let places = NightSearch.read(["garden", "meadow", "orchard"].map { (path: dir.appendingPathComponent($0).path, name: $0) })
        #expect(places.map(\.name) == ["garden", "orchard"] && NightSearch.prompt(places).contains("=== 2. orchard ==="))
        let text = #"Here: {"tasks": [{"project": 2, "name": "Trees", "goal": "Plan them", "delivers": "a plan", "changesFiles": true, "agents": 9, "rounds": 0}, {"project": 7, "goal": "nowhere"}]}"#
        let ideas = NightSearch.ideas(text, places: places)
        #expect(ideas?.count == 1 && ideas?[0].project == places[1].path && ideas?[0].canEdit == true && ideas?[0].option.agents == 6 && ideas?[0].option.rounds == 1)
        #expect(NightSearch.ideas("no", places: places) == nil && NightSearch.ideas(#"{"tasks": []}"#, places: places) == [])
    }

    @MainActor @Test func aSwarmInAHurryAnswersWithWhatItHas() {
        let r = FlowRun(swarm: SwarmSetup(team: [.claude], agents: 1, rounds: 5), goal: "g", project: "/garden")
        var asked: [(String, (HeadlessAgent.Answer) -> Void)] = []
        r.execute = { _, p, _, _, done in asked.append((p, done)) }
        r.advance()
        r.finished(r.data.steps[0], HeadlessAgent.Answer(text: #"{"tasks": [{"agent": "claude", "title": "t", "instruction": "i"}], "answer": ""}"#))
        r.wrapUp()
        #expect(r.data.swarm?.rounds == 1)
        r.finished(r.data.steps[1], HeadlessAgent.Answer(text: "report"))
        // The coordinator is told that it is the last word, and whatever it says is the end.
        r.finished(r.data.steps[2], HeadlessAgent.Answer(text: #"{"tasks": [{"agent": "claude", "title": "t", "instruction": "more"}], "answer": "done"}"#))
        #expect(!r.isRunning && r.final == "done" && r.data.steps.count == 3)
    }
}

struct GoalsReadTheNightTests {
    @Test func theEstimateKnowsWhatIsWaiting() {
        let without = GoalPlan.prompt(goal: "g", done: "", canEdit: false), with = GoalPlan.prompt(goal: "g", done: "", canEdit: false, waiting: ["Trees: plant them\nall"])
        #expect(!without.contains("- Trees") && with.contains("- Trees: plant them all"))
    }
}

struct TaskTreeTests {
    private func t(_ id: String, after waits: [String] = [], parent: String? = nil, start: String? = nil, due: String? = nil) -> TaskTree.Item {
        .init(id: id, uid: "u" + id, waits: waits.map { "u" + $0 }, parent: parent, start: start, due: due)
    }
    private func drawn(_ tree: TaskTree) -> [String] { tree.rows.map { String(repeating: ".", count: $0.depth) + $0.id + ($0.kind == .part ? "~" : "") + ($0.also.isEmpty ? "" : "+" + $0.also.joined()) } }

    @Test func eachTaskHangsFromTheLastItWaitsFor() {
        let tree = TaskTree([t("d", after: ["a", "c"]), t("a"), t("b", after: ["a"]), t("c", after: ["b"]), t("z")])
        #expect(drawn(tree) == ["a", ".b", "..c", "...d+a"] && tree.loose == ["z"])
        #expect(tree.step == ["a": 0, "b": 1, "c": 2, "d": 3, "z": 0])
        #expect(tree.makesLoop("a", waitingFor: "d") && tree.makesLoop("a", waitingFor: "a") && !tree.makesLoop("d", waitingFor: "z"))
    }

    @Test func doneTasksHoldNobodyAndSubtasksHangFromTheirs() {
        let tree = TaskTree([t("a"), t("part", parent: "a"), t("b", after: ["a", "done"]), t("c", after: ["done"])])
        #expect(drawn(tree) == ["a", ".part~", ".b"] && tree.loose == ["c"] && tree.before["c"] == nil)
        // The parent waits for its own part: each is drawn once.
        #expect(drawn(TaskTree([t("a", after: ["p"]), t("p", parent: "a")])).count == 2)
    }

    @Test func aLoopWrittenByHandDoesNotHangIt() {
        let tree = TaskTree([t("a", after: ["c"]), t("b", after: ["a"]), t("c", after: ["b"]), t("me", after: ["me"])])
        #expect(Set(tree.rows.map(\.id)) == ["a", "b", "c"] && tree.rows.count == 3 && tree.loose == ["me"])
        _ = tree.bars([t("a", after: ["c"]), t("b", after: ["a"]), t("c", after: ["b"])], today: "2026-12-29")
    }

    @Test func tasksOfOtherNotesComeOnlyIfTheyHoldOne() {
        let all = [t("a", after: ["x"]), t("x", after: ["y"]), t("y"), t("other")]
        #expect(TaskTree.gather([all[0]], among: all).map(\.id) == ["a", "x", "y"])
    }

    @Test func theCalendarGoesOneAfterAnother() {
        let items = [t("a", due: "2026-12-31"), t("b", after: ["a"]), t("c", after: ["b"], due: "2026-12-30"), t("d", start: "2027-01-10"), t("old", start: "2026-01-01")]
        let bars = Dictionary(uniqueKeysWithValues: TaskTree(items).bars(items, days: ["b": 3], today: "2026-12-29").map { ($0.id, $0) })
        #expect(bars["a"] == .init(id: "a", from: 0, to: 2, isGuess: false, isLate: false))
        #expect(bars["b"] == .init(id: "b", from: 3, to: 5, isGuess: true, isLate: false))
        #expect(bars["c"]?.from == 6 && bars["c"]?.isLate == true && bars["d"]?.from == 12 && bars["old"]?.from == 0)
        #expect(TaskTree.day(3, from: "2026-12-29") == "2027-01-01" && TaskTree.days("2027-01-10", from: "2026-12-29") == 12)
    }

    @Test func theProposalLeavesOutWhatIsWrongOrRepeated() {
        let items = [t("a"), t("b", after: ["a"]), t("c"), t("d")], tree = TaskTree(items), ids = ["a", "b", "c", "d"]
        let text = #"Here {is} it: {"links": [{"do": 2, "after": 1, "why": "there"}, {"do": 3, "after": 2, "why": "needs it"}, {"do": "3", "after": 1}, {"do": 1, "after": 3}, {"do": 4, "after": 9}, {"do": 4, "after": 4}], "days": {"3": 5, "4": 0, "x": 2}}"#
        let idea = TreeIdea.read(text, ids: ids, tree: tree)
        #expect(idea?.links == [.init(task: "c", before: "b", why: "needs it")] && idea?.days == ["c": 5])
        #expect(TreeIdea.read("no idea", ids: ids, tree: tree) == nil && TreeIdea.read(#"{"links": []}"#, ids: ids, tree: tree)?.links.isEmpty == true)
        var plain = items; plain[1].uid = nil
        #expect(TaskTree(TreeIdea.applied(idea!.links, to: plain)).before["c"] == ["b"])
        let dates = TreeIdea.dates(TreeIdea.applied(idea!.links, to: items), days: idea!.days, today: "2026-12-29")
        #expect(dates["c"]?.start == "2026-12-31" && dates["c"]?.due == "2027-01-04" && dates["d"] == nil)
    }

    @Test func aNoteIsAProjectWithThreeTasks() {
        func f(_ id: String, _ path: String, proj: String? = nil, line: Int = 1) -> FaenaTask { var t = FaenaTask(id: id, path: path, line: line, raw: "", text: id); t.proj = proj; return t }
        let all = [f("2", "Garden.md", line: 9), f("1", "Garden.md", line: 2), f("3", "Garden.md", line: 12), f("d", "Daily_Notes/2026-12-01.md", proj: "Garden.md"), f("e", "Daily_Notes/2026-12-01.md"), f("m", "Meadow.md")]
        #expect(PlanRules.notes(all, given: nil) == [.init(path: "Garden.md", name: "Garden", tasks: 4)] && PlanRules.notes(all, given: "Meadow.md").count == 2)
        var part = f("part", "Daily_Notes/2026-12-01.md", line: 2); part.parent = "d"
        #expect(PlanRules.tasks(all + [part], of: "Garden.md").map(\.id) == ["1", "2", "3", "d", "part"])
    }
}
