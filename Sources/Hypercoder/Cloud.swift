import AppKit
import SwiftUI

/// Where a project's new sessions run.
enum RunPlace: Hashable {
    case mac, ssh(String), cloud

    /// How it is saved: «mac», «cloud», «ssh:machine». Plain «ssh», from before there could be several, is the first one.
    init?(rawValue: String) {
        switch rawValue {
        case "mac": self = .mac
        case "cloud": self = .cloud
        case "ssh": self = .ssh("")
        default:
            guard rawValue.hasPrefix("ssh:") else { return nil }
            self = .ssh(String(rawValue.dropFirst(4)))
        }
    }

    var rawValue: String {
        switch self {
        case .mac: return "mac"
        case .cloud: return "cloud"
        case .ssh(let host): return "ssh:" + host
        }
    }

    /// As sessions keep it: nil = this Mac, empty = the cloud.
    var host: String? {
        switch self {
        case .mac: return nil
        case .cloud: return ""
        case .ssh(let host): return host
        }
    }

    var name: String {
        switch self {
        case .mac: return tr("This Mac")
        case .cloud: return tr("Cloud")
        case .ssh(let host): return host
        }
    }

    var icon: String {
        switch self {
        case .mac: return "plus"
        case .ssh: return "server.rack"
        case .cloud: return "cloud"
        }
    }
}

/// A program to run in a session's terminal instead of the usual one.
struct TerminalCommand {
    let path: String
    let args: [String]
    /// Starts a local conversation whose id isn't known yet.
    var opensSession = false
}

/// Sessions on Claude's or Cursor's own cloud. Their programs can start one, but not show it here:
/// it is followed on the web, and Claude's also take messages and can be brought to this Mac.
enum Cloud {
    static func supports(_ k: AgentKind) -> Bool { k != .codex }

    /// Starts a session with a task; run in a terminal because Claude may ask before uploading a repository.
    /// `session`: a Cursor conversation to carry on there.
    static func create(_ kind: AgentKind, task: String, session: String? = nil, claude: String) -> TerminalCommand {
        if kind == .claude { return TerminalCommand(path: claude, args: ["--cloud=" + task]) }
        // Without a model Cursor may pick one its cloud rejects: the last one used there.
        let script = """
        m=$(cursor-agent cloud list --format json -n 20 2>/dev/null | grep -o '"modelName":"[^"]*"' | cut -d'"' -f4 | grep -v '^default$' | head -1)
        [ -n "$m" ] && set -- "$@" --model "$m"
        exec cursor-agent cloud send --format json "$@"
        """
        return TerminalCommand(path: "/bin/sh", args: ["-c", script, "hypercoder-cloud"] + (session.map { ["--session=" + $0] } ?? []) + ["--message=" + task])
    }

    /// Address and name of the new session in what the program printed (the terminal may have cut the lines).
    static func created(_ output: String) -> (url: String, title: String?)? {
        let s = output.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\0", with: " ")
        func first(_ p: String) -> String? {
            guard let re = try? NSRegularExpression(pattern: p), let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
            return Range(m.range(at: 1), in: s).map { String(s[$0]).trimmingCharacters(in: .whitespaces) }
        }
        if let u = first(#"View: *(https://claude\.ai/code/[A-Za-z0-9_]+)\?"#) { return (u, first("Created cloud session: (.{1,120}?) *View:")) }
        if let u = first(#""url":"(https://cursor\.com/[^" ]+)""#) { return (u, nil) }
        return nil
    }

    static func sessionId(_ url: String) -> String { (url as NSString).lastPathComponent }

    /// What a new cloud session needs to know to go on with a Claude conversation of this Mac.
    static func handoff(title: String, messages: [PreviewMessage]) -> String {
        let asked = messages.filter { $0.kind == .user }.suffix(6).map { "- " + $0.text.replacingOccurrences(of: "\n", with: " ").prefix(400) }
        let last = messages.last { $0.kind == .assistant }?.text.suffix(3000) ?? ""
        return tr("Go on with some work I started in another session, “\(title)”.") + "\n\n" + tr("The last things I asked for:") + "\n" + asked.joined(separator: "\n")
            + "\n\n" + tr("Last answer:") + "\n" + last + "\n\n" + tr("Now:") + " "
    }
}

extension AppStore {
    /// Asks for the task, saying what that cloud sees and what it doesn't.
    func askTask(_ kind: AgentKind, prefill: String = "") -> String? {
        let a = NSAlert()
        a.messageText = tr("New \(kind.label) session in the cloud")
        a.informativeText = kind == .claude
            ? tr("It works on this project's GitHub copy: push your changes first. It won't have your personal skills or your global CLAUDE.md, and it usually works on a branch. It counts towards your plan's limits.")
            : tr("It works on this project's GitHub copy. If you have unpushed changes, Cursor sends them to a temporary “cursor/cloud-agent-…” branch.")
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 460, height: 160)
        scroll.borderType = .bezelBorder
        let text = scroll.documentView as! NSTextView
        text.font = .systemFont(ofSize: 13)
        text.isRichText = false
        text.string = prefill
        a.accessoryView = scroll
        a.addButton(withTitle: tr("Start"))
        a.addButton(withTitle: tr("Cancel"))
        a.window.initialFirstResponder = text
        text.setSelectedRange(NSRange(location: (prefill as NSString).length, length: 0))
        text.scrollToEndOfDocument(nil)
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let t = text.string.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

/// What is shown for a session that runs in the cloud.
struct CloudPane: View {
    @Environment(AppStore.self) private var store
    let session: RemoteSession
    let url: String
    @State private var message = ""
    @State private var sending = false
    @State private var result: String?

    private var place: String { session.kind == .claude ? "claude.ai" : "cursor.com" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sp(18)) {
                Label("This session runs in the cloud", systemImage: "cloud").font(.system(size: fs(17), weight: .semibold))
                Text("It goes on even if you turn off the Mac and uses none of its memory. You read the conversation on \(place) or in its mobile app, not here.")
                    .font(.system(size: fs(13))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: sp(10)) {
                    Button { if let u = URL(string: url) { NSWorkspace.shared.open(u) } } label: { Label("Open on \(place)", systemImage: "safari") }
                        .buttonStyle(.borderedProminent)
                    if session.kind == .claude {
                        Button { store.bringHere(session) } label: { Label("Bring to This Mac", systemImage: "laptopcomputer") }
                            .help("Opens a copy of the conversation and its branch here. The project can't have uncommitted changes")
                    }
                }
                .controlSize(.large).explains("cloud")
                if session.kind == .claude {
                    VStack(alignment: .leading, spacing: sp(8)) {
                        Text("Send it a message").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary)
                        TextEditor(text: $message).font(.system(size: fs(13))).frame(height: 110)
                            .scrollContentBackground(.hidden).padding(sp(6))
                            .background(RoundedRectangle(cornerRadius: rad(8)).fill(Color.primary.opacity(0.06)))
                        HStack {
                            Button("Send") { send() }
                                .disabled(sending || message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                .keyboardShortcut(.return, modifiers: .command)
                            if sending { ProgressView().controlSize(.small) }
                            if let result { Text(verbatim: result).font(.system(size: fs(11.5))).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(sp(32))
            .frame(maxWidth: .infinity)
        }
        .background(readingSurface)
    }

    private func send() {
        sending = true; result = nil
        let sent = message
        Remote.run(store.claudeProgram, ["-p", "--cloud", Cloud.sessionId(url), "--output-format", "json"], input: Data(sent.utf8)) { out in
            let ok = out?.contains("\"ok\":true") ?? false
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    sending = false
                    result = ok ? tr("Sent. The answer shows on the web.") : tr("Couldn't send it. Open it on the web.")
                    if ok, message == sent { message = "" }
                    if ok { store.remoteActivity(session.id) }
                }
            }
        }
    }
}

/// Every agent in every place, a click each. The ticked one is what ⌘N starts: the last one chosen.
struct NewSessionChoices: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        ForEach(store.runPlaces, id: \.self) { place in
            if place != store.runPlaces.first { Divider() }
            ForEach(AgentCheck.kinds(at: place).filter { $0 != .local }, id: \.self) { k in
                Toggle(isOn: Binding(get: { k == store.newSessionAgent && place == store.newSessionPlace }, set: { _ in store.newSession(k, at: place) })) {
                    Label { Text(verbatim: "\(k.label) · \(place.name)") } icon: { Image(systemName: place == .mac ? "laptopcomputer" : place.icon) }
                }
            }
            if case .ssh(let host) = place { Menu("Local model · \(host)") { LocalModelItems(host: host, starts: true) } }
        }
    }
}

/// «Continue on…» of a session of this Mac or of a server.
struct ContinueItems: View {
    @Environment(AppStore.self) private var store
    let id: String
    var body: some View {
        if let r = store.remotes[id] {
            if !r.isCloud, r.kind != .local {
                Menu("Continue On…") { Button("This Mac") { store.continueHere(r) } }.disabled(store.state(of: id) == .working)
            }
        } else if let s = store.scannedSession(id) {
            let kind = s.kind ?? .claude
            let movable = kind != .cursor || CursorCLISessions.isNewFormat(id)
            let hosts = movable ? store.remoteHosts : []
            let cloud = kind != .codex && movable
            if !hosts.isEmpty || cloud {
                Menu("Continue On…") {
                    ForEach(hosts, id: \.self) { host in Button { store.continueOnHost(s, host: host) } label: { Text(verbatim: host) } }
                    if cloud { Button("Cloud") { store.continueInCloud(s) } }
                }
                .disabled(store.state(of: id) == .working)
            }
        }
    }
}
