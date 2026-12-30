import SwiftUI
import AppKit
import UserNotifications

@main
enum Launcher {
    static func main() {
        OfflineExec.runIfAsked()
        ServerSetup.runIfAsked()
        AppLanguage.prepare()
        HelperRun.runIfAsked()
        HypercoderApp.main()
    }
}

struct HypercoderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Hypercoder", id: "main") {
            RootView()
                .environment(AppStore.shared)
                .environment(FlowStore.shared)
                .frame(minWidth: 760, minHeight: 440)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                NewSessionMenuItems().environment(AppStore.shared)
                Button("New Session from a Task…") { AppStore.shared.openTasks() }
                    .keyboardShortcut("n", modifiers: [.shift, .command]).disabled(!FaenaStore.shared.isOn)
                Button("New Quick Chat") { AppStore.shared.openQuickChat() }
                    .keyboardShortcut("c", modifiers: [.option, .command])
                Button("New Project…") { ProjectCreator.shared.open() }
                    .keyboardShortcut("n", modifiers: [.option, .command])
                Button("Add Project…") { AppStore.shared.addProjectViaPanel() }
                    .keyboardShortcut("o")
                Button("Open the project's folder in the Finder") { if let p = AppStore.shared.currentPath { openInFinder(p) } }
                    .keyboardShortcut("o", modifiers: [.option, .command])
                Divider()
                Button("Close Project") { AppStore.shared.closeCurrentProject() }
            }
            CommandGroup(after: .toolbar) {
                Button("Larger Text") { AppStore.shared.zoomShown(1) }
                    .keyboardShortcut("+")
                Button("Smaller Text") { AppStore.shared.zoomShown(-1) }
                    .keyboardShortcut("-")
                Button("Actual Size") { AppStore.shared.zoomShown(0) }
                    .keyboardShortcut("0")
                Divider()
                Button("Show or Hide On-Screen Shortcuts") { MainActor.assumeIsolated { AppStore.shared.showHints.toggle() } }
                    .keyboardShortcut("k", modifiers: [.control, .command])
                Button("Show or Hide Sessions") { MainActor.assumeIsolated { AppStore.shared.showLeftPanel.toggle() } }
                    .keyboardShortcut("s", modifiers: [.control, .command])
                Button("Show or Hide Right Panel") { MainActor.assumeIsolated { AppStore.shared.showRightPanel.toggle() } }
                    .keyboardShortcut("i", modifiers: [.option, .command])
                Button("Fold or Unfold Right Panel Sections") {
                    MainActor.assumeIsolated { withAnimation(.easeInOut(duration: 0.18)) { AppStore.shared.toggleAllCards() } }
                }
                    .keyboardShortcut("p", modifiers: [.option, .command])
                Button("Hide or show personal projects") { MainActor.assumeIsolated { AppStore.shared.toggleHidingPersonal() } }
                    .keyboardShortcut("h", modifiers: [.control, .command])
                Divider()
                Button { MainActor.assumeIsolated { let f = FlowStore.shared; f.panel = f.panel == .workflows ? nil : .workflows } } label: { Text(verbatim: "Workflows") }
                    .keyboardShortcut("w", modifiers: [.option, .command])
                Button("Home") { MainActor.assumeIsolated { AppStore.shared.goHome() } }
                    .keyboardShortcut("h", modifiers: [.shift, .command])
                Button("Goals") { MainActor.assumeIsolated { let f = FlowStore.shared; f.panel = f.panel == .goals ? nil : .goals } }
                    .keyboardShortcut("l", modifiers: [.option, .command])
                Button { MainActor.assumeIsolated { let f = FlowStore.shared; f.panel = f.panel == .swarms ? nil : .swarms } } label: { Text(verbatim: "Agentic Swarms") }
                    .keyboardShortcut("s", modifiers: [.option, .command])
                Button("Helpers") { MainActor.assumeIsolated { let f = FlowStore.shared; f.panel = f.panel == .helpers ? nil : .helpers } }
                    .keyboardShortcut("a", modifiers: [.option, .command])
                Button("Night") { MainActor.assumeIsolated { let f = FlowStore.shared; f.panel = f.panel == .night ? nil : .night } }
                    .keyboardShortcut("b", modifiers: [.option, .command])
                Button("Plan") { MainActor.assumeIsolated { let f = FlowStore.shared; f.panel = f.panel == .plan ? nil : .plan } }
                    .keyboardShortcut("k", modifiers: [.option, .command]).disabled(!FaenaStore.shared.isOn)
                Button("Usage") { MainActor.assumeIsolated { let f = FlowStore.shared; if f.panel == .usage, !Journal.shared.showsDays { f.panel = nil } else { Journal.shared.showsDays = false; f.panel = .usage } } }
                    .keyboardShortcut("u", modifiers: [.option, .command])
                Button("Your Days") { MainActor.assumeIsolated { if FlowStore.shared.panel == .usage, Journal.shared.showsDays { FlowStore.shared.panel = nil } else { Journal.shared.open() } } }
                    .keyboardShortcut("j", modifiers: [.option, .command])
                Button("Session Summary") { MainActor.assumeIsolated { let f = FlowStore.shared; f.panel = f.panel == .summary ? nil : .summary } }
                    .keyboardShortcut("y", modifiers: [.option, .command])
                Button("Daily Summary") { MainActor.assumeIsolated { let f = FlowStore.shared; f.panel = f.panel == .daily ? nil : .daily } }
                    .keyboardShortcut("y", modifiers: [.shift, .command])
                Button("Review with Another Model…") { ReviewStore.shared.open() }
                    .keyboardShortcut("r", modifiers: [.option, .command])
                Divider()
                Button("Project threads") { MainActor.assumeIsolated { AppStore.shared.toggleThreads() } }
                    .keyboardShortcut("t", modifiers: [.option, .command])
                Button("Show Only Claude's Result / Every Step") { MainActor.assumeIsolated { AppStore.shared.onlyResults.toggle() } }
                Button("Switch Chat / Terminal") { MainActor.assumeIsolated { AppStore.shared.setChatMode(!AppStore.shared.chatMode) } }
                    .keyboardShortcut("t")
            }
            CommandGroup(before: .appTermination) {
                Button("Restart Hypercoder…") { AppStore.shared.requestRestart() }
            }
            CommandGroup(replacing: .help) {
                ManualMenuItem()
                ShortcutsMenuItem()
                ChangelogMenuItem()
            }
            PromptMenu()
            CommandMenu("Projects") {
                Button("Next Project   ⌘W") { AppStore.shared.cycleProject(back: false) }
                Button("Previous Project   ⌘⇧W") { AppStore.shared.cycleProject(back: true) }
                Button("Next Session   ⌃Tab") { AppStore.shared.cycleSession(back: false) }
                Button("Previous Session   ⌃⇧Tab") { AppStore.shared.cycleSession(back: true) }
                Divider()
                ForEach(0..<9, id: \.self) { i in
                    Button("Project \(i + 1)") { AppStore.shared.selectProject(index: i) }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
            }
        }

        Settings {
            SettingsView().environment(AppStore.shared)
        }

        Window("Keyboard Shortcuts", id: "atajos") {
            ShortcutsView()
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        if DebugSnapshot.isOn { MainActor.assumeIsolated { DebugSnapshot.stayOutOfSight() } }
    }

    /// hypercoder://session/<id>, from Obsidian or Faena.
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { urls.forEach(AppStore.shared.openLink) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !DebugSnapshot.isOn { NSApp.setActivationPolicy(.regular) }
        // Set the Dock icon from the bundle at launch, so a new icon shows even if the Dock cached the old one.
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
        }
        if Bundle.main.bundleIdentifier != nil, ProcessInfo.processInfo.environment["HYPERCODER_TEST"] == nil {
            let c = UNUserNotificationCenter.current()
            c.delegate = self
            c.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
        MainActor.assumeIsolated { _ = AppStore.shared; Explainer.shared.start() }
        installShortcuts()
        BarHook.start()
        MainActor.assumeIsolated { HelperStore.shared.start() }
        Handoff.start()
        MainActor.assumeIsolated { PhoneServer.shared.start() }
        DebugSnapshot.startIfRequested()
    }

    /// Shortcuts that must be handled before the terminal and the menu:
    /// ⌘W / ⌘⇧W switch project (they don't close the window) and ⌃Tab / ⌃⇧Tab switch session.
    private func installShortcuts() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .shift, .control, .option])
            let isW = event.charactersIgnoringModifiers?.lowercased() == "w"
            let isTab = event.keyCode == 48
            if isW, mods == [.command] || mods == [.command, .shift] {
                MainActor.assumeIsolated { AppStore.shared.cycleProject(back: mods.contains(.shift)) }
                return nil
            }
            // ⌥⌘+ / ⌥⌘- / ⌥⌘0: panel text size.
            if mods == [.command, .option], let c = event.charactersIgnoringModifiers {
                switch c {
                case "+", "=", "±": MainActor.assumeIsolated { AppStore.shared.zoomPanels(1) }; return nil
                case "-", "–": MainActor.assumeIsolated { AppStore.shared.zoomPanels(-1) }; return nil
                case "0", "º": MainActor.assumeIsolated { AppStore.shared.zoomPanels(0) }; return nil
                default: break
                }
            }
            // ⌥⌘↓ / ⌥⌘↑: open sessions of every project (right panel list).
            if mods == [.command, .option], event.keyCode == 125 || event.keyCode == 126 {
                MainActor.assumeIsolated { AppStore.shared.cycleActivity(back: event.keyCode == 126) }
                return nil
            }
            // ⌘↑ / ⌘↓: start of the agent's answer, and back to the end.
            if mods == [.command], event.keyCode == 125 || event.keyCode == 126,
               MainActor.assumeIsolated({ AppStore.shared.answerKey(up: event.keyCode == 126) }) { return nil }
            // ⌃⌘E: style Classic ↔ Apple.
            if mods == [.command, .control], event.charactersIgnoringModifiers?.lowercased() == "e" {
                MainActor.assumeIsolated {
                    let s = AppStore.shared
                    s.applyPreset(s.style == .apple ? .classic : .apple)
                }
                return nil
            }
            // ⌥⌘F: fork the selected session from its end.
            if mods == [.command, .option], event.charactersIgnoringModifiers?.lowercased() == "f" {
                MainActor.assumeIsolated {
                    let s = AppStore.shared
                    if let p = s.currentPath, let id = s.selection[p] { s.fork(id, in: p) }
                }
                return nil
            }
            // ⌘T: chat ↔ terminal, also when the terminal has focus.
            if event.charactersIgnoringModifiers?.lowercased() == "t", mods == [.command] {
                MainActor.assumeIsolated { AppStore.shared.setChatMode(!AppStore.shared.chatMode) }
                return nil
            }
            if isTab, mods == [.control] || mods == [.control, .shift] {
                MainActor.assumeIsolated { AppStore.shared.cycleSession(back: mods.contains(.shift)) }
                return nil
            }
            return event
        }
    }

    // Closing the window doesn't end the sessions: they keep running and a click on the Dock icon brings it back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { AppStore.shared.confirmQuit() } ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppStore.shared.saveOpenSessions()
            AppStore.shared.recordWork(last: true)
            Journal.shared.save()
            AppStore.shared.stopAll()
            NightStore.shared.stopAll()
            FlowStore.shared.stopAll()
            Consensus.shared.stopAll()
            MacAccess.shared.stopAll()
            PhoneTunnel.shared.stop()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if let id = info["sessionId"] as? String, let project = info["project"] as? String {
            DispatchQueue.main.async { MainActor.assumeIsolated { AppStore.shared.show(sessionId: id, project: project) } }
        }
        if let id = info["flowRun"] as? String {
            DispatchQueue.main.async { MainActor.assumeIsolated { NSApp.activate(ignoringOtherApps: true); FlowStore.shared.show(id) } }
        }
        completionHandler()
    }
}
