import AppKit
import Foundation
import Network
import Security
import SystemConfiguration

/// An iPhone or iPad that can use the sessions of this Mac.
struct PairedPhone: Codable, Identifiable, Equatable {
    let id: String
    let key: Data
    /// Empty until it connects for the first time.
    var name = ""
    let added: Date
    /// The QR code it came from, until it connects with its own key.
    var code: String?
    var isPending: Bool { name.isEmpty }
}

/// The paired devices, with their keys, in the Keychain of this Mac.
enum PhoneKeys {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                               kSecAttrService as String: "Hypercoder iPhone and iPad", kSecAttrAccount as String: "devices"]

    static func load() -> [PairedPhone] {
        // Copies under test never touch the Keychain.
        guard !DebugSnapshot.isOn else { return [] }
        var out: CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return [] }
        return (try? JSONDecoder().decode([PairedPhone].self, from: d)) ?? []
    }

    /// False: it couldn't be saved.
    static func save(_ phones: [PairedPhone]) -> Bool {
        guard !DebugSnapshot.isOn else { return true }
        guard !phones.isEmpty else { let s = SecItemDelete(query as CFDictionary); return s == errSecSuccess || s == errSecItemNotFound }
        guard let d = try? JSONEncoder().encode(phones) else { return false }
        let changed = SecItemUpdate(query as CFDictionary, [kSecValueData as String: d] as CFDictionary)
        guard changed == errSecItemNotFound else { return changed == errSecSuccess }
        return SecItemAdd(query.merging([kSecValueData as String: d]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}

enum PhoneRules {
    enum Arrival: Equatable { case unknown, known, given(PairedPhone) }

    /// A device says hello. With the key of a QR code it is given its own; with its own for the first time, the code stops working.
    static func arrive(_ id: String, name: String, in phones: inout [PairedPhone], now: Date = Date()) -> Arrival {
        guard let i = current(phones, now: now).first(where: { $0.id == id }).flatMap({ p in phones.firstIndex { $0.id == p.id } }) else { return .unknown }
        if phones[i].isPending, phones[i].code == nil {
            let own = PairedPhone(id: UUID().uuidString.lowercased(), key: PhoneLink.newKey(), added: phones[i].added, code: id)
            phones.append(own)
            return .given(own)
        }
        phones[i].name = name
        if let code = phones[i].code {
            phones[i].code = nil
            phones.removeAll { $0.id == code || $0.code == code }
        }
        return .known
    }

    /// A code nobody used stops being valid.
    static let pairingMinutes = 10.0

    static func current(_ phones: [PairedPhone], now: Date = Date()) -> [PairedPhone] {
        phones.filter { !$0.isPending || now.timeIntervalSince($0.added) < pairingMinutes * 60 }
    }

    /// The addresses given out by Tailscale (100.64.0.0/10), which reach this Mac from anywhere.
    static func isTailscale(_ ip: String) -> Bool {
        let p = ip.split(separator: ".").compactMap { Int($0) }
        return p.count == 4 && p[0] == 100 && (64...127).contains(p[1])
    }

    /// Whether the phone was looking at the same question that is on screen now.
    static func same(_ a: PhonePrompt?, _ b: PhonePrompt?) -> Bool { a != nil && a == b }
}

/// What the iPhone and iPad app connects to. Off until you turn it on, and it only listens while there is a device to talk to.
@MainActor
@Observable
final class PhoneServer {
    static let shared = PhoneServer()

    var isOn = UserDefaults.standard.bool(forKey: "phoneLink") {
        didSet { if isOn != oldValue { UserDefaults.standard.set(isOn, forKey: "phoneLink"); if isOn { load() }; restart() } }
    }
    private(set) var phones: [PairedPhone] = []
    private(set) var pairing: PhonePairing?
    /// Why it isn't listening.
    private(set) var problem: String?
    private(set) var connected: Set<String> = []

    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var clients: [ObjectIdentifier: PhoneClient] = [:]
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var hosts: [String] = []
    private var port: UInt16 { ProcessInfo.processInfo.environment["HYPERCODER_PHONE_PORT"].flatMap(UInt16.init) ?? PhoneLink.defaultPort }

    func start() {
        if isOn { load(); restart() }
    }

    private func load() { phones = PhoneRules.current(PhoneKeys.load()) }

    // MARK: Devices

    /// A code for one more device.
    func pair() {
        isOn = true
        forgetPending()
        let phone = PairedPhone(id: UUID().uuidString.lowercased(), key: PhoneLink.newKey(), added: Date())
        guard keep(phones + [phone]) else { return }
        pairing = PhonePairing(id: phone.id, key: phone.key, mac: Self.macName, hosts: Self.addresses(), port: port)
        restart()
    }

    func cancelPairing() {
        guard pairing != nil else { return }
        pairing = nil
        forgetPending()
        restart()
    }

    func remove(_ p: PairedPhone) {
        guard keep(phones.filter { $0.id != p.id }) else { return }
        if pairing?.id == p.id { pairing = nil }
        for c in clients.values where c.phone == p.id { c.close() }
        restart()
    }

    private func forgetPending() { if phones.contains(where: \.isPending) { _ = keep(phones.filter { !$0.isPending }) } }

    private func keep(_ list: [PairedPhone]) -> Bool {
        guard PhoneKeys.save(list) else { problem = tr("The Keychain of this Mac didn’t let Hypercoder save the device."); return false }
        phones = list
        return true
    }

    // MARK: Listening

    /// Its keys can't change while it listens, so each change starts it again. Whoever is connected stays, unless it is turned off.
    private func restart() {
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        problem = nil
        guard isOn, !phones.isEmpty else { for c in clients.values { c.close() }; return }
        let parameters = PhoneLink.parameters(keys: phones.map { ($0.id, $0.key) })
        parameters.allowLocalEndpointReuse = true
        guard let p = NWEndpoint.Port(rawValue: port), let l = try? NWListener(using: parameters, on: p) else { problem = tr("Hypercoder can’t listen on port \(String(port))."); return }
        l.newConnectionHandler = { c in MainActor.assumeIsolated { PhoneServer.shared.accept(c) } }
        l.stateUpdateHandler = { [weak l] state in
            MainActor.assumeIsolated {
                let s = PhoneServer.shared
                guard let l, s.listener === l else { return }
                switch state {
                case .ready: s.problem = nil
                case .failed(let e), .waiting(let e):
                    s.problem = tr("Hypercoder can’t listen on port \(String(s.port)).") + " " + e.localizedDescription
                    if case .failed = state { DispatchQueue.main.asyncAfter(deadline: .now() + 5) { MainActor.assumeIsolated { if s.listener === l { s.restart() } } } }
                default: break
                }
            }
        }
        listener = l
        l.start(queue: .main)
    }

    private func accept(_ c: NWConnection) {
        // Those that haven't shown a key yet: few at a time.
        guard clients.values.filter({ $0.phone == nil }).count < 8 else { c.cancel(); return }
        let client = PhoneClient(c)
        clients[ObjectIdentifier(client)] = client
        client.start()
    }

    fileprivate func ended(_ c: PhoneClient) {
        clients[ObjectIdentifier(c)] = nil
        updateConnected()
    }

    private func updateConnected() {
        let now = Set(clients.values.compactMap(\.phone))
        if now != connected { connected = now }
    }

    fileprivate func arrived(_ id: String, name: String) -> PhoneRules.Arrival {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        var list = phones
        let a = PhoneRules.arrive(id, name: name.isEmpty ? "iPhone" : name, in: &list)
        guard a != .unknown else { return a }
        let keys = list.map(\.id) != phones.map(\.id)
        if list != phones { guard keep(list) else { return .unknown } }
        if let p = pairing, !list.contains(where: { $0.id == p.id }) { pairing = nil }
        if keys { restart() }
        DispatchQueue.main.async { MainActor.assumeIsolated { self.updateConnected() } }
        return a
    }

    // MARK: From the rest of the app

    /// A phone has this session in front.
    func isWatching(_ id: String) -> Bool { clients.values.contains { $0.watched == id } }

    func moved(_ old: String, to new: String) { for c in clients.values { c.moved(old, to: new) } }

    /// With every refresh of the app (0.5 s).
    func tick() {
        ticks += 1
        if ticks % 20 == 0, phones.contains(where: \.isPending), PhoneRules.current(phones).count != phones.count { cancelPairing(); forgetPending() }
        if ticks % 10 == 5 { PhoneTunnel.shared.tick(wanted: listener != nil, port: port) }
        let ready = clients.values.filter { $0.phone != nil }
        guard !ready.isEmpty else { return }
        if ticks % 60 == 1 || hosts.isEmpty { hosts = Self.addresses() }
        let home = ticks % 2 == 0 ? AppStore.shared.phoneHome(mac: Self.macName, hosts: hosts) : nil
        for c in ready { c.update(home) }
    }

    // MARK: This Mac

    static var macName: String { SCDynamicStoreCopyComputerName(nil, nil).map { $0 as String } ?? "Mac" }

    /// Its name on the local network and its IPv4 addresses, Tailscale's first.
    static func addresses() -> [String] {
        var ips: [String] = []
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var p = list
        while let i = p?.pointee {
            p = i.ifa_next
            guard let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), i.ifa_flags & UInt32(IFF_UP) != 0, i.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host), name = String(cString: i.ifa_name)
            // Wi-Fi and cable, or Tailscale; not the ones of virtual machines or of other VPN.
            if !ip.hasPrefix("169.254."), name.hasPrefix("en") || PhoneRules.isTailscale(ip) { ips.append(ip) }
        }
        let local = SCDynamicStoreCopyLocalHostName(nil).map { [$0 as String + ".local"] } ?? []
        return ips.filter(PhoneRules.isTailscale) + local + ips.filter { !PhoneRules.isTailscale($0) } + [PhoneTunnel.shared.address].compactMap { $0 }.map { "\($0):\(PhoneRelay.publicPort)" }
    }
}

/// One connection. The key was already checked by TLS when it gets here.
@MainActor
private final class PhoneClient {
    private let c: NWConnection
    private(set) var phone: String?
    private(set) var watched: String?
    private var screen = false
    private var listed: String?
    private var sentHome: PhoneHome?
    private var sentRows: PhoneRows?
    private var sentChat: PhoneChat?
    private var sentMessages: [PhoneMessage] = []
    /// What is still on its way: with a slow network, wait instead of piling up.
    private var pending = 0
    private var closed = false

    init(_ c: NWConnection) { self.c = c }

    func start() {
        c.stateUpdateHandler = { [weak self] s in
            MainActor.assumeIsolated {
                switch s {
                case .failed, .cancelled, .waiting: self?.close()
                default: break
                }
            }
        }
        PhoneLink.read(c, PhoneRequest.self, each: { [weak self] r in MainActor.assumeIsolated { self?.take(r) } },
                       end: { [weak self] in MainActor.assumeIsolated { self?.close() } })
        c.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in MainActor.assumeIsolated { if let self, self.phone == nil { self.close() } } }
    }

    func close() {
        guard !closed else { return }
        closed = true
        c.cancel()
        PhoneServer.shared.ended(self)
    }

    private func send(_ e: PhoneEvent) {
        guard !closed, let d = PhoneLink.frame(e) else { return }
        pending += 1
        c.send(content: d, completion: .contentProcessed { [weak self] error in
            MainActor.assumeIsolated {
                self?.pending -= 1
                if error != nil { self?.close() }
            }
        })
    }

    private func reply(_ n: Int, _ error: PhoneError? = nil, session: String? = nil) {
        send(PhoneEvent(reply: PhoneReply(n: n, error: error?.text, canForce: error?.canForce, session: session)))
    }

    func moved(_ old: String, to new: String) {
        guard phone != nil else { return }
        if watched == old { watched = new; sentChat = nil; sentMessages = [] }
        send(PhoneEvent(moved: PhoneMove(from: old, to: new)))
    }

    private func take(_ r: PhoneRequest) {
        guard !closed else { return }
        if r.op == .hello {
            guard r.version == PhoneLink.version else { reply(r.n, PhoneError(tr("Hypercoder on the Mac and on this device are too far apart. Update both."))); return }
            guard phone == nil, let id = r.device else { close(); return }
            switch PhoneServer.shared.arrived(id, name: r.name ?? "") {
            case .unknown: close(); return
            case .given(let own): // it comes back with it
                send(PhoneEvent(reply: PhoneReply(n: r.n, id: own.id, key: own.key)))
                return
            case .known: phone = id
            }
            ActivityLog.write("phone", project: "-", "id=\(id.prefix(8))")
            reply(r.n)
            return
        }
        guard phone != nil else { close(); return }
        let store = AppStore.shared
        switch r.op {
        case .hello: break
        case .watch:
            if watched != r.session { sentMessages = [] }
            sentChat = nil
            watched = r.session.flatMap { store.phoneProject(of: $0) != nil ? $0 : nil }
            screen = r.screen ?? false
            if let id = watched { store.phoneLooked(at: id) }
            reply(r.n, r.session != nil && watched == nil ? PhoneError(tr("This session is no longer there.")) : nil)
            update(nil)
        case .list:
            listed = r.project.flatMap { p in store.shownProjects.contains { $0.path == p } ? p : nil }
            sentRows = nil
            if let p = listed { store.rescan(p) }
            reply(r.n)
            update(nil)
        case .send:
            guard let id = r.session else { return }
            Task { self.reply(r.n, await store.phoneSend(r.text ?? "", image: r.image, to: id, force: r.force ?? false)) }
        case .answer:
            guard let id = r.session, let o = r.option else { return }
            reply(r.n, store.phoneAnswer(id, asked: r.prompt, option: o))
        case .key:
            guard let id = r.session, let k = r.key else { return }
            reply(r.n, store.phonePress(k, in: id))
        case .stop:
            guard let id = r.session else { return }
            reply(r.n, store.phonePress(.escape, in: id))
        case .create:
            switch store.phoneCreate(r.agent ?? "", project: r.project ?? "", host: r.host) {
            case .failure(let e): reply(r.n, e)
            case .success(let id):
                reply(r.n, session: id)
            }
        }
    }

    func update(_ home: PhoneHome?) {
        guard phone != nil, !closed, pending < 4 else { return }
        let store = AppStore.shared
        if let home, home != sentHome { sentHome = home; send(PhoneEvent(home: home)) }
        if let p = listed {
            let rows = PhoneRows(project: p, sessions: store.isHidden(p) ? [] : store.phoneRows(p))
            if rows != sentRows { sentRows = rows; send(PhoneEvent(rows: rows)) }
        }
        if let id = watched, let (chat, messages) = store.phoneChat(id, screen: screen) {
            guard chat != sentChat || messages != sentMessages else { return }
            var out = chat
            out.changed = PhoneChat.changes(from: sentMessages, to: messages)
            sentChat = chat
            sentMessages = messages
            send(PhoneEvent(chat: out))
        }
    }
}

struct PhoneError: Error, Equatable {
    let text: String
    var canForce: Bool?
    init(_ text: String, canForce: Bool? = nil) { self.text = text; self.canForce = canForce }
}
