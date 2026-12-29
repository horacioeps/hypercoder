import AppKit
import Network
import SwiftUI

/// The connection of a session on a server: whether it is lost, and how the session was found on coming back.
/// The terminal's own script says so in marks that travel as titles («hc-link|…»), which are never shown.
struct RemoteLink: Equatable {
    enum Phase: Equatable {
        /// Not connected yet. `expected`: it was open when Hypercoder quit, so it should still be alive there.
        case connecting(expected: Bool)
        case on
        case lost(since: Date, reason: String, before: Bool)
    }
    enum News: Equatable {
        /// It went on there all the time.
        case fine(away: TimeInterval?)
        /// Its program was no longer running: the conversation was opened again.
        case resumed(restarted: Bool, wasWorking: Bool)
        /// Neither the program nor a saved conversation.
        case gone
        var isProblem: Bool { if case .fine = self { false } else { true } }
    }
    var phase = Phase.connecting(expected: false)
    var news: News?
    var newsAt = Date()
    var wasWorking = false
    /// You have been told that it is taking long.
    var told = false

    static let mark = "hc-link|"

    /// What a mark changes. `working`: what it was doing until now.
    mutating func take(_ title: String, working: Bool, now: Date = Date()) {
        let f = title.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard f.count > 1 else { return }
        if f[1] == "lost" {
            let why = f.count > 2 ? f[2] : ""
            switch phase {
            case .lost(let since, _, let before): phase = .lost(since: since, reason: why, before: before)
            case .on: phase = .lost(since: now, reason: why, before: true); wasWorking = working; news = nil
            case .connecting(let expected): phase = .lost(since: now, reason: why, before: expected)
            }
            return
        }
        var away: TimeInterval?, before = false
        switch phase {
        case .lost(let since, _, let b): (away, before) = (now.timeIntervalSince(since), b)
        case .connecting(let expected): before = expected
        case .on: break
        }
        phase = .on
        newsAt = now
        switch f[1] {
        case "alive": news = before || away != nil ? .fine(away: away) : nil
        case "resumed":
            let up = f.count > 2 ? Double(f[2]) : nil
            news = before ? .resumed(restarted: up.map { $0 < max(away ?? 0, 0) + 600 } ?? false, wasWorking: wasWorking) : nil
        case "new": news = before && away != nil ? .gone : nil
        default: break
        }
        wasWorking = false
    }

    /// What ssh said, in plain words.
    static func reason(_ s: String) -> String {
        let l = s.lowercased()
        func has(_ w: String...) -> Bool { w.contains { l.contains($0) } }
        if has("permission denied", "too many authentication") { return tr("The server did not accept your key or password.") }
        if has("host key verification", "identification has changed") { return tr("The server's identity is not the one this Mac knows. Check it before connecting.") }
        if has("could not resolve", "nodename nor servname") { return tr("The server's address was not found: there is no network, or it needs a VPN.") }
        if has("network is unreachable", "no route to host", "network is down") { return tr("There is no network, or it needs a VPN.") }
        if has("connection refused") { return tr("The server is on but does not accept connections.") }
        if has("timed out", "timeout", "not responding") { return tr("The server does not answer. It may be off, or need a VPN.") }
        return s.isEmpty ? tr("The connection was cut.") : s
    }
}

@MainActor @Observable
final class RemoteLinks {
    static let shared = RemoteLinks()
    private(set) var all: [String: RemoteLink] = [:]
    @ObservationIgnored private var sleptAt: Date?
    @ObservationIgnored private var monitor: NWPathMonitor?

    func isLost(_ id: String) -> Bool { if case .lost = all[id]?.phase { true } else { false } }

    func opening(_ id: String, expected: Bool) { all[id] = RemoteLink(phase: .connecting(expected: expected)) }
    func closed(_ id: String) { all[id] = nil }
    func dismiss(_ id: String) { all[id]?.news = nil }

    func take(_ title: String, _ t: TerminalSession, working: Bool) {
        guard let r = t.remote else { return }
        var l = all[r.id] ?? RemoteLink()
        l.take(title, working: working)
        if let n = l.news, n.isProblem {
            AppStore.shared.linkNotice(r, tr("It was not running on \(r.host) any more. Open it to choose what to do."))
        } else if l.news != nil, l.told { AppStore.shared.linkNotice(r, tr("Connected again with \(r.host). The session went on there.")) }
        if l.phase == .on { l.told = false }
        all[r.id] = l
    }

    /// Every few seconds: says once that it is taking long, and takes away the good news.
    func tick(now: Date = Date()) {
        for (id, l) in all {
            if case .lost(let since, let why, _) = l.phase, !l.told, now.timeIntervalSince(since) > 120, let r = AppStore.shared.remotes[id] {
                all[id]?.told = true
                AppStore.shared.linkNotice(r, tr("No connection with \(r.host). Hypercoder keeps trying.") + " " + RemoteLink.reason(why))
            }
            if case .fine = l.news, now.timeIntervalSince(l.newsAt) > 60 { all[id]?.news = nil }
        }
    }

    // MARK: The Mac comes back

    func watch() {
        let c = NSWorkspace.shared.notificationCenter
        c.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { RemoteLinks.shared.sleptAt = Date() } }
        c.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let s = RemoteLinks.shared
                // After a while asleep the connections are dead, but ssh takes most of a minute to notice.
                let long = s.sleptAt.map { Date().timeIntervalSince($0) > 60 } ?? true
                s.sleptAt = nil
                s.retry(all: long)
            }
        }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { p in
            guard p.status == .satisfied else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { RemoteLinks.shared.retry(all: false) } }
        }
        m.start(queue: .global(qos: .utility))
        monitor = m
    }

    /// Connects now instead of waiting. `all`: also the ones that seem connected; the session there doesn't notice.
    func retry(all every: Bool) {
        for t in AppStore.shared.terminals.values where t.running && t.remote?.isCloud == false && (every || isLost(t.sessionId)) { retry(t) }
    }
    func retry(_ t: TerminalSession) {
        let shell = t.pid
        guard shell > 0 else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            // The connection or the wait between two attempts: on ending, the script tries again.
            for name in ["ssh", "sleep"] {
                guard let o = ServerFiles.program("/usr/bin/pgrep", ["-P", "\(shell)", "-x", name]) else { continue }
                for p in String(decoding: o, as: UTF8.self).split(separator: "\n").compactMap({ Int32($0) }) where p > 1 { kill(p, SIGTERM) }
            }
        }
    }
}

/// Over the terminal: how the connection is and what can be done.
struct LinkBanner: View {
    @Environment(AppStore.self) private var store
    let session: TerminalSession

    var body: some View {
        if let r = session.remote, session.running, let l = RemoteLinks.shared.all[r.id] {
            if case .lost(let since, let why, let before) = l.phase {
                box(.orange, "wifi.slash",
                    before ? tr("Connection lost with \(r.host) at \(since.formatted(date: .omitted, time: .shortened))") : tr("No connection with \(r.host) yet"),
                    RemoteLink.reason(why) + " " + (before ? tr("Hypercoder keeps trying. The session should go on there meanwhile.") : tr("Hypercoder keeps trying."))) {
                    Button("Try Now") { RemoteLinks.shared.retry(session) }
                    Button("Stop Trying") { store.stop(r.id) }
                }
            } else if let n = l.news {
                switch n {
                case .fine(let away):
                    box(.green, "checkmark.circle.fill", tr("Connected again with \(r.host)"),
                        (away.map { $0 >= 60 ? tr("After \(Int($0 / 60)) min without connection.") + " " : "" } ?? "") + tr("The session went on there without problems.") + " " + doing) { ok(r.id) }
                case .resumed(let restarted, let wasWorking):
                    box(.orange, "exclamationmark.triangle.fill", tr("Connected again with \(r.host), but the session had stopped"),
                        (restarted ? tr("The server restarted.") : tr("Its program was no longer running there.")) + " " + tr("The conversation is saved and has been opened again.")
                            + (wasWorking ? " " + tr("It was working when the connection was lost, so that work may be half done.") : "")) {
                        Button("Ask It to Go On") { store.goOn(session); RemoteLinks.shared.dismiss(r.id) }
                            .help("Asks it to check what was left half done and to go on")
                        Button("Start from Scratch") { store.startAgain(r) }.help("Opens a new session on the same server. This one stays in the list")
                        ok(r.id)
                    }
                case .gone:
                    box(.orange, "exclamationmark.triangle.fill", tr("Connected again with \(r.host), but the session was not there"),
                        tr("It had no saved conversation, so this one starts empty. The files in its folder are still there.")) { ok(r.id) }
                }
            }
        }
    }

    private var doing: String {
        switch session.liveInfo.status {
        case "busy": tr("It is working.")
        case "waiting": tr("It is waiting for you.")
        default: tr("It is not working now.")
        }
    }
    private func ok(_ id: String) -> some View { Button("OK") { RemoteLinks.shared.dismiss(id) } }

    private func box(_ color: Color, _ symbol: String, _ title: String, _ text: String, @ViewBuilder _ buttons: () -> some View) -> some View {
        HStack(alignment: .center, spacing: sp(10)) {
            Image(systemName: symbol).foregroundStyle(color).font(.system(size: fs(14)))
            VStack(alignment: .leading, spacing: sp(2)) {
                Text(verbatim: title).font(.system(size: fs(12.5), weight: .semibold))
                Text(verbatim: text).font(.system(size: fs(11.5))).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: sp(8))
            HStack(spacing: sp(6)) { buttons() }.fixedSize()
        }
        .padding(.horizontal, sp(12)).padding(.vertical, sp(8))
        .background(color.opacity(0.13))
    }
}
