import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Button to switch between the chat view and the terminal (⌘T).
struct ModeSwitch: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        HStack(spacing: sp(6)) { picker; Hint("⌘T") }
    }
    private var picker: some View {
        Picker("", selection: Binding(get: { store.chatMode }, set: { store.setChatMode($0) })) {
            Text("Chat").tag(true)
            Text("Terminal").tag(false)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .controlSize(.small)
        .help("Switch between chat and terminal (⌘T)").explains("chat-terminal")
    }
}

/// The conversation takes all the room between the panels, like the terminal.
@MainActor enum ChatLayout {
    /// Side margin of the text.
    static let margin: CGFloat = 38
    /// Part of the margin where your messages' band and its «❯» go, so all the text starts at the same place.
    static let gutter: CGFloat = 26
    /// nil = everything (Settings: maximum width).
    static var maxWidth: CGFloat? {
        let w = AppStore.shared.terminalMaxWidth
        return w > 0 ? CGFloat(w) : nil
    }
}

/// The open session as a chat, styled like the Claude Code panel in Cursor.
/// Claude keeps running in its terminal behind it: what you write here is typed there.
struct ChatPane: View {
    @Environment(AppStore.self) private var store
    let session: TerminalSession
    let project: Project
    @State private var draft = ""
    @State private var images: [URL] = []
    /// Answer ⌘↑ has gone to.
    @State private var jumped: Int?
    @FocusState private var focused: Bool

    var body: some View {
        let id = session.sessionId
        let msgs = store.conversations[id] ?? []
        let working = store.state(of: id) == .working
        let lastAnswer = msgs.last { $0.finished != nil }.flatMap { a in msgs.contains { $0.id > a.id && $0.kind == .user } ? nil : a.id }
        VStack(spacing: sp(0)) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Reading.size(store.chatLikeTerminal) * 1.1) {
                        if msgs.isEmpty {
                            Text("Type below to start.").foregroundStyle(.tertiary)
                                .font(.system(size: fc(13)))
                                .padding(.top, sp(40))
                        }
                        ForEach(msgs) { m in
                            PreviewItemView(item: m, onFork: session.kind == .claude ? { u in store.fork(id, in: project.path, atUserUuid: u) } : nil,
                                            showsTime: !(working && m.id == lastAnswer)).id(m.id)
                        }
                        Color.clear.frame(height: 4).id("fin")
                    }
                    .frame(maxWidth: ChatLayout.maxWidth ?? .infinity, alignment: .leading)
                    .padding(.horizontal, ChatLayout.margin).padding(.top, sp(24)).padding(.bottom, sp(12))
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: msgs.last?.id) { old, _ in
                    jumped = nil
                    if old == nil { toEnd(proxy) } else {
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("fin", anchor: .bottom) }
                    }
                }
                .onAppear { toEnd(proxy) }
                .onChange(of: store.chatJump) { _, j in
                    guard let j else { return }
                    store.chatJump = nil
                    jump(j.up, msgs, proxy)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if Suggestions.shared.session == id { SuggestCard().padding(.horizontal, ChatLayout.margin - ChatLayout.gutter).padding(.bottom, sp(2)) }
                ConsensusCard(id: id).padding(.horizontal, ChatLayout.margin - ChatLayout.gutter).padding(.bottom, sp(2))
            }

            VStack(spacing: sp(8)) {
                if let prompt = store.prompts[id] {
                    PromptCard(prompt: prompt,
                               answer: { store.answer(id, option: $0) },
                               showTerminal: { store.setChatMode(false) })
                }
                if working {
                    HStack(spacing: sp(8)) {
                        ProgressView().controlSize(.small)
                        Text("Claude is working…").font(.system(size: fc(12))).foregroundStyle(.secondary)
                        Spacer()
                        Button("Stop (Esc)") { store.interrupt(id) }
                            .buttonStyle(.borderless).font(.system(size: fc(12)))
                    }
                    .padding(.horizontal, sp(6))
                }
                OutboxCard(session: session, draft: $draft, images: $images)
                composer(id: id, working: working)
                if store.showPromptBar { PromptBar(session: session).padding(.horizontal, sp(2)) }
            }
            // As wide as the band of your messages.
            .frame(maxWidth: ChatLayout.maxWidth.map { $0 + ChatLayout.gutter * 2 } ?? .infinity)
            .padding(.horizontal, ChatLayout.margin - ChatLayout.gutter).padding(.bottom, sp(store.showPromptBar ? 9 : 16)).padding(.top, sp(6))
            .onChange(of: store.chatAsk) { _, ask in
                guard let ask else { return }
                store.chatAsk = nil
                focused = true
                switch ask {
                case .attach: attachFiles()
                case .write(let t): draft += Suggest.gap(draft, t) + t
                case .suggest: Suggestions.shared.start(session, written: draft)
                // Once the box has the keyboard.
                case .dictate: DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { AppStore.startDictation() }
                }
            }
            .frame(maxWidth: .infinity)
        }
        // The same card as the terminal, so switching between both views doesn't move anything.
        .background(readingSurface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .padding(TerminalHost.Frame.outer)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.likeTerminal, store.chatLikeTerminal)
        .opensLinks(from: session.cwd)
    }

    /// The list guesses the height of what it hasn't drawn yet and stops short of the end: once drawn, go again.
    private func toEnd(_ proxy: ScrollViewProxy) {
        proxy.scrollTo("fin", anchor: .bottom)
        for delay in [0.1, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { proxy.scrollTo("fin", anchor: .bottom) }
        }
    }

    private func jump(_ up: Bool, _ msgs: [PreviewMessage], _ proxy: ScrollViewProxy) {
        guard up else { jumped = nil; toEnd(proxy); return }
        let all = AnswerStart.answers(msgs).map(\.id)
        guard let to = all.last(where: { id in jumped.map { id < $0 } ?? true }) ?? all.first else { return }
        jumped = to
        proxy.scrollTo(to, anchor: .top)
        for delay in [0.1, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { if jumped == to { proxy.scrollTo(to, anchor: .top) } }
        }
    }

    private func composer(id: String, working: Bool) -> some View {
        VStack(alignment: .leading, spacing: sp(6)) {
            if !images.isEmpty { ChatImages(images: $images) }
            TextField("Message Claude…  (Return sends · ⇧Return new line · ⌘V pastes images)", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(store.chatLikeTerminal ? .system(size: Reading.size(true), design: .monospaced) : .system(size: fc(13.5)))
                .lineLimit(1...10)
                .focused($focused)
                .onKeyPress(.return, phases: .down) { press in
                    if press.modifiers.contains(.shift) || press.modifiers.contains(.option) {
                        draft += "\n"
                    } else {
                        submit(id)
                    }
                    return .handled
                }
                .onKeyPress(.escape) {
                    if working { store.interrupt(id); return .handled }
                    return .ignored
                }
                .background(PasteCatcher(active: focused, focus: {
                    focused = false
                    DispatchQueue.main.async { focused = true }
                }) {
                    let files = ChatClip.files(HCTerminalView.board)
                    add(files)
                    if !files.isEmpty { focused = true }
                    return !files.isEmpty
                })
            HStack {
                if !store.showPromptBar {
                    Button { attachFiles() } label: { Image(systemName: "paperclip") }
                        .buttonStyle(.borderless).help("Attach files (their path is sent)").explains("attach")
                }
                Spacer()
                Button { submit(id) } label: {
                    Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(draft.isEmpty && images.isEmpty ? Color.secondary.opacity(0.3) : Color.accentColor))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(draft.isEmpty && images.isEmpty)
            }
        }
        .padding(.horizontal, sp(14)).padding(.vertical, sp(10))
        .background(RoundedRectangle(cornerRadius: rad(12), style: .continuous).fill(Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: rad(12)).stroke(Color.primary.opacity(focused ? 0.18 : 0.08)))
        .onDrop(of: [.fileURL, .image], isTargeted: nil) { providers in
            for p in providers {
                if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    _ = p.loadObject(ofClass: URL.self) { url, _ in
                        if let url { DispatchQueue.main.async { add([url]) } }
                    }
                } else { // an image dragged from a web page or another app
                    _ = p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                        if let f = data.flatMap(ChatClip.save(image:)) { DispatchQueue.main.async { add([f]) } }
                    }
                }
            }
            return true
        }
    }

    private func submit(_ id: String) {
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty else { return }
        if !Consensus.shared.takes(text, images: images, session: session, inTerminal: false) {
            store.send(text.isEmpty ? tr("Look at the image.") : text, images: images, to: id)
        }
        draft = ""
        images = []
    }

    /// Images are shown above the text; of any other file, its path is written.
    private func add(_ files: [URL]) {
        images += files.filter { ChatClip.isImage($0) && !images.contains($0) }
        let paths = files.filter { !ChatClip.isImage($0) }.map(\.path)
        if !paths.isEmpty { draft += (draft.isEmpty ? "" : " ") + paths.joined(separator: " ") }
    }

    private func attachFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }
}

/// Card with the question Claude asks in the terminal and one button per option.
struct PromptCard: View {
    let prompt: TerminalPrompt
    let answer: (String) -> Void
    let showTerminal: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: sp(8)) {
            HStack(spacing: sp(6)) {
                Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange)
                Text(prompt.question.isEmpty ? tr("Claude is asking:") : prompt.question)
                    .font(.system(size: fc(12.5), weight: .semibold))
                    .lineLimit(3)
                Spacer()
                Button("Show in terminal") { showTerminal() }.buttonStyle(.link).font(.system(size: fc(11.5)))
            }
            if !prompt.detail.isEmpty {
                Text(verbatim: prompt.detail).font(.system(size: fc(11.5))).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            ForEach(prompt.options, id: \.key) { o in
                Button { answer(o.key) } label: {
                    HStack {
                        Text("\(o.key).").foregroundStyle(.secondary)
                        Text(o.label).lineLimit(2)
                        Spacer()
                    }
                    .font(.system(size: fc(12.5)))
                    .padding(.horizontal, sp(10)).padding(.vertical, sp(6))
                    .background(RoundedRectangle(cornerRadius: rad(7)).fill(Color.primary.opacity(0.06)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(sp(12))
        .background(RoundedRectangle(cornerRadius: rad(10)).fill(Color.orange.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: rad(10)).stroke(Color.orange.opacity(0.35)))
    }
}
