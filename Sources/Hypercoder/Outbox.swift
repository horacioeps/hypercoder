import SwiftUI

// What you send while the agent is still starting waits here: typed before its box appears, it would be lost.
// Also while it asks something with a menu: Return would choose an option.

@MainActor @Observable
final class Outbox {
    static let shared = Outbox()
    struct Letter: Identifiable { let id = UUID(); let session: TerminalSession; let text: String; var images: [URL] = [] }
    private(set) var letters: [Letter] = []
    @ObservationIgnored private var watching = false

    /// True if it keeps it for later.
    func takes(_ text: String, images: [URL] = [], for t: TerminalSession) -> Bool {
        // Behind what was already waiting, to keep the order.
        guard waiting(t) || !isReady(t) || t.menuPrompt != nil else { return false }
        letters.append(Letter(session: t, text: text, images: images))
        watch()
        return true
    }
    func waiting(_ t: TerminalSession) -> Bool { letters.contains { $0.session === t } }
    func of(_ t: TerminalSession) -> [Letter] { letters.filter { $0.session === t } }
    func remove(_ l: Letter) { letters.removeAll { $0.id == l.id } }

    /// Once ready, it stays so: later the agents keep what is written while they work.
    func isReady(_ t: TerminalSession) -> Bool {
        if t.opened { return true }
        let published = AppStore.shared.live.first { $0.pid == t.pid }
        t.opened = OutboxRules.ready(box: t.hasBox, asking: TerminalPrompt.detect(in: t.view.getTerminal()) != nil,
                                     publishes: t.kind == .claude && t.remote == nil, published: published.map { $0.status })
        return t.opened
    }

    private func watch() {
        guard !watching else { return }
        watching = true
        Task {
            while !letters.isEmpty {
                try? await Task.sleep(for: .milliseconds(300))
                var seen = Set<ObjectIdentifier>()
                for l in letters where seen.insert(ObjectIdentifier(l.session)).inserted && l.session.running && isReady(l.session) && l.session.menuPrompt == nil {
                    remove(l)
                    AppStore.shared.send(now: l.text, images: l.images, to: l.session)
                }
                // Time for the one before to be written and sent.
                try? await Task.sleep(for: .milliseconds(700))
            }
            watching = false
        }
    }
}

enum OutboxRules {
    /// Claude shows its box a moment before it listens; it is listening when it publishes its state.
    static func ready(box: Bool, asking: Bool, publishes: Bool, published: String?) -> Bool {
        box && !asking && (!publishes || published == "idle" || published == "busy")
    }
}

/// Over the box of the chat: what is waiting for the agent to start.
struct OutboxCard: View {
    let session: TerminalSession
    @Binding var draft: String
    @Binding var images: [URL]
    var body: some View {
        ForEach(Outbox.shared.of(session)) { l in
            HStack(alignment: .top, spacing: sp(8)) {
                if session.running { ProgressView().controlSize(.small) } else { Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange) }
                VStack(alignment: .leading, spacing: sp(2)) {
                    Text(verbatim: l.text).lineLimit(3)
                    Group {
                        if session.running, session.menuPrompt != nil { Text("\(session.kind.short) is asking something: this is sent once you answer.") }
                        else if session.running { Text("\(session.kind.short) is starting: this is sent as soon as it is ready.") } else { Text("The session closed before this could be sent.") }
                    }
                    .font(.system(size: fc(11))).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button("Edit") {
                    Outbox.shared.remove(l)
                    draft = draft.isEmpty ? l.text : l.text + "\n" + draft
                    images = l.images + images
                }
                .buttonStyle(.borderless).help("Takes it back to the box, without sending it")
            }
            .font(.system(size: fc(12.5)))
            .padding(.horizontal, sp(12)).padding(.vertical, sp(8))
            .background(RoundedRectangle(cornerRadius: rad(10)).fill(Color.accentColor.opacity(0.08)))
        }
    }
}
