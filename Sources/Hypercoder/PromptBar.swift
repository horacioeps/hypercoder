import SwiftUI

// The bar under the prompt, in the chat and in the terminal: what you do most while writing, each with its shortcut.
// The same actions are in the «Prompt» menu, so their shortcuts work wherever the keyboard is.

/// Texts you send often. One that ends in «…» is left written for you to finish; the rest are sent at once.
enum Phrases {
    static var usual: [String] {
        [tr("Go on."), tr("Tell me in a few lines what is done and what is left."), tr("Check what you just did and correct any mistake."), tr("Before changing anything, tell me how you would do this: …")]
    }
    /// One per line.
    static func read(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    /// What to write, and whether it is sent.
    static func parse(_ phrase: String) -> (text: String, sends: Bool) {
        for end in ["…", "..."] where phrase.hasSuffix(end) {
            let t = phrase.dropLast(end.count).trimmingCharacters(in: .whitespaces)
            return (t.isEmpty ? "" : t + " ", false)
        }
        return (phrase, true)
    }
}

enum PromptAction: Equatable {
    case dictate, attach, stop, mode, compact, model, suggest, consensus, answerStart, answerEnd
    case phrase(Int)
}

/// What the chat has to do with its own text box, which only it can reach.
enum ChatAsk: Equatable { case dictate, attach, suggest, write(String) }

/// Claude's own dictation, which records and sends with a tap of the space bar.
enum ClaudeVoice {
    static func startsWithATap(_ settings: Data) -> Bool {
        guard let o = try? JSONSerialization.jsonObject(with: settings) as? [String: Any], let v = o["voice"] as? [String: Any] else { return false }
        return v["enabled"] as? Bool == true && v["mode"] as? String == "tap"
    }
    static var isReady: Bool { (try? Data(contentsOf: Paths.home.appendingPathComponent(".claude/settings.json"))).map(startsWithATap) ?? false }
}

extension AppStore {
    /// The session the bar acts on: the one on screen, if it is running.
    var promptSession: TerminalSession? {
        guard FlowStore.shared.panel == nil, !showThreads, manualAt == nil, let id = visibleSession, let t = terminals[id], t.running, t.remote?.isCloud != true else { return nil }
        return t
    }
    func showsChat(_ t: TerminalSession) -> Bool { chatMode && !t.unidentified && t.remote == nil }

    func perform(_ a: PromptAction) {
        guard let t = promptSession else { NSSound.beep(); return }
        let id = t.sessionId, chat = showsChat(t)
        switch a {
        case .stop: interrupt(id)
        case .mode: t.view.send(txt: "\u{1b}[Z")
        case .compact, .model:
            // It would be added to what you have half written.
            guard chat || !t.draft.hasDraft else { say(tr("Send or delete your text first")); return }
            send(a == .compact ? "/compact" : "/model", to: id)
        case .attach:
            if chat { chatAsk = .attach; return }
            let p = NSOpenPanel()
            p.allowsMultipleSelection = true
            p.canChooseDirectories = t.remote == nil
            if p.runModal() == .OK { t.view.give(p.urls) }
            t.view.window?.makeFirstResponder(t.view)
        case .dictate:
            if chat { chatAsk = .dictate; return }
            t.view.window?.makeFirstResponder(t.view)
            if t.kind == .claude, t.remote == nil, !t.draft.hasDraft, ClaudeVoice.isReady {
                t.view.send(txt: " ")
                t.clearDraft() // that space isn't text: the next one stops it
            } else { Self.startDictation() }
        case .suggest where t.kind == .local: say(tr("Not with a local model: it would send the conversation to Claude"))
        case .suggest:
            if chat { chatAsk = .suggest; return }
            Suggestions.shared.start(t, written: t.draft.hasDraft ? t.boxText + (t.draft.endsInSpace ? " " : "") : "")
        case .consensus:
            guard t.remote == nil else { say(tr("Only in sessions on this Mac")); return }
            Consensus.shared.toggle(id)
        case .answerStart, .answerEnd: goToAnswer(up: a == .answerStart, in: t)
        case .phrase(let i):
            guard phrases.indices.contains(i) else { return }
            let p = Phrases.parse(phrases[i])
            if p.sends { send(p.text, to: id) } else if chat { chatAsk = .write(p.text) } else {
                t.view.window?.makeFirstResponder(t.view)
                t.view.send(txt: p.text)
            }
        }
    }

    /// The Mac's dictation, as in the Edit menu. It writes where the keyboard is.
    static func startDictation() {
        if DebugSnapshot.isOn { LinkTarget.intercept?(.file("dictation")); return }
        NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil)
    }

    /// A line in the bar, for a moment.
    func say(_ text: String) {
        promptNote = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { MainActor.assumeIsolated { if AppStore.shared.promptNote == text { AppStore.shared.promptNote = nil } } }
    }
}

struct PromptBar: View {
    @Environment(AppStore.self) private var store
    let session: TerminalSession

    var body: some View {
        let chat = store.showsChat(session)
        ViewThatFits(in: .horizontal) {
            row(chat, names: true, keys: true)
            row(chat, names: false, keys: true)
            row(chat, names: false, keys: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ chat: Bool, names: Bool, keys: Bool) -> some View {
        HStack(spacing: sp(6)) {
            button(.dictate, "Dictate", "mic", "⌃⌘V", names, keys, topic: "dictate",
                   help: tr("Write by speaking. Press it again to finish."))
            button(.attach, "Attach", "paperclip", "⇧⌘A", names, keys, topic: "attach", help: tr("Attach images or files"))
            Menu {
                ForEach(Array(store.phrases.enumerated()), id: \.offset) { i, p in Button { store.perform(.phrase(i)) } label: { Text(verbatim: p) } }
                Divider()
                Button("Edit the phrases in Settings…") { PromptBar.openSettings() }
            } label: { face("Phrases", "text.quote", "⌥⌘1…9", names, keys) }
                .menuStyle(.button).buttonStyle(PromptButtonStyle()).menuIndicator(.hidden).fixedSize()
                .help("Texts you send often").explains("phrases")
            // It asks Claude, and what is said to a local model stays on its server.
            if session.kind != .local { button(.suggest, "Suggest", "sparkles", "⌥⌘G", names, keys, topic: "suggest", help: tr("Four ways to go on with what you are writing")) }
            if session.remote == nil {
                button(.consensus, "Consensus", "person.3", "⌥⌘E", names, keys, topic: "consensus", on: Consensus.shared.isOn(session.sessionId),
                       help: tr("While it is on, several agents answer each message and you see where they agree and differ"))
                    .contextMenu {
                        Text("Who answers (two at least)")
                        ForEach([AgentKind.claude, .codex, .cursor], id: \.self) { a in
                            Toggle(isOn: Binding(get: { Consensus.shared.chosen.contains(a) }, set: { _ in Consensus.shared.choose(a) })) { Text(verbatim: a.short) }
                        }
                    }
            }
            button(.answerStart, "Answer Start", "arrow.up.to.line", "⌘↑", names, keys, topic: "answer-start", help: tr("Goes to the start of the last answer; again, to the one before. ⌘↓ comes back to the end."))
            // In the chat there is nowhere to see which mode it is in.
            if !chat, session.kind != .local { button(.mode, "Mode", "arrow.triangle.2.circlepath", "⇧⇥", names, keys, topic: "agent-mode", help: tr("Next permission mode of the agent: ask, accept edits, plan…")) }
            button(.model, "Model", "cpu", "/model", names, keys, topic: "agent-mode", help: tr("Choose the model")) 
            button(.compact, "Compact", "arrow.down.right.and.arrow.up.left", "/compact", names, keys, topic: "context", help: tr("Summarizes the conversation to free its context"))
            Spacer(minLength: 0)
            if let n = store.promptNote { Text(verbatim: n).font(.system(size: fs(11))).foregroundStyle(.orange).fixedSize() }
            if store.state(of: session.sessionId) == .working {
                button(.stop, "Stop", "stop.fill", "esc", names, keys, topic: "chat", help: tr("Stops what the agent is doing"))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func button(_ a: PromptAction, _ name: LocalizedStringKey, _ icon: String, _ key: String, _ names: Bool, _ keys: Bool, topic: String, on: Bool = false, help: String) -> some View {
        Button { store.perform(a) } label: { face(name, icon, key, names, keys) }
            .buttonStyle(PromptButtonStyle(on: on)).accessibilityAddTraits(on ? .isSelected : [])
            .help(Text(verbatim: help + " (\(key))")).explains(topic)
            .accessibilityLabel(Text(name))
    }

    private func face(_ name: LocalizedStringKey, _ icon: String, _ key: String, _ names: Bool, _ keys: Bool) -> some View {
        HStack(spacing: sp(4)) {
            Image(systemName: icon).font(.system(size: fs(11)))
            if names { Text(name).font(.system(size: fs(11.5))) }
            // Always shown, unlike the other hints: that is what the bar is for.
            // Not a command: it says the same as the name.
            if keys, !names || !key.hasPrefix("/") { Text(verbatim: key).font(.system(size: fs(10), weight: .medium, design: .rounded)).foregroundStyle(.secondary) }
        }
        .lineLimit(1).fixedSize()
    }

    static func openSettings() {
        if let m = NSApp.mainMenu?.items.first?.submenu, let i = m.items.firstIndex(where: { $0.keyEquivalent == "," }) { m.performActionForItem(at: i) }
    }
}

private struct PromptButtonStyle: ButtonStyle {
    var on = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, on: on) }
    private struct Face: View {
        let configuration: Configuration
        let on: Bool
        @State private var hover = false
        var body: some View {
            configuration.label
                .padding(.horizontal, sp(7)).padding(.vertical, sp(3))
                .background(RoundedRectangle(cornerRadius: rad(6)).fill(on ? Color.accentColor.opacity(hover ? 0.4 : 0.3) : Color.primary.opacity(configuration.isPressed ? 0.16 : hover ? 0.10 : 0.05)))
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

/// The same, in the menu bar.
struct PromptMenu: Commands {
    var body: some Commands {
        CommandMenu("Prompt") { PromptMenuItems().environment(AppStore.shared) }
    }
}
private struct PromptMenuItems: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Button("Dictate") { store.perform(.dictate) }.keyboardShortcut("v", modifiers: [.control, .command])
        Button("Attach Files…") { store.perform(.attach) }.keyboardShortcut("a", modifiers: [.shift, .command])
        Button("Suggest How to Go On") { store.perform(.suggest) }.keyboardShortcut("g", modifiers: [.option, .command])
        Button("Turn Consensus On or Off") { store.perform(.consensus) }.keyboardShortcut("e", modifiers: [.option, .command])
        Divider()
        // Their keys are taken in App.swift, so they still move through a text you are writing.
        Button("Go to the Start of the Answer   ⌘↑") { store.perform(.answerStart) }
        Button("Go to the End   ⌘↓") { store.perform(.answerEnd) }
        Divider()
        ForEach(Array(store.phrases.prefix(9).enumerated()), id: \.offset) { i, p in
            Button { store.perform(.phrase(i)) } label: { Text(verbatim: String(p.prefix(60))) }
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [.option, .command])
        }
        Divider()
        Button("Model") { store.perform(.model) }
        Button("Compact") { store.perform(.compact) }
    }
}
