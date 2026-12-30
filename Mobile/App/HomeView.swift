import SwiftUI

/// The open sessions of every project and, below, the projects.
struct HomeView: View {
    @Environment(MacLink.self) private var link
    @State private var creating: NewSession?
    @State private var forgetting = false
    /// A project of the list, in front.
    @State private var path: [PhoneProject] = []

    var body: some View {
        @Bindable var link = link
        NavigationStack(path: $path) {
            List(selection: $link.selected) {
                ConnectionRow()
                if let h = link.home {
                    let waiting = h.open.filter { $0.state == .waiting }, working = h.open.filter { $0.state == .working }
                    group("Waiting for you", waiting)
                    group("Working", working)
                    group("Open", h.open.filter { ![.waiting, .working, .asleep].contains($0.state) })
                    group("Asleep", h.open.filter { $0.state == .asleep })
                    if h.open.isEmpty { Text("No session is open on your Mac.").foregroundStyle(.secondary) }
                    Section("Projects") {
                        ForEach(h.projects) { p in
                            // Not a NavigationLink with a value: inside a list with selection it would try to select it.
                            Button { path = [p] } label: { ProjectRow(project: p) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Hypercoder")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        if let h = link.home { Section("\(h.mac) · Hypercoder \(h.version)") { Button("Reconnect") { link.retry() } } }
                        Button("Disconnect from this Mac…", role: .destructive) { forgetting = true }
                    } label: { Label("More", systemImage: "ellipsis.circle") }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { creating = NewSession(project: nil) } label: { Label("New session", systemImage: "square.and.pencil") }
                        .disabled(link.status != .connected || link.home?.projects.isEmpty != false)
                }
            }
            .navigationDestination(for: PhoneProject.self) { p in ProjectView(project: p) { creating = NewSession(project: p.path) } }
            .sheet(item: $creating) { NewSessionView(project: $0.project) }
            .confirmationDialog("Disconnect from this Mac?", isPresented: $forgetting, titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) { link.forget() }
            } message: { Text("Its key is erased from this device. To connect again you will need a new code. Remove the device on the Mac too.") }
        }
    }

    @ViewBuilder private func group(_ title: LocalizedStringKey, _ list: [PhoneSession]) -> some View {
        if !list.isEmpty { Section(title) { ForEach(list) { SessionRow(session: $0, showsProject: true).tag($0.id) } } }
    }

    struct NewSession: Identifiable { let id = UUID(); let project: String? }
}

struct ProjectRow: View {
    let project: PhoneProject
    var body: some View {
        HStack {
            Text(project.name)
            Spacer()
            if project.working { StateDot(state: .working) }
            if project.waiting > 0 { Text("\(project.waiting)").font(.footnote.bold()).foregroundStyle(.orange).accessibilityLabel("\(project.waiting) waiting for you") }
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

/// All the sessions of a project.
struct ProjectView: View {
    @Environment(MacLink.self) private var link
    let project: PhoneProject
    let create: () -> Void

    var body: some View {
        @Bindable var link = link
        List(selection: $link.selected) {
            ConnectionRow()
            if let rows = link.rows[project.path] {
                ForEach(rows) { SessionRow(session: $0, showsProject: false).tag($0.id) }
                if rows.isEmpty { Text("No sessions yet.").foregroundStyle(.secondary) }
            } else if link.status == .connected { ProgressView().frame(maxWidth: .infinity) }
        }
        .listStyle(.sidebar)
        .navigationTitle(project.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button(action: create) { Label("New session", systemImage: "square.and.pencil") }.disabled(link.status != .connected) } }
        .onAppear { link.listed = project.path }
        .onDisappear { if link.listed == project.path { link.listed = nil } }
    }
}

struct StateDot: View {
    let state: PhoneSession.State
    var body: some View {
        Circle().fill(color).frame(width: 9, height: 9).accessibilityLabel(Text(state.label))
    }
    private var color: Color {
        switch state {
        case .working: return .green
        case .waiting: return .orange
        case .idle, .elsewhere: return .gray
        case .asleep, .closed: return .gray.opacity(0.4)
        }
    }
}

extension PhoneSession.State {
    var label: LocalizedStringKey {
        switch self {
        case .working: return "working"
        case .waiting: return "waiting for you"
        case .idle: return "idle"
        case .asleep: return "asleep"
        case .closed: return "closed"
        case .elsewhere: return "open in another program"
        }
    }
}

extension PhoneSession {
    var agentName: String { Agent(rawValue: agent)?.name ?? (agent == "local" ? "Local model" : agent) }
    var place: String { [agentName, host].compactMap { $0 }.joined(separator: " · ") }
}

enum Agent: String, CaseIterable, Identifiable {
    case claude, codex, cursor
    var id: String { rawValue }
    var name: String { self == .claude ? "Claude" : self == .codex ? "Codex" : "Cursor CLI" }
}

struct SessionRow: View {
    let session: PhoneSession
    let showsProject: Bool
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            StateDot(state: session.state)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title).lineLimit(2)
                HStack(spacing: 4) {
                    Text(showsProject ? "\(session.projectName) · \(session.place)" : session.place).lineLimit(1)
                    Spacer()
                    if session.modified.timeIntervalSince1970 > 0 { Text(session.modified, format: .relative(presentation: .numeric, unitsStyle: .narrow)).layoutPriority(1) }
                }
                .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Says so when there is no connection; nothing while all is well.
struct ConnectionRow: View {
    @Environment(MacLink.self) private var link
    var body: some View {
        switch link.status {
        case .connected, .resting: EmptyView()
        case .connecting:
            HStack(spacing: 10) { ProgressView(); Text("Connecting with \(link.pairing?.mac ?? "your Mac")…").foregroundStyle(.secondary) }
        case .unreachable:
            notice("Can’t reach \(link.pairing?.mac ?? "your Mac")", link.versionProblem.map { Text($0) } ?? Text("It has to be on, awake and with Hypercoder open. Away from its network, check in its settings that it is connected with your server, or Tailscale here."))
        case .refused:
            notice("\(link.pairing?.mac ?? "Your Mac") no longer accepts this device", Text("It was removed there, or its code expired. Disconnect in the menu above and scan a new one."))
        }
    }

    private func notice(_ title: LocalizedStringKey, _ text: Text) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: "wifi.exclamationmark").font(.headline)
            text.font(.footnote).foregroundStyle(.secondary)
            Button("Try again") { link.retry() }.font(.footnote.bold()).buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}

struct NewSessionView: View {
    @Environment(MacLink.self) private var link
    @Environment(\.dismiss) private var dismiss
    @State var project: String?
    @AppStorage("newAgent") private var agent = Agent.claude
    @State private var host: String?
    @State private var text = ""
    @State private var problem: String?
    @State private var starting = false

    var body: some View {
        NavigationStack {
            Form {
                Picker("Project", selection: $project) {
                    if project == nil { Text("Choose").tag(String?.none) }
                    ForEach(link.home?.projects ?? []) { Text($0.name).tag(String?.some($0.path)) }
                }
                Picker("Agent", selection: $agent) { ForEach(Agent.allCases) { Text($0.name).tag($0) } }
                if let s = link.home?.servers, !s.isEmpty {
                    Picker("Where", selection: $host) {
                        Text("On the Mac").tag(String?.none)
                        ForEach(s, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                }
                Section("First message") { TextField("What do you want it to do?", text: $text, axis: .vertical).lineLimit(4...12) }
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            .navigationTitle("New session").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { if starting { ProgressView() } else { Button("Start", action: start).disabled(project == nil) } }
            }
            .interactiveDismissDisabled(!text.isEmpty)
        }
    }

    private func start() {
        guard let project else { return }
        starting = true
        problem = nil
        Task {
            let r = await link.create(agent.rawValue, project: project, host: host)
            starting = false
            guard let id = r.session else { problem = r.error ?? "The session could not be opened."; return }
            let first = text.trimmingCharacters(in: .whitespacesAndNewlines)
            link.selected = id
            dismiss()
            guard !first.isEmpty else { return }
            // Kept on the Mac until the agent is ready. If it doesn't get there, it is left written.
            let sent = await link.send(first, image: nil, to: id, force: false)
            if sent.error != nil, let now = link.selected { link.drafts[now] = first }
        }
    }
}
