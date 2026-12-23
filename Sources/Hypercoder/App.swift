import SwiftUI
import AppKit
import UserNotifications

@main
struct HypercoderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Hypercoder", id: "main") {
            RootView()
                .environment(AppStore.shared)
                .frame(minWidth: 760, minHeight: 440)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nueva sesión") { AppStore.shared.newSession() }
                    .keyboardShortcut("n")
                Button("Añadir proyecto…") { AppStore.shared.addProjectViaPanel() }
                    .keyboardShortcut("o")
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
                Divider()
                Button("Alternar chat / terminal") { MainActor.assumeIsolated { AppStore.shared.setChatMode(!AppStore.shared.chatMode) } }
                    .keyboardShortcut("t")
            }
            CommandGroup(replacing: .help) {
                ShortcutsMenuItem()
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
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if Bundle.main.bundleIdentifier != nil {
            let c = UNUserNotificationCenter.current()
            c.delegate = self
            c.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
        MainActor.assumeIsolated { _ = AppStore.shared }
        installShortcuts()
        DebugSnapshot.startIfRequested()
    }

    /// Atajos que deben llegar antes que la terminal y que el menú:
    /// ⌘W / ⌘⇧W cambian de proyecto (no cierran la ventana) y ⌃Tab / ⌃⇧Tab cambian de sesión.
    private func installShortcuts() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .shift, .control, .option])
            let isW = event.charactersIgnoringModifiers?.lowercased() == "w"
            let isTab = event.keyCode == 48
            if isW, mods == [.command] || mods == [.command, .shift] {
                MainActor.assumeIsolated { AppStore.shared.cycleProject(back: mods.contains(.shift)) }
                return nil
            }
            // ⌥⌘+ / ⌥⌘- / ⌥⌘0: tamaño del texto de los paneles.
            if mods == [.command, .option], let c = event.charactersIgnoringModifiers {
                switch c {
                case "+", "=", "±": MainActor.assumeIsolated { AppStore.shared.zoomPanels(1) }; return nil
                case "-", "–": MainActor.assumeIsolated { AppStore.shared.zoomPanels(-1) }; return nil
                case "0", "º": MainActor.assumeIsolated { AppStore.shared.zoomPanels(0) }; return nil
                default: break
                }
            }
            // ⌥⌘↓ / ⌥⌘↑: sesiones abiertas de todos los proyectos (lista del panel derecho).
            if mods == [.command, .option], event.keyCode == 125 || event.keyCode == 126 {
                MainActor.assumeIsolated { AppStore.shared.cycleActivity(back: event.keyCode == 126) }
                return nil
            }
            // ⌃⌘E: estilo Clásico ↔ Apple.
            if mods == [.command, .control], event.charactersIgnoringModifiers?.lowercased() == "e" {
                MainActor.assumeIsolated {
                    let s = AppStore.shared
                    s.applyPreset(s.style == .apple ? .classic : .apple)
                }
                return nil
            }
            // ⌥⌘F: fork de la sesión elegida desde el final.
            if mods == [.command, .option], event.charactersIgnoringModifiers?.lowercased() == "f" {
                MainActor.assumeIsolated {
                    let s = AppStore.shared
                    if let p = s.currentPath, let id = s.selection[p] { s.fork(id, in: p) }
                }
                return nil
            }
            // ⌘T: chat ↔ terminal, también cuando la terminal tiene el foco.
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

    // Cerrar la ventana no cierra las sesiones: siguen en marcha y vuelves con un clic en el Dock.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { AppStore.shared.confirmQuit() } ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppStore.shared.saveOpenSessions()
            AppStore.shared.stopAll()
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
        completionHandler()
    }
}
