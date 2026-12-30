import SwiftUI
import AppKit

/// Settings window (⌘,). Everything is saved in ~/Library/Preferences/com.horacio.hypercoder.plist.
struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var language = AppLanguage.saved
    @State private var languageChanged = false

    var body: some View {
        @Bindable var s = store
        Form {
            Section("Language") {
                Picker("Interface language", selection: $language) {
                    Text("Same as system").tag(AppLanguage.auto)
                    Text(verbatim: "Español").tag(AppLanguage.es)
                    Text(verbatim: "English").tag(AppLanguage.en)
                }
                .onChange(of: language) { _, l in AppLanguage.saved = l; languageChanged = true }
                if languageChanged {
                    HStack {
                        Text("The change applies when Hypercoder restarts.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Restart") { store.requestRestart() }
                    }
                }
            }
            Section("Help") {
                Toggle("Explain a button when the mouse rests on it", isOn: $s.explainsButtons)
                Picker("After", selection: $s.explainAfter) {
                    ForEach(Explainer.delays, id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                }
                .disabled(!store.explainsButtons)
            }
            Section("After a restart") {
                Toggle("Tell the sessions that were working to go on", isOn: Binding(get: { AutoContinue.shared.isOn }, set: { AutoContinue.shared.isOn = $0 }))
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("What they are told")
                        Spacer()
                        if AutoContinue.shared.ownText != nil { Button("Put back the usual one") { AutoContinue.shared.ownText = nil }.controlSize(.small) }
                    }
                    TextEditor(text: Binding(get: { AutoContinue.shared.ownText ?? ContinueRules.usual }, set: { AutoContinue.shared.ownText = $0 }))
                        .font(.system(size: 12)).frame(height: 72).scrollContentBackground(.hidden)
                        .padding(4).background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                }
                .disabled(!AutoContinue.shared.isOn)
                Text("Only the ones that were open here and stopped less than 24 hours ago. They carry a round arrow until you write in them. If you turn it off, they are only listed under “Left halfway”.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            PhoneSettings()
            Section("Memory") {
                Picker("Put idle sessions to sleep", selection: $s.sleepMinutes) {
                    Text("After 15 minutes").tag(15.0)
                    Text("After 30 minutes").tag(30.0)
                    Text("After 1 hour").tag(60.0)
                    Text("After 2 hours").tag(120.0)
                    Text("Never").tag(0.0)
                }
                Text("Closes the process of the sessions you aren't using to free memory; going back to one resumes it. Sessions that are working, waiting for you, hold unsent text or left something running stay awake.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Appearance") {
                LabeledContent("Text size") {
                    HStack {
                        Slider(value: Binding(get: { store.fontScale }, set: { v in
                            store.fontScale = (v * 10).rounded() / 10
                            store.zoom(0 * 0 + 99) // applies and saves without changing the value
                        }), in: AppStore.minScale...AppStore.maxScale, step: 0.1)
                        Text("\(Int((store.fontScale * 100).rounded())) %").monospacedDigit().frame(width: 44)
                    }
                }
                Picker("When opening a session, show", selection: Binding(get: { store.usualChatMode }, set: { store.setUsualChatMode($0) })) {
                    Text("Chat (like Cursor)").tag(true)
                    Text("Terminal").tag(false)
                }
                Picker("Projects", selection: $s.projectsInBar) {
                    Text("In the left panel").tag(false)
                    Text("In the top bar").tag(true)
                }
                Toggle("Show memory (project and sessions)", isOn: $s.showMemory)
                Toggle("Claude: show only the result, without the steps in between", isOn: $s.onlyResults)
                Text("This is Claude's focus view, inside the same window. Idle sessions reopen on their own; those working or halfway through something change the next time they open. In a session, /focus shows the steps again.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Wrap long names in the panels onto several lines", isOn: $s.wrapLines)
                Toggle("Color on the selected project; the others from white to grey (black to grey in dark mode)", isOn: $s.tintTabs)
            }
            Section("Style") {
                Picker("Preset", selection: Binding(get: { store.styleName }, set: { v in
                    if v == "Classic" { store.applyPreset(.classic) } else if v == "Apple" { store.applyPreset(.apple) }
                })) {
                    Text("Classic").tag("Classic")
                    Text("Apple").tag("Apple")
                    if store.styleName == "Custom" { Text("Custom").tag("Custom") }
                }
                ForEach(Array(StyleFlags.parts.enumerated()), id: \.offset) { _, p in
                    Toggle(isOn: Binding(get: { store.style[keyPath: p.key] },
                                         set: { var x = store.style; x[keyPath: p.key] = $0; store.style = x })) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr(p.name))
                            Text(tr(p.detail)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Terminal") {
                Picker("Theme", selection: $s.claudeTheme) {
                    Text("Automatic (same as system)").tag("auto")
                    Text("Dark").tag("dark")
                    Text("Light").tag("light")
                    Text("Dark, colorblind-friendly").tag("dark-daltonized")
                    Text("Light, colorblind-friendly").tag("light-daltonized")
                    Text("Dark, terminal colors").tag("dark-ansi")
                    Text("Light, terminal colors").tag("light-ansi")
                }
                LabeledContent("Font size") {
                    HStack {
                        Slider(value: $s.terminalFontSize, in: 10...20, step: 1)
                        Text("\(Int(store.terminalFontSize)) pt").monospacedDigit().frame(width: 44)
                    }
                }
                LabeledContent("Line spacing") {
                    HStack {
                        Slider(value: $s.terminalLineSpacing, in: 1.0...1.8, step: 0.02)
                        Text(String(format: "%.2f", store.terminalLineSpacing)).monospacedDigit().frame(width: 44)
                    }
                }
                Toggle("The chat uses the terminal’s font, size and line spacing", isOn: $s.chatLikeTerminal)
                LabeledContent("Maximum width of chat and terminal") {
                    HStack {
                        Slider(value: $s.terminalMaxWidth, in: 0...1600, step: 50)
                        Text(store.terminalMaxWidth == 0 ? tr("full") : "\(Int(store.terminalMaxWidth)) pt").monospacedDigit().frame(width: 70)
                    }
                }
                TextField("Path to claude (empty = the one in your terminal)", text: $s.claudePathOverride)
                TextField("Other machines over SSH for new sessions, separated by commas", text: $s.remoteHost)
                ForEach(store.remoteHosts, id: \.self) { h in
                    TextField(tr("Folder of this Mac where you mount \(h)"), text: Binding(get: { store.remoteDisks[h]?.folder ?? "" }, set: { store.remoteDisks[h, default: RemoteDisk()].folder = $0 }))
                    TextField(tr("Command that mounts \(h) (optional)"), text: Binding(get: { store.remoteDisks[h]?.command ?? "" }, set: { store.remoteDisks[h, default: RemoteDisk()].command = $0 }))
                }
                if !store.remoteHosts.isEmpty {
                    Toggle("New sessions there clone the project from its repository", isOn: $s.serverClones)
                    Toggle("Claude’s there take your rules, skills and memory, and what they learn comes back", isOn: $s.serverCopies)
                    Toggle(isOn: $s.serverTrusts) {
                        Text("Trust the folder of each session there, without asking")
                        Text("What is in that folder, such as a cloned repository, can run code as soon as the session opens. Codex also edits and runs commands in it without your approval.")
                    }
                    Text("With the folder (rclone, sshfs…), the folder button of a session opens its project on the other machine in the Finder. It must show your home folder there.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Prompt") {
                Toggle("Show the bar of buttons under the prompt", isOn: $s.showPromptBar)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Phrases, one per line")
                        Spacer()
                        if store.ownPhrases != nil { Button("Put back the usual ones") { store.ownPhrases = nil }.controlSize(.small) }
                    }
                    TextEditor(text: Binding(get: { store.ownPhrases ?? Phrases.usual.joined(separator: "\n") }, set: { store.ownPhrases = $0 }))
                        .font(.system(size: 12)).frame(height: 96).scrollContentBackground(.hidden)
                        .padding(4).background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                }
                LabeledContent("Suggestions (⌥⌘G)") { Button("Open what it has learned") { SuggestMemory.open() }.controlSize(.small) }
                Text("They are sent with ⌥⌘1 to ⌥⌘9, in this order. One that ends in “…” is only written, for you to finish it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Cursor") {
                Toggle("Use Cursor's recent projects in ⌘O", isOn: $s.useCursorRecents)
                Toggle("Set apart the sessions archived in Cursor", isOn: $s.useCursorArchive)
            }
            Section {
                @Bindable var faena = FaenaStore.shared
                TextField("Faena server (empty = not used)", text: $faena.server)
                TextField("File with the Faena token", text: $faena.tokenFile)
            } header: { Text(verbatim: "Faena") } footer: {
                Text("Links Claude sessions to tasks. The file has a line FAENA_TOKEN=…").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                @Bindable var notes = ProjectNotes.shared
                TextField("Folder of your vault (empty = the one open in Obsidian)", text: $notes.folder)
                Toggle("Mark in red the projects without a note, or with fewer than 2 open tasks in it", isOn: $notes.marks)
            } header: { Text(verbatim: "Obsidian") } footer: {
                Text(verbatim: ProjectNotes.shared.vault.map { tr("In use: \(($0 as NSString).abbreviatingWithTildeInPath)") } ?? tr("No vault found.")).font(.caption).foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Text("Settings file").foregroundStyle(.secondary)
                    Spacer()
                    Button("Show in Finder") {
                        let url = FileManager.default.homeDirectoryForCurrentUser
                            .appendingPathComponent("Library/Preferences/com.horacio.hypercoder.plist")
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
            } footer: {
                Text("~/Library/Preferences/com.horacio.hypercoder.plist · Quit Hypercoder before editing it by hand.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        // Never taller than the screen: the rest is reached by scrolling.
        .frame(width: 540, height: min(820, (NSScreen.main?.visibleFrame.height ?? 800) * 0.8))
        .background(SolidWindow())
        .background(PanelBackground())
    }
}
