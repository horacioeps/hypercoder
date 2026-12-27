import SwiftUI
import AppKit
import UserNotifications

@main
enum Launcher {
    static func main() {
        AppLanguage.prepare()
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
                Button("Nueva sesión desde una tarea…") { AppStore.shared.openTasks() }
                    .keyboardShortcut("n", modifiers: [.shift, .command]).disabled(!FaenaStore.shared.isOn)
                Button("Añadir proyecto…") { AppStore.shared.addProjectViaPanel() }
                    .keyboardShortcut("o")
                Button("Abrir la carpeta del proyecto en el Finder") { if let p = AppStore.shared.currentPath { openInFinder(p) } }
                    .keyboardShortcut("o", modifiers: [.option, .command])
                Divider()
                Button("Cerrar proyecto") { AppStore.shared.closeCurrentProject() }
            }
            CommandGroup(after: .toolbar) {
                Button("Aumentar texto") { AppStore.shared.zoom(1) }
                    .keyboardShortcut("+")
                Button("Reducir texto") { AppStore.shared.zoom(-1) }
                    .keyboardShortcut("-")
                Button("Tamaño normal") { AppStore.shared.zoom(0) }
                    .keyboardShortcut("0")
                Divider()
                Button("Mostrar u ocultar los atajos en pantalla") { MainActor.assumeIsolated { AppStore.shared.showHints.toggle() } }
                    .keyboardShortcut("k", modifiers: [.control, .command])
                Button("Mostrar u ocultar las sesiones") { MainActor.assumeIsolated { AppStore.shared.showLeftPanel.toggle() } }
                    .keyboardShortcut("s", modifiers: [.control, .command])
                Button("Mostrar u ocultar el panel derecho") { MainActor.assumeIsolated { AppStore.shared.showRightPanel.toggle() } }
                    .keyboardShortcut("i", modifiers: [.option, .command])
                Button("Plegar o desplegar las secciones del panel derecho") {
                    MainActor.assumeIsolated { withAnimation(.easeInOut(duration: 0.18)) { AppStore.shared.toggleAllCards() } }
                }
                    .keyboardShortcut("p", modifiers: [.option, .command])
                Button("Ocultar o mostrar los proyectos personales") { MainActor.assumeIsolated { AppStore.shared.toggleHidingPersonal() } }
                    .keyboardShortcut("h", modifiers: [.control, .command])
                Divider()
                Button { MainActor.assumeIsolated { let f = FlowStore.shared; f.panel = f.panel == .workflows ? nil : .workflows } } label: { Text(verbatim: "Workflows") }
                    .keyboardShortcut("w", modifiers: [.option, .command])
                Button { MainActor.assumeIsolated { let f = FlowStore.shared; f.panel = f.panel == .swarms ? nil : .swarms } } label: { Text(verbatim: "Agentic Swarms") }
                    .keyboardShortcut("s", modifiers: [.option, .command])
                Divider()
                Button("Hilos del proyecto") { MainActor.assumeIsolated { AppStore.shared.toggleThreads() } }
                    .keyboardShortcut("t", modifiers: [.option, .command])
                Button("Ver solo el resultado / todos los pasos de Claude") { MainActor.assumeIsolated { AppStore.shared.onlyResults.toggle() } }
                Button("Alternar chat / terminal") { MainActor.assumeIsolated { AppStore.shared.setChatMode(!AppStore.shared.chatMode) } }
                    .keyboardShortcut("t")
            }
            CommandGroup(before: .appTermination) {
                Button("Reiniciar Hypercoder…") { AppStore.shared.requestRestart() }
            }
            CommandGroup(replacing: .help) {
                ShortcutsMenuItem()
                ChangelogMenuItem()
            }
            CommandMenu("Proyectos") {
                Button("Proyecto siguiente   ⌘W") { AppStore.shared.cycleProject(back: false) }
                Button("Proyecto anterior   ⌘⇧W") { AppStore.shared.cycleProject(back: true) }
                Button("Sesión siguiente   ⌃Tab") { AppStore.shared.cycleSession(back: false) }
                Button("Sesión anterior   ⌃⇧Tab") { AppStore.shared.cycleSession(back: true) }
                Divider()
                ForEach(0..<9, id: \.self) { i in
                    Button("Proyecto \(i + 1)") { AppStore.shared.selectProject(index: i) }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
            }
        }

        Settings {
            SettingsView().environment(AppStore.shared)
        }

        Window("Atajos de teclado", id: "atajos") {
            ShortcutsView()
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        Window("Novedades", id: "novedades") {
            ChangelogView()
        }
        .defaultSize(width: 560, height: 640)
        .defaultPosition(.center)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        if DebugSnapshot.isOn { MainActor.assumeIsolated { DebugSnapshot.stayOutOfSight() } }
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
        MainActor.assumeIsolated { _ = AppStore.shared }
        installShortcuts()
        BarHook.start()
        Handoff.start()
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
            AppStore.shared.stopAll()
            FlowStore.shared.stopAll()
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
