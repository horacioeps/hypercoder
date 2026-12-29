import SwiftUI

/// Hypercoder's shortcut list, grouped like in Apple's apps.
enum ShortcutCatalog {
    struct Item: Identifiable { let id = UUID(); let keys: [String]; let text: String.LocalizationValue }
    struct Group: Identifiable { let id = UUID(); let title: String.LocalizationValue; let symbol: String; let items: [Item] }

    static let groups: [Group] = [
        Group(title: "Projects", symbol: "folder", items: [
            Item(keys: ["⌥", "⌘", "C"], text: "New quick chat"),
            Item(keys: ["⌥", "⌘", "N"], text: "New project from nothing"),
            Item(keys: ["⌘", "O"], text: "Open project (Cursor's recent ones)"),
            Item(keys: ["⌥", "⌘", "O"], text: "Open the project's folder in the Finder"),
            Item(keys: ["⌃", "⌘", "H"], text: "Hide or show personal projects"),
            Item(keys: ["⌘", "W"], text: "Next project"),
            Item(keys: ["⇧", "⌘", "W"], text: "Previous project"),
            Item(keys: ["⌘", "1…9"], text: "Go to project 1–9"),
        ]),
        Group(title: "Sessions", symbol: "bubble.left.and.bubble.right", items: [
            Item(keys: ["⌘", "N"], text: "New session"),
            Item(keys: ["⇧", "⌘", "N"], text: "New session from a Faena task"),
            Item(keys: ["⌥", "⌘", "T"], text: "Project threads"),
            Item(keys: ["⌥", "⌘", "F"], text: "Fork the session (from the end)"),
            Item(keys: ["⌃", "⇥"], text: "Next session"),
            Item(keys: ["⌃", "⇧", "⇥"], text: "Previous session"),
            Item(keys: ["↩"], text: "Open the selected session"),
            Item(keys: ["⌥", "⌘", "↓"], text: "Next open session (all projects)"),
            Item(keys: ["⌥", "⌘", "↑"], text: "Previous open session (all projects)"),
        ]),
        Group(title: "View", symbol: "rectangle.split.2x1", items: [
            Item(keys: ["⇧", "⌘", "H"], text: "Home: back to the sessions"),
            Item(keys: ["⌘", "T"], text: "Switch between chat and terminal"),
            Item(keys: ["⌃", "⌘", "S"], text: "Hide / show the sessions"),
            Item(keys: ["⌥", "⌘", "I"], text: "Hide / show the right panel"),
            Item(keys: ["⌥", "⌘", "P"], text: "Fold / unfold the right panel sections"),
            Item(keys: ["⌥", "⌘", "G"], text: "Suggest how to go on with the prompt"),
            Item(keys: ["⌥", "⌘", "J"], text: "Your days: projects, sessions, time and tokens"),
            Item(keys: ["⌥", "⌘", "B"], text: "Night: the queue of long tasks"),
            Item(keys: ["⌥", "⌘", "K"], text: "Plan: the project's tasks in order"),
            Item(keys: ["⌥", "⌘", "U"], text: "Usage: the tokens of each agent"),
            Item(keys: ["⌥", "⌘", "Y"], text: "Session Summary: what was asked and done"),
            Item(keys: ["⇧", "⌘", "Y"], text: "Daily Summary: what was done in all the projects"),
            Item(keys: ["⌘", "+"], text: "Chat and terminal: larger text"),
            Item(keys: ["⌘", "−"], text: "Chat and terminal: smaller text"),
            Item(keys: ["⌘", "0"], text: "Chat and terminal: actual size"),
            Item(keys: ["⌥", "⌘", "+"], text: "Panels: larger text"),
            Item(keys: ["⌥", "⌘", "−"], text: "Panels: smaller text"),
            Item(keys: ["⌥", "⌘", "0"], text: "Panels: actual size"),
            Item(keys: ["⌘", ","], text: "Settings"),
            Item(keys: ["⌃", "⌘", "E"], text: "Style Classic ↔ Apple"),
            Item(keys: ["⌘", "/"], text: "Keyboard Shortcuts"),
            Item(keys: ["⌃", "⌘", "K"], text: "Show or hide the shortcuts next to the buttons"),
        ]),
        Group(title: "Chat", symbol: "text.bubble", items: [
            Item(keys: ["↩"], text: "Send"),
            Item(keys: ["⇧", "↩"], text: "New line"),
            Item(keys: ["esc"], text: "Stop Claude"),
            Item(keys: ["⌘", "V"], text: "Paste an image"),
        ]),
        Group(title: "Prompt", symbol: "character.cursor.ibeam", items: [
            Item(keys: ["⌃", "⌘", "V"], text: "Dictate"),
            Item(keys: ["⇧", "⌘", "A"], text: "Attach images or files"),
            Item(keys: ["⌥", "⌘", "E"], text: "Turn Consensus on or off"),
            Item(keys: ["⌘", "↑"], text: "Go to the start of the answer; again, to the one before"),
            Item(keys: ["⌘", "↓"], text: "Go to the end of the conversation"),
            Item(keys: ["⌥", "⌘", "1…9"], text: "Send one of your phrases"),
            Item(keys: ["⇧", "⇥"], text: "Next mode of the agent (terminal)"),
        ]),
        Group(title: "Several agents", symbol: "point.3.connected.trianglepath.dotted", items: [
            Item(keys: ["⌥", "⌘", "W"], text: "Open or close the workflows"),
            Item(keys: ["⌥", "⌘", "L"], text: "Open or close the goals"),
            Item(keys: ["⌥", "⌘", "S"], text: "Open or close the swarms"),
            Item(keys: ["⌥", "⌘", "A"], text: "Open or close the helpers"),
            Item(keys: ["⌥", "⌘", "R"], text: "Review the last sessions with another model"),
            Item(keys: ["⌘", "↩"], text: "Run"),
        ]),
        Group(title: "Project picker", symbol: "magnifyingglass", items: [
            Item(keys: ["↑", "↓"], text: "Move through the list"),
            Item(keys: ["↩"], text: "Open"),
            Item(keys: ["esc"], text: "Close"),
        ]),
        Group(title: "App", symbol: "macwindow", items: [
            Item(keys: ["⌘", "Q"], text: "Quit (warns if sessions are open)"),
            Item(keys: ["⌘", "H"], text: "Hide Hypercoder"),
            Item(keys: ["⌘", "M"], text: "Minimize the window"),
        ]),
    ]
}

/// A key drawn like in macOS menus.
struct KeyCap: View {
    let label: String
    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .medium, design: label.count > 2 ? .default : .rounded))
            .padding(.horizontal, label.count > 1 ? 6 : 0)
            .frame(minWidth: 22, minHeight: 22)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
                    .shadow(color: .black.opacity(0.25), radius: 0, x: 0, y: 1)
            )
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color.primary.opacity(0.14), lineWidth: 0.5))
    }
}

struct ShortcutsView: View {
    var body: some View {
        ScrollView { ShortcutsContent() }
            .frame(minWidth: 720, idealWidth: 760, minHeight: 520, idealHeight: 600)
            .background(SolidWindow())
            .background(PanelBackground())
    }
}

struct ShortcutsContent: View {
    private let columns = [GridItem(.flexible(), spacing: 28, alignment: .top), GridItem(.flexible(), spacing: 28, alignment: .top)]

    var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text("Keyboard Shortcuts").font(.system(size: 20, weight: .semibold))
                Text("Inside the terminal, Claude Code's own shortcuts work too (⌃V for images, ⇧⇥ for the mode, /commands…).")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .padding(.bottom, 14)
                LazyVGrid(columns: columns, alignment: .leading, spacing: 26) {
                    ForEach(ShortcutCatalog.groups) { g in
                        VStack(alignment: .leading, spacing: 0) {
                            Label(tr(g.title), systemImage: g.symbol)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.bottom, 8)
                            ForEach(Array(g.items.enumerated()), id: \.element.id) { i, item in
                                HStack(spacing: 12) {
                                    Text(tr(item.text)).font(.system(size: 13))
                                    Spacer(minLength: 8)
                                    HStack(spacing: 3) { ForEach(item.keys, id: \.self) { KeyCap(label: $0) } }
                                }
                                .padding(.vertical, 6)
                                if i < g.items.count - 1 { Divider().opacity(0.5) }
                            }
                        }
                    }
                }
            }
            .padding(28)
    }
}

/// Help menu item that opens the shortcuts window.
struct ShortcutsMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Keyboard Shortcuts") { openWindow(id: "atajos") }
            .keyboardShortcut("/")
    }
}
