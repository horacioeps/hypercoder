import CryptoKit
import Foundation
import Network
import Security

// What this Mac and the iPhone or iPad say to each other. This file and `MarkdownBlocks.swift` are also compiled into the
// mobile app (Mobile/project.yml), so nothing here can depend on the rest of Hypercoder.

/// What a device needs to connect. The one in the QR code is only good to ask for another, which nobody has seen: whoever
/// photographs the code later can't use it.
struct PhonePairing: Codable, Equatable {
    var version = PhoneLink.version
    var id: String
    var key: Data
    var mac: String
    /// Where the Mac may be, in no particular order: its name on the local network, its Tailscale address, a server (“host:port”)…
    var hosts: [String]
    var port: UInt16

    static let prefix = "hypercoder-pair:"

    /// Always the same for the same data, or the picture would change each time it is drawn.
    var code: String {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return Self.prefix + ((try? e.encode(self))?.base64EncodedString() ?? "")
    }

    init(id: String, key: Data, mac: String, hosts: [String], port: UInt16) {
        self.id = id; self.key = key; self.mac = mac; self.hosts = hosts; self.port = port
    }

    init?(code: String) {
        let t = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix(Self.prefix), let d = Data(base64Encoded: String(t.dropFirst(Self.prefix.count))),
              let p = try? JSONDecoder().decode(PhonePairing.self, from: d), p.key.count == PhoneLink.keyBytes, !p.hosts.isEmpty else { return nil }
        self = p
    }
}

enum PhoneLink {
    static let version = 1
    static let defaultPort: UInt16 = 47_321
    static let keyBytes = 32
    /// A photo fits; anything bigger is not ours.
    static let maxFrame = 16 << 20

    /// An address with its port, if it has one of its own.
    static func endpoint(_ host: String, port: UInt16) -> NWEndpoint? {
        let p = host.split(separator: ":", omittingEmptySubsequences: false)
        guard let name = p.first, !name.isEmpty, p.count <= 2, let n = p.count == 2 ? UInt16(p[1]) : port, let q = NWEndpoint.Port(rawValue: n), n > 0 else { return nil }
        return .hostPort(host: NWEndpoint.Host(String(name)), port: q)
    }

    static func newKey() -> Data { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }

    /// TLS 1.2 with a key known only to both ends: each proves to the other that it has it, and there are no certificates.
    /// The suite is ECDHE-PSK with ChaCha20-Poly1305, so a key stolen later does not open what was said before.
    static func parameters(keys: [(id: String, key: Data)]) -> NWParameters {
        let tls = NWProtocolTLS.Options(), o = tls.securityProtocolOptions
        func dispatch(_ d: Data) -> __DispatchData { d.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData }
        for k in keys { sec_protocol_options_add_pre_shared_key(o, dispatch(k.key), dispatch(Data(k.id.utf8))) }
        if let suite = tls_ciphersuite_t(rawValue: 0xCCAC) { sec_protocol_options_append_tls_ciphersuite(o, suite) }
        sec_protocol_options_set_min_tls_protocol_version(o, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(o, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 8
        // A phone that left without saying goodbye.
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5; tcp.keepaliveInterval = 3; tcp.keepaliveCount = 3
        return NWParameters(tls: tls, tcp: tcp)
    }

    static func frame<T: Encodable>(_ value: T) -> Data? {
        guard let body = try? JSONEncoder().encode(value), body.count <= maxFrame else { return nil }
        return withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + body
    }

    /// The length a frame announces; nil if it can't be one of ours.
    static func length(_ header: Data) -> Int? {
        guard header.count == 4 else { return nil }
        let n = header.reduce(0) { $0 << 8 | Int($1) }
        return n > 0 && n <= maxFrame ? n : nil
    }

    /// Reads messages one after another until the connection ends. Everything runs in the connection's queue.
    static func read<T: Decodable>(_ c: NWConnection, _ type: T.Type, each: @escaping (T) -> Void, end: @escaping () -> Void) {
        c.receive(minimumIncompleteLength: 4, maximumLength: 4) { head, _, _, error in
            guard error == nil, let head, let n = length(head) else { end(); return }
            c.receive(minimumIncompleteLength: n, maximumLength: n) { body, _, _, error in
                guard error == nil, let body, body.count == n, let value = try? JSONDecoder().decode(T.self, from: body) else { end(); return }
                each(value)
                read(c, type, each: each, end: end)
            }
        }
    }
}

// MARK: - From the phone

struct PhoneRequest: Codable {
    enum Op: String, Codable {
        case hello, watch, list, send, answer, key, stop, create
    }
    /// To tell which one an answer is for.
    var n = 0
    var op: Op
    var version: Int?
    /// Id and name of the device.
    var device: String?
    var name: String?
    /// watch: nil, none.
    var session: String?
    /// watch: also what its terminal shows.
    var screen: Bool?
    /// list, create.
    var project: String?
    /// send, create.
    var text: String?
    var image: Data?
    /// send: after having been warned.
    var force: Bool?
    /// answer: what the phone was showing, so that a number never lands on another question.
    var prompt: PhonePrompt?
    var option: String?
    var key: PhoneKey?
    /// create.
    var agent: String?
    var host: String?
}

/// The only keys that can be pressed from the phone.
enum PhoneKey: String, Codable, CaseIterable {
    case escape, enter, up, down, left, right, tab, backtab, space
    case one = "1", two = "2", three = "3", four = "4", five = "5"

    var bytes: String {
        switch self {
        case .escape: return "\u{1b}"
        case .enter: return "\r"
        case .up: return "\u{1b}[A"
        case .down: return "\u{1b}[B"
        case .right: return "\u{1b}[C"
        case .left: return "\u{1b}[D"
        case .tab: return "\t"
        case .backtab: return "\u{1b}[Z"
        case .space: return " "
        default: return rawValue
        }
    }
}

// MARK: - From the Mac

/// One of these at a time; the rest is nil.
struct PhoneEvent: Codable {
    var home: PhoneHome?
    var rows: PhoneRows?
    var chat: PhoneChat?
    var reply: PhoneReply?
    /// A new Codex or Cursor session got its real id.
    var moved: PhoneMove?
}

struct PhoneReply: Codable {
    var n: Int
    var error: String?
    /// It can be sent anyway.
    var canForce: Bool?
    /// create: the new one.
    var session: String?
    /// hello with the key of a QR code: the one to use from now on.
    var id: String?
    var key: Data?
}

struct PhoneMove: Codable { var from: String, to: String }

struct PhoneHome: Codable, Equatable {
    var version: String
    var mac: String
    var hosts: [String]
    var open: [PhoneSession]
    var projects: [PhoneProject]
    /// Servers where a session can start, besides the Mac.
    var servers: [String]
}

struct PhoneProject: Codable, Equatable, Identifiable, Hashable {
    var path: String
    var name: String
    var waiting: Int
    var working: Bool
    var id: String { path }
}

struct PhoneRows: Codable, Equatable {
    var project: String
    var sessions: [PhoneSession]
}

struct PhoneSession: Codable, Equatable, Identifiable, Hashable {
    enum State: String, Codable { case working, waiting, idle, asleep, closed, elsewhere }
    var id: String
    var title: String
    var project: String
    var projectName: String
    /// claude, codex, cursor.
    var agent: String
    /// Server it runs on; nil, the Mac.
    var host: String?
    var state: State
    var modified: Date
    /// Why it can't be written to from the phone, if so.
    var readOnly: String?
}

struct PhonePrompt: Codable, Equatable {
    struct Option: Codable, Equatable, Hashable { var key: String, label: String }
    var question: String
    var detail: String
    var options: [Option]
}

struct PhoneTool: Codable, Equatable, Hashable { var name: String, what: String }

struct PhoneMessage: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case user, assistant, tools }
    var id: Int
    var kind: Kind
    var text: String
    var tools: [PhoneTool]?
    var finished: Date?
    /// The agent hasn't read it yet.
    var unread: Bool?
}

/// The session being watched. Only the messages that changed travel; `order` says which ones there are and in what order.
struct PhoneChat: Codable, Equatable {
    var session: PhoneSession
    var order: [Int]
    var changed: [PhoneMessage]
    var prompt: PhonePrompt?
    var screen: String?
    /// Messages kept until the agent is ready.
    var waiting: [String]

    /// What to send so that whoever has `old` ends with `new`.
    static func changes(from old: [PhoneMessage], to new: [PhoneMessage]) -> [PhoneMessage] {
        let had = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        return new.filter { had[$0.id] != $0 }
    }

    /// The other end of `changes`.
    func messages(after old: [PhoneMessage]) -> [PhoneMessage] {
        var all = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        for m in changed { all[m.id] = m }
        return order.compactMap { all[$0] }
    }
}
