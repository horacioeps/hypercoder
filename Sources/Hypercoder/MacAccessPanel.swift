import SwiftUI
import AppKit

/// What each session on a server may do on this Mac, and the connections that let it.
@MainActor @Observable final class MacAccess {
    static let shared = MacAccess()

    private(set) var rules: [String: MacAccessRule] = [:]
    private(set) var notices: [String: [MacNotice]] = [:]
    /// Machines whose connection for this is up.
    private(set) var connected: Set<String> = []
    /// Sessions that could be told that what they may do has changed.
    private(set) var changed: Set<String> = []

    /// The command allowed once that the session has not been told about.
    private var onceGiven: [String: String] = [:]
    /// Notices closed over the session, as they were then: they stay in the right panel.
    private var closed: [String: MacNotice] = [:]

    @ObservationIgnored let core = MacAccessCore()
    @ObservationIgnored private var bridges: [String: MacBridge] = [:]
    @ObservationIgnored private var given: [String: String] = [:]
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        if let d = defaults.data(forKey: "macAccess"), let r = try? JSONDecoder().decode([String: MacAccessRule].self, from: d) { rules = r }
        core.onNotice = { id, n, new in DispatchQueue.main.async { MainActor.assumeIsolated { MacAccess.shared.arrived(n, id, new) } } }
    }

    func rule(_ id: String) -> MacAccessRule { rules[id] ?? MacAccessRule() }
    func count(_ id: String) -> Int { notices[id]?.count ?? 0 }

    /// Called every few seconds: a connection for each machine with a session open here, and none for the rest.
    func sync(_ store: AppStore) {
        let there = store.remotes.values.filter { !$0.isCloud }
        let open = store.terminals.values.filter { $0.running && $0.remote?.isCloud == false }
        let openIds = Set(open.map(\.sessionId)), ids = Set(there.map(\.id))
        // The full access ends with the session; what was allowed to one that no longer exists, too.
        for (id, r) in rules where !ids.contains(id) || (r.level == .full && !openIds.contains(id)) { set(id) { $0 = ids.contains(id) ? $0.saved : MacAccessRule() } }
        for id in notices.keys where !ids.contains(id) { core.drop(id); notices[id] = nil }
        for id in given.keys where !openIds.contains(id) { core.forgetOnce(id); onceGiven[id] = nil; closed[id] = nil }
        let hosts = Dictionary(uniqueKeysWithValues: there.filter { openIds.contains($0.id) }.map { ($0.id, $0.host) })
        if hosts != given { given = hosts; core.update(rules: rules, hosts: hosts) }
        let wanted = Set(hosts.values)
        for h in wanted where bridges[h] == nil {
            let b = MacBridge(host: h, core: core) { up in
                DispatchQueue.main.async { MainActor.assumeIsolated { let m = MacAccess.shared; if up, m.bridges[h] != nil { m.connected.insert(h) } else { m.connected.remove(h) } } }
            }
            bridges[h] = b
            b.start()
        }
        bringMemories(open.compactMap { store.remotes[$0.sessionId] })
        for (h, b) in bridges where !wanted.contains(h) { b.stop(); bridges[h] = nil; connected.remove(h) }
    }

    // MARK: What Claude learns there

    /// Notes brought back since Hypercoder opened, by project.
    private(set) var brought: [String: Int] = [:]
    @ObservationIgnored private var askedAt: [String: Date] = [:]

    /// Every few minutes, and when a session ends: the new notes of its project's memory come to this Mac.
    func bringMemory(_ r: RemoteSession) {
        guard AppStore.shared.serverCopies, r.kind == .claude, let there = ServerSetup.memoryFolder(r.dir) else { return }
        askedAt[r.host + there] = Date()
        let project = r.project, host = r.host
        DispatchQueue.global(qos: .utility).async {
            let f = ServerFiles(host: host)
            guard let n = try? f.bring(to: f.memoryHere(project), from: there), n > 0 else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { MacAccess.shared.brought[project, default: 0] += n } }
        }
    }
    private func bringMemories(_ open: [RemoteSession]) {
        for r in open where connected.contains(r.host) {
            guard let there = ServerSetup.memoryFolder(r.dir) else { continue }
            // The first time, once it has had time to learn something.
            guard let last = askedAt[r.host + there] else { askedAt[r.host + there] = Date(); continue }
            if Date().timeIntervalSince(last) > 180 { bringMemory(r) }
        }
    }

    func stopAll() { for b in bridges.values { b.stop() }; bridges = [:]; connected = [] }

    private func set(_ id: String, _ change: (inout MacAccessRule) -> Void) {
        var r = rule(id)
        change(&r)
        guard r != rule(id) else { return }
        rules[id] = r == MacAccessRule() ? nil : r
        core.update(rules: rules, hosts: given)
        if let d = try? JSONEncoder().encode(rules.mapValues(\.saved)) { defaults.set(d, forKey: "macAccess") }
    }

    private func forget(_ id: String, _ keep: @escaping (MacNotice) -> Bool) {
        core.drop(id, keep)
        notices[id] = core.notices(of: id)
    }

    /// `ask`: the full access is confirmed first.
    func choose(_ level: MacAccessLevel, for id: String, host: String, ask: Bool = true) {
        guard level != rule(id).level else { return }
        if level == .full, ask {
            let a = NSAlert()
            a.messageText = tr("Give this session the same permissions as one on this Mac?")
            a.informativeText = tr("It will be able to read everything, keys included, and to change, delete and run anything on this Mac, without asking. While it lasts, so could any program running as you on \(host), or whoever administers it. It ends when you turn it off, close the session or quit Hypercoder.")
            a.alertStyle = .critical
            a.addButton(withTitle: tr("Cancel"))
            a.addButton(withTitle: tr("Give the Same Permissions"))
            guard a.runModal() == .alertSecondButtonReturn else { return }
        }
        set(id) { $0.level = level }
        if level == .off { core.forgetOnce(id) }
        onceGiven[id] = nil
        changed.insert(id)
        // What it asked for and now has. What macOS blocks stays blocked.
        forget(id) { n in level == .full ? n.kind == .system : level == .read ? n.kind != .off : true }
    }

    /// `folder`: everything in its folder too.
    func allow(_ n: MacNotice, for id: String, folder: Bool = false) {
        let p = folder ? (n.path as NSString).deletingLastPathComponent : n.path
        guard p.hasPrefix("/"), n.kind == .blocked || n.kind == .write else { return }
        set(id) { r in if n.kind == .write { r.writable.append(p) } else { r.readable.append(p) } }
        changed.insert(id)
        forget(id) { !($0.kind == n.kind && MacFiles.isIn($0.path, p)) }
    }
    /// That command, one time; the session's level doesn't change.
    func allowOnce(_ n: MacNotice, for id: String) {
        guard n.kind == .run, n.whole else { return }
        core.allowOnce(id, n.path)
        onceGiven[id] = n.path
        changed.insert(id)
        forget(id) { $0.id != n.id }
    }

    /// The notice to show over the session.
    func top(_ id: String) -> MacNotice? { notices[id]?.first.flatMap { $0 == closed[id] ? nil : $0 } }
    func onceIsWaiting(_ id: String) -> Bool { onceGiven[id] != nil }
    func close(_ id: String) {
        if let n = top(id) { closed[id] = n } else { changed.remove(id); onceGiven[id] = nil }
    }

    func ignore(_ n: MacNotice, for id: String) {
        core.ignore(id, n)
        notices[id] = core.notices(of: id)
    }
    /// Takes back what was allowed one by one.
    func takeBack(_ id: String) { set(id) { $0.readable = []; $0.writable = [] }; changed.insert(id) }

    /// Writes in the session, without sending it, that it can try again.
    /// `quietly`: if it can't now, the button to do it stays.
    func tell(_ id: String, quietly: Bool = false) {
        guard changed.contains(id) else { return }
        guard let t = AppStore.shared.terminals[id], t.running, !t.draft.hasDraft, TerminalPrompt.detect(in: t.view.getTerminal()) == nil else { if !quietly { NSSound.beep() }; return }
        changed.remove(id)
        if let c = onceGiven.removeValue(forKey: id) {
            t.view.send(txt: tr("You can now run this on my Mac, once and exactly as it is: \("~/\(MacBridge.folder)/mac run " + Remote.quote(c))"))
            return
        }
        let now = switch rule(id).level {
        case .off: tr("You no longer have access to my Mac.")
        case .read: tr("I have changed what you can use of my Mac (command ~/\(MacBridge.folder)/mac). Try again what you needed.")
        case .full: tr("You can now read, write and run commands on my Mac (command ~/\(MacBridge.folder)/mac). Go on with what you needed.")
        }
        t.view.send(txt: now)
    }

    private func arrived(_ n: MacNotice, _ id: String, _ new: Bool) {
        let store = AppStore.shared
        guard store.remotes[id] != nil else { return }
        notices[id] = core.notices(of: id)
        if new { store.macNotice(n, id: id) }
    }

    /// Testing only: a session with everything there is to see.
    func example(_ id: String) {
        for n in [MacNotice(kind: .write, path: NSHomeDirectory() + "/Notes/garden.md", why: "Add the new watering times"), MacNotice(kind: .blocked, path: NSHomeDirectory() + "/.config/weather/key.ini", count: 3)] { core.example(n, id) }
        notices[id] = core.notices(of: id)
    }
}

extension MacNotice {
    var symbol: String { switch kind { case .off, .blocked: "eye.slash"; case .system: "lock"; case .write: "pencil"; case .run: "terminal" } }
    var title: String {
        switch kind {
        case .off: tr("It needs to look at this Mac")
        case .blocked: tr("It wants to read")
        case .system: tr("macOS doesn’t let it read")
        case .write: tr("It wants to write")
        case .run: tr("It wants to run")
        }
    }
    var shown: String { kind == .run ? path : (path as NSString).abbreviatingWithTildeInPath }
}

/// Over the session: how much of this Mac it can use, and how many things it is missing. A click shows the same as the right panel.
struct MacAccessBadge: View {
    @Environment(AppStore.self) private var store
    let session: RemoteSession
    @State private var open = false

    var body: some View {
        let m = MacAccess.shared, level = m.rule(session.id).level, n = m.count(session.id)
        Button { open.toggle() } label: {
            HStack(spacing: sp(3)) {
                Image(systemName: level == .off ? "laptopcomputer.slash" : "laptopcomputer.and.arrow.down").font(.system(size: fs(13)))
                    .foregroundStyle(level == .full ? Color.red : level == .read ? Color.green : Color.secondary)
                if n > 0 { NoticeCount(n: n) }
            }
            .frame(minWidth: sp(24)).frame(height: sp(20)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(MacAccessBadge.text(level, n)).accessibilityLabel(MacAccessBadge.text(level, n))
        .explains("mac-access")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: sp(8)) {
                Text("Access to this Mac").font(.system(size: fs(13.5), weight: .semibold))
                MacAccessContent(session: session)
            }
            .padding(sp(14)).frame(width: 300 * CGFloat(AppStore.shared.panelScale)).environment(store)
        }
    }
    static func text(_ level: MacAccessLevel, _ n: Int) -> String {
        (level == .off ? tr("This session can’t see this Mac") : level == .read ? tr("This session can read this Mac") : tr("This session has the same permissions as one on this Mac"))
            + (n == 0 ? "" : "\n" + (n == 1 ? tr("It is missing 1 thing") : tr("It is missing \(n) things")))
    }
}

struct NoticeCount: View {
    let n: Int
    var body: some View {
        Text(verbatim: "\(n)").font(.system(size: fs(10.5), weight: .bold)).monospacedDigit().foregroundStyle(.white)
            .padding(.horizontal, sp(4.5)).padding(.vertical, sp(1)).background(Capsule().fill(Color.orange)).fixedSize()
            .help(n == 1 ? tr("It is missing 1 thing") : tr("It is missing \(n) things"))
    }
}

/// What can be done about something a session asked for: the permission that is enough for it, and no other.
struct MacNoticeButtons: View {
    let n: MacNotice
    let session: RemoteSession
    /// Over the session: what is allowed is also written in its prompt.
    var tells = false

    private func then(_ change: () -> Void) {
        change()
        if tells { MacAccess.shared.tell(session.id, quietly: true) }
    }

    var body: some View {
        let m = MacAccess.shared, id = session.id
        switch n.kind {
        case .off: Button("Let it read") { then { m.choose(.read, for: id, host: session.host) } }.buttonStyle(.borderedProminent)
        case .blocked, .write:
            Button("Allow") { then { m.allow(n, for: id) } }.buttonStyle(.borderedProminent)
            Menu("") { Button(tr("Allow all of “\((n.shown as NSString).deletingLastPathComponent)”")) { then { m.allow(n, for: id, folder: true) } } }
                .menuStyle(.borderlessButton).fixedSize()
        case .run:
            if n.whole {
                Button("Allow once") { then { m.allowOnce(n, for: id) } }.buttonStyle(.borderedProminent)
                    .help("Only this command, one time. Everything else stays as it is")
            }
            Button("Same as local…") { then { m.choose(.full, for: id, host: session.host) } }
                .help("Any command, and to read, change and delete anything, until you turn it off. It asks first")
        case .system: EmptyView()
        }
    }
}

/// Over the session: what it needs from this Mac, where you are reading that it needs it.
struct MacNoticeBanner: View {
    @Environment(AppStore.self) private var store
    let session: RemoteSession

    var body: some View {
        let m = MacAccess.shared, id = session.id
        if let n = m.top(id) {
            box(.orange, n.symbol) {
                Text(verbatim: n.title + (m.count(id) > 1 ? " · " + tr("\(m.count(id) - 1) more in the right panel") : "")).font(.system(size: fs(13.5), weight: .semibold))
                if !n.path.isEmpty {
                    // What can be allowed from here is read whole.
                    Text(verbatim: n.shown).font(.system(size: fs(13), design: .monospaced)).lineLimit(n.whole ? nil : 3).truncationMode(.middle).textSelection(.enabled).help(n.path)
                }
                if !n.why.isEmpty { Text(verbatim: "“\(n.why)”").font(.system(size: fs(13))).foregroundStyle(.secondary).lineLimit(3).help(n.why) }
            } buttons: {
                MacNoticeButtons(n: n, session: session, tells: true)
                if n.kind != .system {
                    Button("Continue on This Mac") { store.continueHere(session) }
                        .help("The conversation goes on in a session of this Mac, which can do it without this permission")
                }
            }
        } else if m.changed.contains(id), m.rule(id).level != .off || m.onceIsWaiting(id) {
            box(.green, "checkmark.circle.fill") {
                Text("Its access to this Mac has changed").font(.system(size: fs(13.5), weight: .semibold))
                Text("It doesn’t know yet. If you have something written in its prompt, send it or delete it first.").font(.system(size: fs(13))).foregroundStyle(.secondary)
            } buttons: {
                Button("Tell the session") { m.tell(id) }.help("Writes in its prompt that its access has changed, without sending it")
            }
        }
    }

    private func box(_ color: Color, _ symbol: String, @ViewBuilder _ text: () -> some View, @ViewBuilder buttons: () -> some View) -> some View {
        HStack(alignment: .center, spacing: sp(10)) {
            Image(systemName: symbol).foregroundStyle(color).font(.system(size: fs(16)))
            VStack(alignment: .leading, spacing: sp(2)) { text() }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: sp(8))
            HStack(spacing: sp(6)) {
                buttons().controlSize(.large).font(.system(size: fs(13), weight: .medium))
                Button { MacAccess.shared.close(session.id) } label: { Image(systemName: "xmark").font(.system(size: fs(12))) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Close").accessibilityLabel("Close")
            }
            .fixedSize()
        }
        .padding(.horizontal, sp(12)).padding(.vertical, sp(8))
        .background(color.opacity(0.13))
    }
}

/// The card of the right panel.
struct MacAccessContent: View {
    @Environment(AppStore.self) private var store
    let session: RemoteSession

    private var id: String { session.id }

    var body: some View {
        let m = MacAccess.shared, rule = m.rule(id), up = m.connected.contains(session.host), open = store.terminals[id]?.running == true
        VStack(alignment: .leading, spacing: sp(8)) {
            Picker("", selection: Binding(get: { rule.level }, set: { m.choose($0, for: id, host: session.host) })) {
                Text("Off").tag(MacAccessLevel.off)
                Text("Read").tag(MacAccessLevel.read)
                Text("Same as local").tag(MacAccessLevel.full)
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.large)
            HStack(spacing: sp(5)) {
                Circle().fill(up ? Color.green : open ? Color.orange : Color.gray).frame(width: 7, height: 7)
                Text(up ? tr("Connected with \(session.host)") : open ? tr("Connecting with \(session.host)…") : tr("The session is not open here"))
            }
            .font(.system(size: fs(12.5))).foregroundStyle(.secondary)
            table(rule)
            let list = m.notices[id] ?? []
            if !list.isEmpty {
                Label(list.count == 1 ? tr("It is missing 1 thing") : tr("It is missing \(list.count) things"), systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: fs(13), weight: .semibold)).foregroundStyle(.orange)
                ForEach(list) { notice($0) }
            }
            if !rule.readable.isEmpty || !rule.writable.isEmpty {
                HStack {
                    Text(rule.readable.count + rule.writable.count == 1 ? tr("1 allowed apart") : tr("\(rule.readable.count + rule.writable.count) allowed apart"))
                        .font(.system(size: fs(12.5))).foregroundStyle(.secondary)
                        .help((rule.readable.map { tr("Read: \($0)") } + rule.writable.map { tr("Write: \($0)") }).joined(separator: "\n"))
                    Spacer()
                    Button("Take back") { m.takeBack(id) }.controlSize(.large)
                }
            }
            if let s = ServerSetup.report(id) { taken(s) }
            if let n = m.brought[session.project] {
                Text(n == 1 ? tr("1 note of Claude’s memory came back") : tr("\(n) notes of Claude’s memory came back")).font(.system(size: fs(12.5))).foregroundStyle(.secondary)
            }
            if m.changed.contains(id), open {
                Button { m.tell(id) } label: { Label("Tell the session", systemImage: "text.insert").font(.system(size: fs(13))) }
                    .buttonStyle(.bordered).controlSize(.large)
                    .help("Writes in its prompt that its access has changed, without sending it")
            }
        }
    }

    /// What the session found on the server when it started.
    @ViewBuilder private func taken(_ s: ServerSetup.Report) -> some View {
        Divider()
        VStack(alignment: .leading, spacing: sp(3)) {
            if let b = s.cloned { fact(tr("Project cloned (\(b))"), "checkmark.circle") }
            if let n = s.notCloned { fact(tr("Not cloned: \(n)."), "exclamationmark.circle", true) }
            if s.cloned != nil, s.uncommitted + s.unpushed > 0 {
                fact(tr("Not there: \(s.uncommitted) files uncommitted and \(s.unpushed) commits unpushed on this Mac"), "exclamationmark.circle", true)
            }
            if s.copied != nil { fact(tr("With your rules, your skills and \(s.memories) notes of memory"), "checkmark.circle") }
            if !s.kept.isEmpty { fact(tr("\(s.kept.count) files left as they were there"), "info.circle").help(tr("They are newer there, or were edited there:") + "\n" + s.kept.joined(separator: "\n")) }
            if !s.keys.isEmpty { fact(tr("\(s.keys.count) files not taken: they may hold keys"), "info.circle").help(s.keys.joined(separator: "\n")) }
            if let f = s.failed { fact(f, "exclamationmark.circle", true) }
        }
    }
    private func fact(_ t: String, _ symbol: String, _ warns: Bool = false) -> some View {
        Label { Text(verbatim: t).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: symbol).foregroundStyle(warns ? Color.orange : Color.secondary) }
            .font(.system(size: fs(12.5))).foregroundStyle(.secondary)
    }

    private func table(_ rule: MacAccessRule) -> some View {
        let read = rule.level != .off, full = rule.level == .full
        return Grid(alignment: .leading, horizontalSpacing: sp(10), verticalSpacing: sp(3)) {
            GridRow {
                Text(verbatim: "")
                Text("Local").gridColumnAlignment(.center)
                Text("This session").gridColumnAlignment(.center)
            }
            .font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary)
            line("Read your files", read)
            line("Read keys and app data", full, partly: !rule.readable.isEmpty)
            line("Write and delete", full, partly: !rule.writable.isEmpty)
            line("Run commands on the Mac", full)
            line("Use your Chrome", false)
                .help("Only if you start Claude there with --chrome")
        }
        .font(.system(size: fs(13)))
        .help("Local: what an agent can do in a session on this Mac, asking first or not according to its mode.")
    }

    private func line(_ name: LocalizedStringKey, _ on: Bool, partly: Bool = false) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "checkmark").foregroundStyle(.secondary).accessibilityLabel(Text("Yes"))
            Image(systemName: on ? "checkmark" : partly ? "circle.lefthalf.filled" : "minus")
                .foregroundStyle(on ? Color.green : partly ? Color.orange : Color.secondary.opacity(0.6))
                .accessibilityLabel(on ? Text("Yes") : partly ? Text("In part") : Text("No"))
        }
    }

    private func notice(_ n: MacNotice) -> some View {
        let m = MacAccess.shared
        return VStack(alignment: .leading, spacing: sp(3)) {
            HStack(spacing: sp(5)) {
                Image(systemName: n.symbol).font(.system(size: fs(12)))
                Text(verbatim: n.title + (n.count > 1 ? " · ×\(n.count)" : "")).font(.system(size: fs(13), weight: .medium))
            }
            if !n.path.isEmpty {
                Text(verbatim: n.shown).font(.system(size: fs(12.5), design: .monospaced))
                    .lineLimit(n.whole ? nil : 3).truncationMode(.middle).textSelection(.enabled).help(n.path)
            }
            if !n.why.isEmpty { Text(verbatim: "“\(n.why)”").font(.system(size: fs(12.5))).foregroundStyle(.secondary).lineLimit(4).help(n.why) }
            // In a narrow panel, one under another.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: sp(8)) { MacNoticeButtons(n: n, session: session); Spacer(minLength: 0); Button("Ignore") { m.ignore(n, for: id) } }
                VStack(alignment: .leading, spacing: sp(6)) { MacNoticeButtons(n: n, session: session); Button("Ignore") { m.ignore(n, for: id) } }
            }
            .controlSize(.large).font(.system(size: fs(13), weight: .medium)).padding(.top, sp(5))
        }
        .padding(sp(10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: rad(6)).fill(Color.orange.opacity(0.10)))
    }
}
