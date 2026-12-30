import SwiftUI

// Going on with a conversation in another agent (from Claude to Codex, say). Their files aren't compatible, so the
// new session starts with a message that sums up the old one and says where the whole conversation is.

enum HandOver {
    /// First message of the new session. It asks for no work yet: you see first whether it understood.
    static func text(title: String, from kind: AgentKind, messages: [PreviewMessage], file: URL) -> String {
        func cut(_ s: String, _ n: Int) -> String { s.count > n ? s.prefix(n) + "…" : s }
        let asked = messages.filter { $0.kind == .user }.suffix(8).map { "- " + cut($0.text.replacingOccurrences(of: "\n", with: " "), 500) }
        let last = messages.last { $0.kind == .assistant }?.text ?? ""
        // The first line is also the name the session gets in the lists.
        var parts = [tr("\(title) (continued from \(kind.label))"),
                     tr("I was doing this work with \(kind.label), in this same folder, and I go on with you.")]
        if !asked.isEmpty { parts.append(tr("The last things I asked for:") + "\n" + asked.joined(separator: "\n")) }
        // The end of a long answer is where it says what is left.
        if !last.isEmpty { parts.append(tr("Last answer:") + "\n" + (last.count > 4000 ? "…" + last.suffix(4000) : last)) }
        // Cursor keeps its conversations in a database, which can't be read as text.
        if file.pathExtension == "jsonl" { parts.append(tr("The whole conversation is in this file, one JSON object per line, in case you need a detail (search in it, it can be very long):") + "\n" + file.path) }
        parts.append(tr("Look at what you need to know where the work is. Then tell me in a few lines what is done and what is left, and wait for me: don't change anything yet."))
        return parts.joined(separator: "\n\n")
    }
}

extension AppStore {
    /// What a conversation of this Mac says, whichever agent wrote it.
    func messages(of kind: AgentKind, file: URL) -> [PreviewMessage] {
        scanner.queue.sync {
            switch kind {
            case .claude: return scanner.preview(file: file)
            case .codex: return CodexSessions.preview(file: file)
            case .cursor: return CursorCLISessions.preview(db: file)
            case .local: return [] // on its server
            }
        }
    }

    /// False, and says so, if that agent isn't on this Mac.
    func isInstalled(_ kind: AgentKind) -> Bool {
        if kind == .claude || AgentProgram.command(kind, id: nil, env: ShellEnv.get().env) != nil { return true }
        let a = NSAlert()
        a.messageText = tr("\(kind.label) was not found")
        a.informativeText = tr("Install it and sign in from a terminal with “\(kind.resumeCommand(id: "").program)”. Then try again.")
        a.runModal()
        return false
    }

    /// A new session of another agent, in the same folder, that knows what this one was doing. This one stays as it is.
    func continueWith(_ kind: AgentKind, _ s: ScannedSession) {
        guard isInstalled(kind) else { return }
        let from = s.kind ?? .claude, name = title(of: s), project = projectPath(of: s)
        let text = HandOver.text(title: name, from: from, messages: messages(of: from, file: s.file), file: s.file)
        FlowStore.shared.panel = nil
        launch(id: UUID().uuidString.lowercased(), project: project, cwd: s.cwd, resume: false, kind: kind, opening: ["--", text])
        select(project: project, via: "continue-with")
    }
}

/// «Continue With…», in the right-click menu of a session.
struct ContinueWithItems: View {
    @Environment(AppStore.self) private var store
    let id: String
    var body: some View {
        if store.remotes[id] == nil, let s = store.scannedSession(id) {
            Menu("Continue With…") {
                ForEach([AgentKind.claude, .codex, .cursor].filter { $0 != s.kind ?? .claude }, id: \.self) { k in
                    Button { store.continueWith(k, s) } label: { Text(verbatim: k.label) }
                }
            }
            .disabled(store.state(of: id) == .working)
        }
    }
}
