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
        .help("Cambiar entre chat y terminal (⌘T)")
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
    @State private var images = 0
    @FocusState private var focused: Bool

    var body: some View {
        let id = session.sessionId
        let msgs = store.conversations[id] ?? []
        let working = store.state(of: id) == .working
        let lastAnswer = msgs.last { $0.finished != nil }.flatMap { a in msgs.contains { $0.id > a.id && $0.kind == .user } ? nil : a.id }
        VStack(spacing: sp(0)) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: fc(13) * 1.1) {
                        if msgs.isEmpty {
                            Text("Escribe abajo para empezar.").foregroundStyle(.tertiary)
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
                    if old == nil { toEnd(proxy) } else {
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("fin", anchor: .bottom) }
                    }
                }
                .onAppear { toEnd(proxy) }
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
                        Text("Claude está trabajando…").font(.system(size: fc(12))).foregroundStyle(.secondary)
                        Spacer()
                        Button("Detener (Esc)") { store.interrupt(id) }
                            .buttonStyle(.borderless).font(.system(size: fc(12)))
                    }
                    .padding(.horizontal, sp(6))
                }
                composer(id: id, working: working)
            }
            // As wide as the band of your messages.
            .frame(maxWidth: ChatLayout.maxWidth.map { $0 + ChatLayout.gutter * 2 } ?? .infinity)
            .padding(.horizontal, ChatLayout.margin - ChatLayout.gutter).padding(.bottom, sp(16)).padding(.top, sp(6))
            .frame(maxWidth: .infinity)
        }
        // The same card as the terminal, so switching between both views doesn't move anything.
        .background(readingSurface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .padding(TerminalHost.Frame.outer)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { focused = true }
        .opensLinks(from: session.cwd)
    }

    /// The list guesses the height of what it hasn't drawn yet and stops short of the end: once drawn, go again.
    private func toEnd(_ proxy: ScrollViewProxy) {
        proxy.scrollTo("fin", anchor: .bottom)
        for delay in [0.1, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { proxy.scrollTo("fin", anchor: .bottom) }
        }
    }

    private func composer(id: String, working: Bool) -> some View {
        VStack(alignment: .leading, spacing: sp(6)) {
            if images > 0 {
                Label(images == 1 ? tr("1 imagen adjunta") : tr("\(images) imágenes adjuntas"), systemImage: "photo")
                    .font(.system(size: fc(11.5))).foregroundStyle(.secondary)
            }
            TextField("Escribe a Claude…  (Intro envía · ⇧Intro nueva línea · ⌘V pega imágenes)", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: fc(13.5)))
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
                .onPasteCommand(of: [.png, .tiff, .image]) { _ in
                    store.pasteImage(into: id)
                    images += 1
                }
            HStack {
                Button { attachFiles() } label: { Image(systemName: "paperclip") }
                    .buttonStyle(.borderless).help("Adjuntar archivos (se envía su ruta)")
                Spacer()
                Button { submit(id) } label: {
                    Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(draft.isEmpty && images == 0 ? Color.secondary.opacity(0.3) : Color.accentColor))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(draft.isEmpty && images == 0)
            }
        }
        .padding(.horizontal, sp(14)).padding(.vertical, sp(10))
        .background(RoundedRectangle(cornerRadius: rad(12), style: .continuous).fill(Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: rad(12)).stroke(Color.primary.opacity(focused ? 0.18 : 0.08)))
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { draft += (draft.isEmpty ? "" : " ") + url.path } }
                }
            }
            return true
        }
    }

    private func submit(_ id: String) {
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || images > 0 else { return }
        store.send(text.isEmpty ? tr("Mira la imagen.") : text, to: id)
        draft = ""
        images = 0
    }

    private func attachFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK else { return }
        draft += (draft.isEmpty ? "" : " ") + panel.urls.map(\.path).joined(separator: " ")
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
                Text(prompt.question.isEmpty ? tr("Claude te pregunta:") : prompt.question)
                    .font(.system(size: fc(12.5), weight: .semibold))
                    .lineLimit(3)
                Spacer()
                Button("Ver en terminal") { showTerminal() }.buttonStyle(.link).font(.system(size: fc(11.5)))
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
