import Foundation
import Network
import SwiftUI

/// The connection with Hypercoder on the Mac, and what it has said.
@MainActor
@Observable
final class MacLink {
    enum Status: Equatable { case resting, connecting, connected, unreachable, refused }

    private(set) var pairing = PairingStore.load()
    private(set) var status = Status.resting
    private(set) var home: PhoneHome?
    private(set) var rows: [String: [PhoneSession]] = [:]
    private(set) var chat: PhoneChat?
    private(set) var messages: [PhoneMessage] = []
    /// Session in front.
    var selected: String? { didSet { if selected != oldValue { chat = nil; messages = []; watch() } } }
    /// Also what its terminal shows.
    var showsScreen = false { didSet { if showsScreen != oldValue { watch() } } }
    /// Written and not sent, by session.
    var drafts: [String: String] = [:]
    var listed: String? { didSet { if listed != oldValue { list() } } }

    @ObservationIgnored private var connection: NWConnection?
    @ObservationIgnored private var attempts: [NWConnection] = []
    @ObservationIgnored private var replies: [Int: (PhoneReply) -> Void] = [:]
    @ObservationIgnored private var n = 0
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var active = false
    /// Changes with each attempt, so that what is left of an old one is ignored.
    @ObservationIgnored private var round = 0
    /// Ids that became another, so that the screen of a new session stays the same.
    @ObservationIgnored private var firstIds: [String: String] = [:]

    func stable(_ id: String) -> String { firstIds[id] ?? id }

    /// What is known of a session, from wherever it is.
    func session(_ id: String) -> PhoneSession? {
        if let s = chat?.session, s.id == id { return s }
        return home?.open.first { $0.id == id } ?? rows.values.lazy.flatMap { $0 }.first { $0.id == id }
    }

    // MARK: Pairing

    func pair(_ p: PhonePairing) -> Bool {
        guard PairingStore.save(p) else { return false }
        drop()
        pairing = p
        failures = 0
        connect()
        return true
    }

    func forget() {
        PairingStore.save(nil)
        drop()
        pairing = nil; home = nil; rows = [:]; selected = nil; listed = nil; drafts = [:]; status = .resting
    }

    // MARK: Connecting

    func wake() {
        active = true
        guard connection == nil, attempts.isEmpty else { return }
        failures = 0
        connect()
    }

    func rest() { active = false; drop(); if pairing != nil { status = .resting } }

    func retry() { drop(); failures = 0; connect() }

    private func drop() {
        round += 1
        connection?.cancel(); connection = nil
        attempts.forEach { $0.cancel() }; attempts = []
        let waiting = replies.values
        replies = [:]
        waiting.forEach { $0(PhoneReply(n: 0, error: "The connection was cut. Check whether it arrived before sending it again.")) }
    }

    /// Tries every address of the Mac at once and keeps the first that answers with the right key.
    private func connect() {
        guard active, let p = pairing else { return }
        round += 1
        let mine = round
        if status != .unreachable, status != .refused { status = .connecting }
        var refused = false
        for host in p.hosts {
            guard let to = PhoneLink.endpoint(host, port: p.port) else { continue }
            let c = NWConnection(to: to, using: PhoneLink.parameters(keys: [(p.id, p.key)]))
            attempts.append(c)
            c.stateUpdateHandler = { [weak self, weak c] s in
                MainActor.assumeIsolated {
                    guard let self, let c, self.round == mine else { return }
                    switch s {
                    case .ready: self.won(c)
                    case .waiting(let e), .failed(let e):
                        if case .tls = e { refused = true }
                        if self.connection === c { self.lost() } else {
                            c.cancel()
                            self.attempts.removeAll { $0 === c }
                            if self.attempts.isEmpty, self.connection == nil { self.lost(refused: refused) }
                        }
                    default: break
                    }
                }
            }
            c.start(queue: .main)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak self] in
            MainActor.assumeIsolated { if let self, self.round == mine, self.connection == nil, !self.attempts.isEmpty { self.lost(refused: refused) } }
        }
    }

    private func won(_ c: NWConnection) {
        guard connection == nil else { c.cancel(); return }
        connection = c
        for a in attempts where a !== c { a.cancel() }
        attempts = []
        let mine = round
        PhoneLink.read(c, PhoneEvent.self, each: { [weak self] e in MainActor.assumeIsolated { if let self, self.round == mine { self.take(e) } } },
                       end: { [weak self] in MainActor.assumeIsolated { if let self, self.round == mine { self.lost() } } })
        var hello = PhoneRequest(op: .hello)
        hello.version = PhoneLink.version
        hello.device = pairing?.id
        hello.name = UIDevice.current.name
        Task {
            let r = await ask(hello)
            guard self.round == mine else { return }
            if let e = r.error { self.versionProblem = e; self.lost(); return }
            self.versionProblem = nil
            if let id = r.id, let key = r.key, var p = self.pairing {
                // The key of the code was only to ask for this one.
                p.id = id; p.key = key
                guard PairingStore.save(p) else { self.versionProblem = "The key could not be saved on this device."; self.lost(); return }
                self.pairing = p
                self.drop()
                self.connect()
                return
            }
            self.failures = 0
            self.status = .connected
            self.watch()
            self.list()
        }
    }
    private(set) var versionProblem: String?

    private func lost(refused: Bool = false) {
        drop()
        failures += 1
        guard active, pairing != nil else { return }
        // The first cut, usually when coming back to the app, is mended before saying anything.
        status = refused ? .refused : failures > 1 ? .unreachable : .connecting
        let mine = round
        DispatchQueue.main.asyncAfter(deadline: .now() + [0.3, 1, 2, 4, 8][min(failures - 1, 4)]) { [weak self] in
            MainActor.assumeIsolated { if let self, self.round == mine, self.connection == nil { self.connect() } }
        }
    }

    // MARK: Talking

    private func take(_ e: PhoneEvent) {
        if let h = e.home {
            home = h
            // Its addresses change: another network, Tailscale just installed…
            if var p = pairing, !h.hosts.isEmpty, p.hosts != h.hosts || p.mac != h.mac {
                p.hosts = h.hosts; p.mac = h.mac
                if PairingStore.save(p) { pairing = p }
            }
        }
        if let r = e.rows { rows[r.project] = r.sessions }
        if let c = e.chat, c.session.id == selected {
            messages = c.messages(after: messages)
            chat = c
        }
        if let m = e.moved {
            firstIds[m.to] = stable(m.from)
            if let d = drafts.removeValue(forKey: m.from) { drafts[m.to] = d }
            if selected == m.from { selected = m.to }
        }
        if let r = e.reply { replies.removeValue(forKey: r.n)?(r) }
    }

    func ask(_ request: PhoneRequest) async -> PhoneReply {
        guard let c = connection else { return PhoneReply(n: 0, error: "Not connected to your Mac.") }
        n += 1
        var r = request
        r.n = n
        guard let d = PhoneLink.frame(r) else { return PhoneReply(n: n, error: "It is too big to send.") }
        return await withCheckedContinuation { k in
            replies[r.n] = { k.resume(returning: $0) }
            c.send(content: d, completion: .contentProcessed { [weak self] error in
                guard error != nil else { return }
                MainActor.assumeIsolated { if let self, self.connection === c { self.lost() } }
            })
        }
    }

    private func watch() {
        guard status == .connected else { return }
        var r = PhoneRequest(op: .watch)
        r.session = selected
        r.screen = showsScreen
        // The Mac sends the conversation whole after this.
        Task { _ = await ask(r) }
    }

    private func list() {
        guard status == .connected else { return }
        var r = PhoneRequest(op: .list)
        r.project = listed
        Task { _ = await ask(r) }
    }

    func send(_ text: String, image: Data?, to id: String, force: Bool) async -> PhoneReply {
        var r = PhoneRequest(op: .send)
        r.session = id; r.text = text; r.image = image; r.force = force
        return await ask(r)
    }

    func answer(_ option: String, to prompt: PhonePrompt, in id: String) async -> PhoneReply {
        var r = PhoneRequest(op: .answer)
        r.session = id; r.prompt = prompt; r.option = option
        return await ask(r)
    }

    func press(_ key: PhoneKey, in id: String) async -> PhoneReply {
        var r = PhoneRequest(op: .key)
        r.session = id; r.key = key
        return await ask(r)
    }

    func stop(_ id: String) async -> PhoneReply {
        var r = PhoneRequest(op: .stop)
        r.session = id
        return await ask(r)
    }

    func create(_ agent: String, project: String, host: String?) async -> PhoneReply {
        var r = PhoneRequest(op: .create)
        r.agent = agent; r.project = project; r.host = host
        return await ask(r)
    }
}
