import PhotosUI
import SwiftUI

/// A session: its conversation, what it asks and the box to write to it.
struct ChatView: View {
    @Environment(MacLink.self) private var link
    let id: String
    @State private var problem: String?
    @State private var showsTerminal = false

    private var session: PhoneSession? { link.session(id) }
    private var chat: PhoneChat? { link.chat }
    /// A session on a server has no conversation on the Mac.
    private var onlyTerminal: Bool { session?.host != nil }

    var body: some View {
        VStack(spacing: 0) {
            if link.status != .connected { ConnectionRow().padding(.horizontal).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).background(.bar) }
            if showsTerminal || onlyTerminal { TerminalScreen(text: chat?.screen, session: session) } else { conversation }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
        .navigationTitle(session?.title ?? "").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text(session?.title ?? "").font(.subheadline.bold()).lineLimit(1)
                    if let s = session {
                        HStack(spacing: 5) { StateDot(state: s.state); Text("\(s.projectName) · \(s.place)").lineLimit(1) }.font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if !onlyTerminal {
                ToolbarItem(placement: .primaryAction) {
                    Button { showsTerminal.toggle() } label: { Label(showsTerminal ? "Chat" : "Terminal", systemImage: showsTerminal ? "bubble.left" : "terminal") }
                }
            }
        }
        .onChange(of: showsTerminal, initial: true) { _, t in link.showsScreen = t }
        .alert("Hypercoder", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
    }

    private var conversation: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if chat == nil, link.status == .connected { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) }
                if chat != nil, link.messages.isEmpty { Text("Nothing said yet.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 60) }
                ForEach(link.messages) { MessageView(message: $0) }
                ForEach(Array((chat?.waiting ?? []).enumerated()), id: \.offset) { _, t in
                    MessageView(message: PhoneMessage(id: 0, kind: .user, text: t, unread: true))
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
    }

    private var foot: some View {
        VStack(spacing: 10) {
            if let p = chat?.prompt { PromptView(prompt: p, answer: { o in run { await link.answer(o, to: p, in: id) } }, showTerminal: { showsTerminal = true }) }
            if showsTerminal || onlyTerminal { KeyRow { k in run { await link.press(k, in: id) } } }
            if session?.state == .working, session?.readOnly == nil {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("\(session?.agentName ?? "") is working…").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Button("Stop") { run { await link.stop(id) } }.font(.footnote.bold())
                }
            }
            if let why = session?.readOnly { Text(why).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) } else {
                Composer(id: id, takesPhotos: !onlyTerminal) { if $0.hasPrefix("/") { showsTerminal = true } }
            }
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func run(_ what: @escaping () async -> PhoneReply) {
        Task { if let e = await what().error { problem = e } }
    }
}

struct Composer: View {
    @Environment(MacLink.self) private var link
    let id: String
    let takesPhotos: Bool
    let sent: (String) -> Void
    @State private var picked: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var sending = false
    @State private var problem: PhoneReply?

    private var draft: Binding<String> { Binding(get: { link.drafts[id] ?? "" }, set: { link.drafts[id] = $0.isEmpty ? nil : $0 }) }
    private var isEmpty: Bool { draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photo == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .topTrailing) {
                        Button { self.photo = nil; picked = nil } label: { Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6)) }
                            .padding(3).accessibilityLabel("Remove the photo")
                    }
            }
            HStack(alignment: .bottom, spacing: 10) {
                if takesPhotos {
                    PhotosPicker(selection: $picked, matching: .images) { Image(systemName: "photo").font(.title3).frame(width: 32, height: 34) }.accessibilityLabel("Add a photo")
                }
                TextField("Message", text: draft, axis: .vertical).lineLimit(1...8)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemBackground)))
                    .disabled(sending)
                Button { send() } label: {
                    if sending { ProgressView().frame(width: 34, height: 34) } else {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 32)).frame(width: 34, height: 34)
                    }
                }
                .disabled(isEmpty || sending || link.status != .connected)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityLabel("Send")
            }
        }
        .onChange(of: picked) { _, p in
            guard let p else { return }
            Task {
                guard let d = try? await p.loadTransferable(type: Data.self), let i = UIImage(data: d) else { problem = PhoneReply(n: 0, error: "The photo could not be read."); return }
                photo = Self.small(i)
            }
        }
        .alert("Not sent", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } }), presenting: problem) { p in
            if p.canForce == true { Button("Send anyway") { send(force: true) } }
            Button("OK", role: .cancel) {}
        } message: { Text($0.error ?? "") }
    }

    private func send(force: Bool = false) {
        let text = draft.wrappedValue, image = photo?.jpegData(compressionQuality: 0.85)
        sending = true
        Task {
            let r = await link.send(text, image: image, to: id, force: force)
            sending = false
            guard r.error == nil else { problem = r; return }
            // It may have got its real id meanwhile.
            if link.drafts[id] != nil { link.drafts[id] = nil } else if let now = link.selected { link.drafts[now] = nil }
            photo = nil; picked = nil
            sent(text)
        }
    }

    /// Enough to read a screenshot, and quick to send.
    private static func small(_ i: UIImage) -> UIImage {
        let most = max(i.size.width, i.size.height) * i.scale, k = min(1, 2000 / most)
        let size = CGSize(width: i.size.width * i.scale * k, height: i.size.height * i.scale * k), f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in i.draw(in: CGRect(origin: .zero, size: size)) }
    }
}

/// What the agent asks, with a button for each answer.
struct PromptView: View {
    let prompt: PhonePrompt
    let answer: (String) -> Void
    let showTerminal: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(prompt.question.isEmpty ? "It is asking:" : prompt.question).font(.subheadline.bold())
            if !prompt.detail.isEmpty { ScrollView { Text(prompt.detail).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 120).fixedSize(horizontal: false, vertical: true) }
            ForEach(prompt.options, id: \.key) { o in
                Button { answer(o.key) } label: { Text("\(o.key). \(o.label)").multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.bordered)
            }
            Button("See it in the terminal", action: showTerminal).font(.footnote)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.12)))
    }
}

/// The agent's terminal, as text.
struct TerminalScreen: View {
    let text: String?
    let session: PhoneSession?
    var body: some View {
        if let text {
            GeometryReader { g in
                ScrollView([.horizontal, .vertical]) {
                    Text(text).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).fixedSize().padding(10)
                        .frame(minWidth: g.size.width, minHeight: g.size.height, alignment: .bottomLeading)
                }
                .defaultScrollAnchor(.bottomLeading)
            }
        } else {
            ContentUnavailableView("The terminal is not open", systemImage: "terminal", description: Text("Write a message to open this session on your Mac."))
        }
    }
}

struct KeyRow: View {
    let press: (PhoneKey) -> Void
    private let keys: [(PhoneKey, String, String)] = [(.escape, "Esc", "Escape"), (.up, "↑", "Up"), (.down, "↓", "Down"), (.left, "←", "Left"), (.right, "→", "Right"), (.enter, "⏎", "Return"),
                                                     (.tab, "Tab", "Tab"), (.backtab, "⇧Tab", "Shift Tab"), (.space, "Space", "Space"), (.one, "1", "1"), (.two, "2", "2"), (.three, "3", "3"), (.four, "4", "4"), (.five, "5", "5")]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(keys, id: \.0) { k in Button(k.1) { press(k.0) }.buttonStyle(.bordered).font(.footnote.monospaced()).accessibilityLabel(k.2) }
            }
        }
    }
}
