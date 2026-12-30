import AppKit
import SwiftUI

/// What is known of an agent in one place.
struct AgentInfo: Equatable {
    enum Account { case yes, no, unknown }
    /// nil: not installed.
    var version: String?
    var account = Account.unknown

    /// «codex-cli 0.180.0-alpha.5» → «0.180.0-alpha.5»
    static func number(_ s: String) -> String? {
        s.range(of: #"\d+(\.\d+)+(-[A-Za-z0-9.]+)?"#, options: .regularExpression).map { String(s[$0]) }
    }

    /// What `claude auth status`, `codex login status` or `cursor-agent status` say about your account.
    static func account(_ s: String) -> Account {
        let t = s.lowercased().replacingOccurrences(of: " ", with: "")
        if t.contains("\"loggedin\":false") || t.contains("notloggedin") { return .no }
        return t.contains("\"loggedin\":true") || t.contains("loggedin") ? .yes : .unknown
    }
}

struct PlaceInfo: Equatable {
    var agents: [AgentKind: AgentInfo] = [:]
    /// Sessions on other machines live inside tmux.
    var tmux = true
    var models: [LocalModel] = []

    /// Answer of `check` in the script of `Remote`; nil if it isn't one.
    static func parse(_ out: String) -> PlaceInfo? {
        var info = PlaceInfo()
        for line in out.split(separator: "\n") {
            let f = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 4, f[0] == "hc" else { continue }
            if f[1] == "tmux" { info.tmux = f[3] == "yes"; continue }
            guard let k = AgentKind(rawValue: f[1]) else { continue }
            info.agents[k] = f[3] == "missing" ? AgentInfo()
                : AgentInfo(version: AgentInfo.number(f[2]) ?? "?", account: f[3] == "yes" ? .yes : f[3] == "no" ? .no : .unknown)
        }
        info.models = LocalModel.parse(out)
        return info.agents.isEmpty ? nil : info
    }
}

/// Which agents there are on this Mac and on your other machines. Read when the panel is shown, not in the background.
@MainActor @Observable final class AgentCheck {
    static let shared = AgentCheck()
    nonisolated static let kinds: [AgentKind] = [.claude, .codex, .cursor]
    /// The ones that can be opened there: the models of a server, only on it.
    nonisolated static func kinds(at p: RunPlace) -> [AgentKind] {
        switch p {
        case .mac: return kinds
        case .ssh: return kinds + [.local]
        case .cloud: return kinds.filter(Cloud.supports)
        }
    }
    func models(at host: String) -> [LocalModel] { results[.ssh(host)]?.info?.models ?? [] }

    /// A nil answer is a machine without connection.
    private(set) var results: [RunPlace: (info: PlaceInfo?, at: Date)] = [:]
    private(set) var checking: Set<RunPlace> = []

    func refresh(_ places: [RunPlace], force: Bool = false) {
        for p in places where p != .cloud && !checking.contains(p) {
            if !force, let r = results[p], Date().timeIntervalSince(r.at) < (r.info == nil ? 30 : 600) { continue }
            checking.insert(p)
            let done: @Sendable (PlaceInfo?) -> Void = { info in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        AgentCheck.shared.results[p] = (info, Date())
                        AgentCheck.shared.checking.remove(p)
                    }
                }
            }
            if case .ssh(let host) = p { Remote.check(host) { done($0.flatMap(PlaceInfo.parse)) } }
            else { Self.checkMac(claude: AppStore.shared.claudePathOverride.isEmpty ? nil : AppStore.shared.claudeProgram, then: done) }
        }
    }

    func info(_ k: AgentKind, at p: RunPlace) -> AgentInfo? { results[p]?.info?.agents[k] }

    /// Highest version of an agent among your machines.
    func newest(_ k: AgentKind) -> String? {
        results.values.compactMap { $0.info?.agents[k]?.version }
            .max { AgentProgram.version($0).lexicographicallyPrecedes(AgentProgram.version($1)) }
    }

    /// The same programs a session would run.
    nonisolated private static func checkMac(claude: String?, then done: @escaping @Sendable (PlaceInfo?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let shell = ShellEnv.get()
            let lock = NSLock()
            nonisolated(unsafe) var info = PlaceInfo()
            DispatchQueue.concurrentPerform(iterations: kinds.count) { i in
                let k = kinds[i]
                let path = k == .claude ? claude ?? shell.claude : AgentProgram.command(k, id: nil, env: shell.env)?.path
                var a = AgentInfo()
                if let path, FileManager.default.isExecutableFile(atPath: path) {
                    a.version = AgentInfo.number(output(path, ["--version"], env: shell.env)) ?? "?"
                    a.account = AgentInfo.account(output(path, k == .claude ? ["auth", "status"] : k == .codex ? ["login", "status"] : ["status"], env: shell.env))
                }
                lock.lock(); info.agents[k] = a; lock.unlock()
            }
            done(info)
        }
    }

    /// Everything a program prints, errors too: Codex says there whether you are signed in.
    nonisolated private static func output(_ path: String, _ args: [String], env: [String: String]) -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = out
        guard (try? p.run()) != nil else { return "" }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15) { if p.isRunning { p.terminate() } }
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: d, as: UTF8.self)
    }
}

/// With no session open: choose agent and place, and see what each place has installed.
struct NewSessionPane: View {
    @Environment(AppStore.self) private var store
    private var check: AgentCheck { .shared }

    private var places: [RunPlace] { store.runPlaces }
    private var agent: AgentKind { store.newSessionAgent }
    private var place: RunPlace { store.newSessionPlace }

    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(spacing: sp(18)) {
                    Text("Choose a session or start a new one").font(.system(size: fs(15), weight: .medium)).foregroundStyle(.secondary)
                    VStack(spacing: sp(10)) {
                        chips(AgentCheck.kinds + (store.remoteHosts.isEmpty ? [] : [.local])) { k in
                            chip(k.label, icon: nil, on: k == agent) { choose(k, nil) }
                        }
                        chips(places) { p in
                            chip(p.name, icon: icon(p), on: p == place) { choose(nil, p) }
                                .disabled(p == .cloud && !Cloud.supports(agent))
                                .help(p == .cloud && !Cloud.supports(agent) ? tr("Codex can't be opened in the cloud from here") : "")
                                .contextMenu { if case .ssh(let h) = p { Button("Remove \(h) from the list") { store.removeRemoteHost(h) } } }
                        }
                        addMachine
                        if agent == .local, case .ssh(let host) = place { modelMenu(host) }
                    }
                    VStack(spacing: sp(8)) {
                        Button { store.newSession() } label: { Text(verbatim: store.currentProject.map { tr("New Session in \($0.name)  ⌘N") } ?? tr("New Session  ⌘N")) }
                            .buttonStyle(.borderedProminent).controlSize(.large).explains("new-session")
                        if FaenaStore.shared.isOn { Button("From a task…  ⇧⌘N") { store.openTasks() }.controlSize(.large).explains("faena") }
                        WhereTag(kind: agent, host: place.host, model: place.host.flatMap { store.localModels[$0] })
                        if let warning { Text(verbatim: warning).font(.system(size: fs(12))).foregroundStyle(.orange).multilineTextAlignment(.center) }
                    }
                    table
                }
                .padding(sp(20))
                .frame(maxWidth: .infinity, minHeight: g.size.height)
            }
        }
        .onAppear { check.refresh(places) }
        .onChange(of: store.remoteHost) { check.refresh(places) }
    }

    private func choose(_ k: AgentKind?, _ p: RunPlace?) {
        guard let project = store.currentPath else { return }
        if let k { store.agents[project] = k.rawValue }
        if let p { store.places[project] = p.rawValue }
        // The models are on the servers.
        if k == .local, p == nil, store.place(for: project).host?.isEmpty != false, let h = store.remoteHosts.first { store.places[project] = RunPlace.ssh(h).rawValue }
    }

    private func modelMenu(_ host: String) -> some View {
        let models = check.models(at: host), chosen = store.localModels[host]
        return Menu { LocalModelItems(host: host) } label: {
            Label { Text(verbatim: chosen ?? (check.checking.contains(.ssh(host)) ? tr("Checking…") : tr("Choose the model"))) } icon: { Image(systemName: "cpu") }.font(.system(size: fs(12)))
        }
        .menuStyle(.button).fixedSize().disabled(models.isEmpty)
        .help("The models installed on \(host)").explains("local-models")
    }

    private func icon(_ p: RunPlace) -> String { p == .mac ? "laptopcomputer" : p.icon }

    // MARK: Choices

    /// In a row, or in several if they don't fit.
    private func chips<T: Hashable, C: View>(_ items: [T], @ViewBuilder _ chip: @escaping (T) -> C) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: sp(8)) { ForEach(items, id: \.self) { chip($0) } }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], spacing: sp(8)) { ForEach(items, id: \.self) { chip($0) } }
        }
    }

    private func chip(_ text: String, icon: String?, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: sp(5)) {
                if let icon { Image(systemName: icon).font(.system(size: fs(11))) }
                Text(verbatim: text).font(.system(size: fs(13), weight: on ? .semibold : .regular)).lineLimit(1)
            }
            .padding(.horizontal, sp(12)).padding(.vertical, sp(6))
            .background(RoundedRectangle(cornerRadius: rad(7)).fill(on ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: rad(7)).strokeBorder(on ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .explains("new-screen")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The machines in your ssh settings, or any other.
    private var addMachine: some View {
        Menu {
            ForEach(Remote.configured().filter { !store.remoteHosts.contains($0) }, id: \.self) { h in
                Button { add(h) } label: { Text(verbatim: h) }
            }
            Divider()
            Button("Type another…") { askMachine() }
        } label: { Label("Another machine", systemImage: "plus").font(.system(size: fs(12))) }
            .menuStyle(.button).buttonStyle(.borderless).fixedSize()
            .help("Adds a machine you reach over SSH without a password. Right-click it to remove it").explains("servers")
    }

    private func add(_ h: String) {
        store.addRemoteHost(h)
        choose(nil, .ssh(h))
    }

    private func askMachine() {
        let a = NSAlert()
        a.messageText = tr("Another machine over SSH")
        a.informativeText = tr("Write it as you would after “ssh”: user@machine or its name in ~/.ssh/config. It must run Linux and let you in without a password.")
        let field = NSTextField(string: "")
        field.frame = NSRect(x: 0, y: 0, width: 320, height: 24)
        a.accessoryView = field
        a.addButton(withTitle: tr("Add"))
        a.addButton(withTitle: tr("Cancel"))
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let h = field.stringValue.trimmingCharacters(in: .whitespaces)
        if Remote.isValidHost(h) { add(h) } else { NSSound.beep() }
    }

    /// What to expect of the chosen agent there, if it isn't ready.
    private var warning: String? {
        guard place != .cloud, let r = check.results[place] else { return nil }
        guard let info = r.info else { return tr("No connection to \(place.name). Does it need a VPN?") }
        if !info.tmux { return tr("tmux is missing on \(place.name): sessions can't be opened there without it.") }
        if agent == .local {
            if info.models.isEmpty { return tr("No model answers on \(place.name). Is Ollama running there?") }
            guard let host = place.host, let m = store.localModels[host] else { return nil }
            guard let found = info.models.first(where: { $0.name == m }) else { return tr("\(m) is no longer on \(place.name): the session will ask for another.") }
            return found.tools ? nil : tr("\(m) only talks: it can't see files or run anything.")
        }
        guard let a = info.agents[agent] else { return nil }
        if a.version == nil { return tr("\(agent.label) is not installed on \(place.name).") }
        return a.account == .no ? tr("\(agent.label) will ask you to sign in on \(place.name).") : nil
    }

    // MARK: Installed versions

    private var table: some View {
        VStack(alignment: .leading, spacing: sp(10)) {
            HStack {
                Text("Installation and versions").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if check.checking.isEmpty {
                    if let at = check.results.values.map(\.at).min() {
                        Text(verbatim: at.formatted(date: .omitted, time: .shortened)).font(.system(size: fs(11))).foregroundStyle(.tertiary)
                    }
                    Button { check.refresh(places, force: true) } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless).help("Check again").explains("installed")
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: sp(8), verticalSpacing: sp(6)) {
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    ForEach(AgentCheck.kinds, id: \.self) { k in
                        Text(verbatim: k.label).font(.system(size: fs(12), weight: .semibold)).padding(.horizontal, sp(8))
                    }
                }
                ForEach(places, id: \.self) { p in
                    GridRow {
                        Label { Text(verbatim: p.name).lineLimit(1).truncationMode(.middle) } icon: { Image(systemName: icon(p)) }
                            .font(.system(size: fs(12), weight: .medium))
                        ForEach(AgentCheck.kinds, id: \.self) { k in cell(k, p) }
                    }
                }
            }
        }
        .padding(sp(14))
        .background(RoundedRectangle(cornerRadius: rad(10)).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: rad(10)).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        .frame(maxWidth: 680)
    }

    /// A click chooses that agent there.
    private func cell(_ k: AgentKind, _ p: RunPlace) -> some View {
        let s = status(k, p), on = k == agent && p == place
        return Button { choose(k, p) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: sp(4)) {
                    Text(verbatim: s.version).font(.system(size: fs(12)).monospacedDigit()).lineLimit(1)
                    if let n = s.newer {
                        Image(systemName: "arrow.up.circle").font(.system(size: fs(10))).foregroundStyle(.orange)
                            .help("You have a newer one elsewhere: \(n)")
                    }
                }
                HStack(spacing: sp(4)) {
                    Circle().fill(s.color).frame(width: 6, height: 6)
                    Text(verbatim: s.text).font(.system(size: fs(11))).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, sp(8)).padding(.vertical, sp(5))
            .background(RoundedRectangle(cornerRadius: rad(6)).fill(on ? Color.accentColor.opacity(0.14) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(p == .cloud && !Cloud.supports(k))
    }

    private func status(_ k: AgentKind, _ p: RunPlace) -> (version: String, text: String, color: Color, newer: String?) {
        if p == .cloud {
            guard Cloud.supports(k) else { return ("—", tr("Not from here"), .secondary.opacity(0.4), nil) }
            // Its cloud is reached with this Mac's program and account.
            guard let a = check.info(k, at: .mac) else { return ("—", tr("Checking…"), .secondary.opacity(0.4), nil) }
            if a.version == nil { return ("—", tr("Missing on this Mac"), .red, nil) }
            return a.account == .no ? ("—", tr("Not signed in"), .orange, nil) : ("—", tr("With your account"), a.account == .yes ? .green : .secondary, nil)
        }
        guard let r = check.results[p] else { return ("…", tr("Checking…"), .secondary.opacity(0.4), nil) }
        guard let a = r.info?.agents[k] else { return ("—", tr("No connection"), .secondary.opacity(0.4), nil) }
        guard let v = a.version else { return ("—", tr("Not installed"), .red, nil) }
        let newer = check.newest(k).flatMap { AgentProgram.version(v).lexicographicallyPrecedes(AgentProgram.version($0)) ? $0 : nil }
        switch a.account {
        case .yes: return (v, tr("Ready"), .green, newer)
        case .no: return (v, tr("Not signed in"), .orange, newer)
        case .unknown: return (v, tr("Installed"), .secondary, newer)
        }
    }
}

extension Remote {
    /// Machines named in ~/.ssh/config, without patterns.
    static func configured() -> [String] {
        let text = (try? String(contentsOf: Paths.home.appendingPathComponent(".ssh/config"), encoding: .utf8)) ?? ""
        return configured(text)
    }

    static func configured(_ text: String) -> [String] {
        var out: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let w = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard w.count > 1, w[0].lowercased() == "host", isValidHost(w[1]), !out.contains(w[1]) else { continue }
            out.append(w[1])
        }
        return out
    }
}
