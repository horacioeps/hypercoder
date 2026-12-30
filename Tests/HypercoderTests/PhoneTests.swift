import CoreImage
import Foundation
import Network
import Testing
@testable import Hypercoder

@Suite struct PhoneTests {
    private func message(_ id: Int, _ text: String) -> PhoneMessage { PhoneMessage(id: id, kind: .assistant, text: text) }

    @Test func pairingCodeComesBackTheSame() {
        let p = PhonePairing(id: "a", key: PhoneLink.newKey(), mac: "Studio", hosts: ["studio.local", "100.70.1.2"], port: 47_321)
        #expect(PhonePairing(code: " " + p.code + "\n") == p)
        #expect(PhonePairing(code: "https://example.com") == nil && PhonePairing(code: PhonePairing.prefix + "e30=") == nil)
        #expect(PhonePairing(code: PhonePairing(id: "a", key: Data([1, 2]), mac: "", hosts: ["x"], port: 1).code) == nil)
        #expect(PhonePairing(code: PhonePairing(id: "a", key: PhoneLink.newKey(), mac: "", hosts: [], port: 1).code) == nil)
    }

    @Test func framesSayTheirLengthAndTooBigOnesAreRefused() throws {
        let d = try #require(PhoneLink.frame(PhoneRequest(n: 3, op: .stop)))
        #expect(PhoneLink.length(d.prefix(4)) == d.count - 4)
        #expect(PhoneLink.length(Data([0, 0, 0, 0])) == nil && PhoneLink.length(Data([0xff, 0, 0, 0])) == nil && PhoneLink.length(Data([1])) == nil)
        #expect(PhoneLink.frame(PhoneRequest(op: .send, image: Data(count: PhoneLink.maxFrame))) == nil)
    }

    @Test func onlyWhatChangedTravels() {
        let old = [message(1, "a"), message(2, "b"), message(3, "c")]
        let new = [message(2, "b"), message(3, "c more"), message(4, "d")]
        let changed = PhoneChat.changes(from: old, to: new)
        #expect(changed.map(\.id) == [3, 4])
        let s = PhoneSession(id: "s", title: "", project: "/p", projectName: "p", agent: "claude", state: .idle, modified: Date())
        #expect(PhoneChat(session: s, order: new.map(\.id), changed: changed, waiting: []).messages(after: old) == new)
    }

    @Test func unusedCodesExpireAndPairedDevicesStay() {
        let now = Date()
        let old = PairedPhone(id: "old", key: Data(), added: now.addingTimeInterval(-3600)), fresh = PairedPhone(id: "new", key: Data(), added: now)
        let paired = PairedPhone(id: "mine", key: Data(), name: "iPad", added: now.addingTimeInterval(-3600))
        #expect(PhoneRules.current([old, fresh, paired], now: now).map(\.id) == ["new", "mine"])
    }

    @Test func aCodeIsGoodForOneDevice() throws {
        let code = PairedPhone(id: "code", key: PhoneLink.newKey(), added: Date())
        var phones = [code]
        guard case .given(let first) = PhoneRules.arrive("code", name: "iPad", in: &phones), case .given(let second) = PhoneRules.arrive("code", name: "Other", in: &phones) else { Issue.record("no key"); return }
        #expect(first.key != code.key && first.id != "code" && phones.count == 3)
        #expect(PhoneRules.arrive(first.id, name: "iPad", in: &phones) == .known)
        #expect(phones.map(\.id) == [first.id] && phones[0].name == "iPad" && !phones[0].isPending)
        #expect(PhoneRules.arrive("code", name: "Other", in: &phones) == .unknown && PhoneRules.arrive(second.id, name: "Other", in: &phones) == .unknown)
        var late = [PairedPhone(id: "code", key: Data(), added: Date(timeIntervalSinceNow: -3600))]
        #expect(PhoneRules.arrive("code", name: "", in: &late) == .unknown)
    }

    @MainActor @Test func theCodeCanBeScanned() throws {
        let p = PhonePairing(id: UUID().uuidString, key: PhoneLink.newKey(), mac: "Studio", hosts: ["100.70.1.2", "studio.local", "192.168.1.20"], port: 47_321)
        let i = try #require(PhoneSettings.qr(p.code)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        // With the white margin it has on screen.
        let big = CIImage(cgImage: i).samplingNearest().transformed(by: .init(scaleX: 6, y: 6))
        let image = big.composited(over: CIImage(color: .white).cropped(to: big.extent.insetBy(dx: -48, dy: -48)))
        let found = CIDetector(ofType: CIDetectorTypeQRCode, context: nil)?.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        #expect(found == [p.code])
    }

    @Test func anAddressCanHaveItsOwnPort() {
        #expect(PhoneLink.endpoint("203.0.113.7:8443", port: 1) == .hostPort(host: "203.0.113.7", port: 8443))
        #expect(PhoneLink.endpoint("mac.local", port: 47_321) == .hostPort(host: "mac.local", port: 47_321))
        #expect(PhoneLink.endpoint("mac.local:x", port: 1) == nil && PhoneLink.endpoint("", port: 1) == nil)
    }

    @Test func theKeyOfTheServerIsOnlyForTheRelay() throws {
        let line = PhoneRelay.line(publicKey: "ssh-ed25519 AAAA me\n")
        #expect(line.hasPrefix("restrict,") && line.hasSuffix(" ssh-ed25519 AAAA me") && !line.contains("\n"))
        #expect(PhoneRelay.host(in: "user me\nhostname 203.0.113.7\nport 22\n") == "203.0.113.7")
    }

    /// The program of the server, here: what arrives at one port goes to the other, and it ends when this Mac goes away.
    @Test func theRelayPassesWhatArrives() throws {
        let back = try #require(Process.python("""
        import socket
        s = socket.socket(); s.bind(("127.0.0.1", 0)); s.listen(); print(s.getsockname()[1], flush=True)
        c, _ = s.accept(); c.sendall(c.recv(9).upper()); c.close()
        """, ""))
        let to = back.line(), pub = Int.random(in: 20_000...60_000)
        let relay = try #require(Process.python(PhoneRelay.program, "hypercoder-relay \(pub) \(to)"))
        #expect(relay.line() == "ready")
        let phone = try #require(Process.python("import socket\nc = socket.create_connection((\"127.0.0.1\", \(pub))); c.sendall(b\"hello\"); print(c.recv(9).decode(), flush=True)", ""))
        #expect(phone.line() == "HELLO")
        try relay.input.close()
        relay.process.waitUntilExit()
        #expect(relay.process.terminationStatus == 0)
        back.process.terminate()
    }

    @Test func tailscaleAddresses() {
        #expect(PhoneRules.isTailscale("100.64.0.1") && PhoneRules.isTailscale("100.127.9.9"))
        #expect(!PhoneRules.isTailscale("100.128.0.1") && !PhoneRules.isTailscale("192.168.1.2") && !PhoneRules.isTailscale("100.64.0"))
    }

    @Test func anAnswerOnlyCountsForTheQuestionItWasGivenTo() {
        let a = PhonePrompt(question: "Run it?", detail: "", options: [.init(key: "1", label: "Yes")])
        var b = a; b.options[0].label = "Yes, always"
        #expect(PhoneRules.same(a, a) && !PhoneRules.same(a, b) && !PhoneRules.same(nil, nil))
    }

    /// A real connection on this Mac: with the key it goes through; with another key, or an unknown device, it doesn't.
    @Test func onlyAPairedKeyConnects() async throws {
        let one = PhoneLink.newKey(), two = PhoneLink.newKey()
        let l = try NWListener(using: PhoneLink.parameters(keys: [("one", one), ("two", two)]), on: .any)
        l.newConnectionHandler = { c in
            c.start(queue: .global())
            PhoneLink.read(c, PhoneRequest.self, each: { r in c.send(content: PhoneLink.frame(PhoneEvent(reply: PhoneReply(n: r.n))), completion: .idempotent) }, end: { c.cancel() })
        }
        let port: NWEndpoint.Port = await withCheckedContinuation { k in
            l.stateUpdateHandler = { if case .ready = $0, let p = l.port { l.stateUpdateHandler = nil; k.resume(returning: p) } }
            l.start(queue: .global())
        }
        defer { l.cancel() }
        func answer(_ id: String, _ key: Data) async -> Int? {
            let c = NWConnection(host: "127.0.0.1", port: port, using: PhoneLink.parameters(keys: [(id, key)])), q = DispatchQueue(label: "phone-test")
            defer { c.cancel() }
            return await withCheckedContinuation { k in
                var done = false
                func end(_ n: Int?) { if !done { done = true; k.resume(returning: n) } }
                c.stateUpdateHandler = { s in
                    switch s {
                    case .ready: c.send(content: PhoneLink.frame(PhoneRequest(n: 7, op: .hello)), completion: .idempotent)
                    case .waiting, .failed: end(nil)
                    default: break
                    }
                }
                PhoneLink.read(c, PhoneEvent.self, each: { end($0.reply?.n) }, end: { end(nil) })
                c.start(queue: q)
                q.asyncAfter(deadline: .now() + 5) { end(nil) }
            }
        }
        #expect(await answer("one", one) == 7)
        #expect(await answer("two", two) == 7)
        #expect(await answer("one", two) == nil)
        #expect(await answer("three", one) == nil)
    }
}

private struct Running {
    let process: Process, input: FileHandle, output: FileHandle
    func line() -> String { String(decoding: output.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
}

private extension Process {
    static func python(_ code: String, _ command: String) -> Running? {
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        p.arguments = ["-c", code]
        p.environment = ["SSH_ORIGINAL_COMMAND": command, "PATH": "/usr/bin:/bin"]
        p.standardInput = i; p.standardOutput = o
        _ = fcntl(i.fileHandleForWriting.fileDescriptor, F_SETFD, FD_CLOEXEC)
        return (try? p.run()) == nil ? nil : Running(process: p, input: i.fileHandleForWriting, output: o.fileHandleForReading)
    }
}
