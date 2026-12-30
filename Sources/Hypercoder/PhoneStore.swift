import AppKit
import Foundation

/// What the iPhone and iPad app can see and do. It never changes what is on the screen of this Mac.
extension AppStore {
    /// Messages of a conversation that travel to the phone.
    private static let phoneMessages = 80

    // MARK: See

    func phoneHome(mac: String, hosts: [String]) -> PhoneHome {
        let shown = activityOrder()
        let ids = Set(shown.map(\.sessionId))
        let asleep = sleeping.values.filter { !ids.contains($0.id) && !isHidden($0.project) && !DayStore.shared.isSnoozed($0.id) }
            .sorted { ($0.since ?? .distantPast) > ($1.since ?? .distantPast) }
        let open = shown.map { l in
            phoneSession(l.sessionId, title: title(of: l), project: terminals[l.sessionId]?.project ?? phoneTab(l.cwd), kind: l.agent, host: l.host,
                         modified: Date(timeIntervalSince1970: (idleSince(l) / 1000).rounded()))
        } + asleep.map { z in
            phoneSession(z.id, title: title(forSession: z.id, liveName: nil), project: z.project, kind: .claude, host: nil, modified: scannedDate(z.id) ?? z.since ?? .distantPast)
        }
        let projects = shownProjects.map { p in
            let a = activity(of: p.path)
            return PhoneProject(path: p.path, name: p.name, waiting: a.waiting, working: a.working)
        }
        return PhoneHome(version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "", mac: mac, hosts: hosts, open: open, projects: projects, servers: remoteHosts)
    }

    func phoneRows(_ project: String) -> [PhoneSession] {
        rows(for: project).active.prefix(60).map { phoneSession($0.id, title: $0.title, project: project, kind: $0.kind, host: $0.host, modified: $0.modified) }
    }

    private func phoneTab(_ cwd: String) -> String { projects.first { isInside(cwd, $0.path) }?.path ?? cwd }

    private func phoneSession(_ id: String, title: String, project: String, kind: AgentKind, host: String?, modified: Date) -> PhoneSession {
        let state: PhoneSession.State, readOnly: String?
        switch self.state(of: id) {
        case .working: (state, readOnly) = (.working, nil)
        case .waiting: (state, readOnly) = (.waiting, nil)
        case .idleHere: (state, readOnly) = (.idle, nil)
        case .asleep: (state, readOnly) = (.asleep, nil)
        case .archived: (state, readOnly) = (.closed, nil)
        case .elsewhere(let place, let busy): (state, readOnly) = (busy ? .working : .elsewhere, tr("Open in \(place). Close it there to write from here."))
        }
        return PhoneSession(id: id, title: title, project: project, projectName: ProjectNames.shown(project), agent: kind.rawValue, host: host, state: state, modified: modified,
                            readOnly: remotes[id]?.isCloud == true ? tr("Sessions in the cloud are followed in their own app.") : readOnly)
    }

    /// Where a session belongs; nil if there is no such session, or it must not be seen now.
    func phoneProject(of id: String) -> String? {
        let p = terminals[id]?.project ?? sleeping[id]?.project ?? remotes[id]?.project
            ?? scanned.first { $0.value.contains { $0.id == id } && projects.map(\.path).contains($0.key) }?.key
            ?? live.first { $0.sessionId == id }.map { phoneTab($0.cwd) }
        return p.flatMap { isHidden($0) ? nil : $0 }
    }

    /// Seen on the phone is seen.
    func phoneLooked(at id: String) { attention.remove(id) }

    func phonePrompt(_ id: String) -> PhonePrompt? {
        guard let t = terminals[id], t.running, let p = promptShown(by: t) else { return nil }
        return PhonePrompt(question: p.question, detail: p.detail, options: p.options.map { .init(key: $0.key, label: $0.label) })
    }

    /// The conversation as the phone needs it. What each tool answered stays here.
    func phoneChat(_ id: String, screen: Bool) -> (PhoneChat, [PhoneMessage])? {
        guard let project = phoneProject(of: id) else { return nil }
        readConversation(id, in: project)
        let t = terminals[id], running = t?.running == true
        let messages = (conversations[id] ?? []).suffix(Self.phoneMessages).map { m in
            PhoneMessage(id: m.id, kind: m.kind == .user ? .user : m.kind == .assistant ? .assistant : .tools, text: m.text,
                         tools: m.tools.isEmpty ? nil : m.tools.map { PhoneTool(name: $0.name, what: $0.what) }, finished: m.finished, unread: m.unread ? true : nil)
        }
        let kind = remotes[id]?.kind ?? t?.kind ?? scannedSession(id)?.kind ?? .claude
        let l = live.first { $0.sessionId == id }
        let session = phoneSession(id, title: l.map { title(of: $0) } ?? title(forSession: id, liveName: nil), project: project, kind: kind, host: remotes[id]?.host,
                                   modified: scannedDate(id) ?? remotes[id]?.modified ?? .distantPast)
        // Conversations on a server are not in this Mac: there, the terminal is all there is.
        let shows = running && (screen || remotes[id] != nil)
        return (PhoneChat(session: session, order: messages.map(\.id), changed: [], prompt: phonePrompt(id), screen: shows ? t?.screenText : nil,
                          waiting: t.map { Outbox.shared.of($0).map(\.text) } ?? []), messages)
    }

    // MARK: Do

    /// The session, opened if it was asleep or closed.
    private func phoneOpen(_ id: String) async -> Result<TerminalSession, PhoneError> {
        guard let project = phoneProject(of: id) else { return .failure(PhoneError(tr("This session is no longer there."))) }
        if remotes[id]?.isCloud == true { return .failure(PhoneError(tr("Sessions in the cloud are followed in their own app."))) }
        // The process of one that was just put to sleep takes a moment to end.
        for _ in 0..<40 {
            if let t = terminals[id], t.running, sleeping[id] == nil { return .success(t) }
            let ending = terminals[id]?.running == true || sleeping[id].map { z in kill(z.pid, 0) == 0 && live.contains { $0.pid == z.pid && $0.sessionId == id } } == true
            if !ending { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        if let t = terminals[id], t.running { return .success(t) }
        guard !isOpenElsewhere(id) else { return .failure(PhoneError(tr("It is open in another program. Close it there to write from here."))) }
        let row = row(id, in: project)
        guard let cwd = sleeping[id]?.cwd ?? row?.cwd else { return .failure(PhoneError(tr("This session is no longer there."))) }
        quietly(project) { launch(id: id, project: project, cwd: cwd, resume: true, kind: row?.kind ?? .claude) }
        guard let t = terminals[id], t.running else { return .failure(PhoneError(tr("The session could not be opened."))) }
        return .success(t)
    }

    /// nil: sent, or kept until the agent is ready.
    func phoneSend(_ text: String, image: Data?, to id: String, force: Bool) async -> PhoneError? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || image != nil else { return PhoneError(tr("There is nothing to send.")) }
        if image != nil, remotes[id] != nil { return PhoneError(tr("Photos can only be sent to sessions of this Mac.")) }
        let t: TerminalSession
        switch await phoneOpen(id) {
        case .failure(let e): return e
        case .success(let s): t = s
        }
        if !force {
            if phonePrompt(id)?.options.isEmpty == false { return PhoneError(tr("It is asking you something. Answer that first."), canForce: true) }
            if t.draft.hasDraft { return PhoneError(tr("On the Mac there is something written in this session and not sent. Your message would be added to it."), canForce: true) }
        }
        var files: [URL] = []
        if let image {
            guard let f = ChatClip.save(image: image) else { return PhoneError(tr("The photo could not be read.")) }
            files = [f]
        }
        ActivityLog.write("phone-send", project: t.project, "id=\(id)")
        send(text.isEmpty ? tr("Look at the image.") : text, images: files, to: t.sessionId)
        return nil
    }

    func phoneAnswer(_ id: String, asked: PhonePrompt?, option: String) -> PhoneError? {
        guard phoneProject(of: id) != nil, let t = terminals[id], t.running, let now = promptShown(by: t) else { return PhoneError(tr("It is no longer asking.")) }
        guard PhoneRules.same(asked, phonePrompt(id)), now.options.contains(where: { $0.key == option }) else { return PhoneError(tr("The question has changed. Look at it again.")) }
        prompts[id] = now
        answer(id, option: option)
        attention.remove(id)
        return nil
    }

    func phonePress(_ k: PhoneKey, in id: String) -> PhoneError? {
        guard phoneProject(of: id) != nil, let t = terminals[id], t.running, t.remote?.isCloud != true else { return PhoneError(tr("The session is not open.")) }
        t.lastUsed = Date()
        if k == .enter { t.view.sendReturn() } else { t.view.send(txt: k.bytes) }
        return nil
    }

    func phoneCreate(_ agent: String, project: String, host: String?) -> Result<String, PhoneError> {
        guard let kind = AgentKind(rawValue: agent), [.claude, .codex, .cursor].contains(kind), shownProjects.contains(where: { $0.path == project }) else { return .failure(PhoneError(tr("This project is no longer there."))) }
        if let host {
            guard remoteHosts.contains(host) else { return .failure(PhoneError(tr("This server is no longer in Settings."))) }
        } else if kind == .claude ? claudeProgram.isEmpty : AgentProgram.command(kind, id: nil, env: ShellEnv.get().env) == nil {
            return .failure(PhoneError(tr("\(kind.label) was not found")))
        }
        return .success(startQuietly(kind, project: project, host: host))
    }
}
