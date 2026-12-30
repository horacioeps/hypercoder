import AppKit
import Foundation
import IOKit.pwr_mgt

/// Reaching this Mac from anywhere through a server of yours. The Mac opens an SSH connection to it and keeps it; there, a small
/// program takes what arrives at a public port and passes it through that connection. It carries TLS between the phone and this
/// Mac, so the server can't read it.
enum PhoneRelay {
    /// Runs on the server for as long as the connection lasts. It gets a public port and the one that leads here. If this Mac goes
    /// silent (asleep, without network), it leaves the port free for the next connection.
    static let program = """
    import asyncio, os, socket, time
    pub, back = map(int, os.environ["SSH_ORIGINAL_COMMAND"].split()[-2:])
    assert pub > 1023 and back > 1023
    n = 0
    async def pipe(r, w):
        try:
            while True:
                d = await r.read(65536)
                if not d: break
                w.write(d); await w.drain()
        except OSError: pass
        finally: w.close()
    async def each(r, w):
        global n
        if n >= 32: w.close(); return
        n += 1
        try:
            s = w.get_extra_info("socket")
            for o, v in (("TCP_KEEPIDLE", 15), ("TCP_KEEPINTVL", 5), ("TCP_KEEPCNT", 3)):
                if hasattr(socket, o): s.setsockopt(socket.IPPROTO_TCP, getattr(socket, o), v)
            s.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
            r2, w2 = await asyncio.open_connection("127.0.0.1", back)
            await asyncio.gather(pipe(r, w2), pipe(r2, w))
        except OSError: w.close()
        finally: n -= 1
    async def main():
        end = time.time() + 50
        while True:
            try: await asyncio.start_server(each, "0.0.0.0", pub); break
            except OSError as e:
                if time.time() > end: print("busy", flush=True); os._exit(1)
                await asyncio.sleep(1)
        print("ready", flush=True)
        i = asyncio.StreamReader()
        await asyncio.get_running_loop().connect_read_pipe(lambda: asyncio.StreamReaderProtocol(i), os.fdopen(0, "rb"))
        try:
            while await asyncio.wait_for(i.read(99), 40): pass
        except asyncio.TimeoutError: pass
        os._exit(0)
    asyncio.run(main())
    """

    /// For `~/.ssh/authorized_keys` there: with this key only that program can be run, and nothing of the server can be reached.
    static func line(publicKey: String) -> String {
        "restrict,port-forwarding,permitopen=\"127.0.0.1:1\",permitlisten=\"127.0.0.1:*\",command=\"python3 -c \\\"import base64;exec(base64.b64decode('\(Data(program.utf8).base64EncodedString())'))\\\"\" "
            + publicKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The one open to everybody on the server. Firewalls of rented servers often let it through already, unlike a port of our own.
    static var publicPort: UInt16 { ProcessInfo.processInfo.environment["HYPERCODER_RELAY_PORT"].flatMap(UInt16.init) ?? 8443 }

    static func arguments(_ server: String, key: String, port: UInt16, back: Int) -> [String] {
        ["-T", "-i", key, "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=accept-new", "-o", "ExitOnForwardFailure=yes", "-o", "ControlPath=none",
         "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=2", "-o", "ConnectTimeout=10", "-R", "127.0.0.1:\(back):127.0.0.1:\(port)", server, "hypercoder-relay \(publicPort) \(back)"]
    }

    /// The address for the phone. An alias of `~/.ssh/config` means nothing there, so ssh says what it stands for.
    static func host(in config: String) -> String? {
        config.split(separator: "\n").first { $0.hasPrefix("hostname ") }.map { String($0.dropFirst(9)) }
    }
}

@MainActor
@Observable
final class PhoneTunnel {
    static let shared = PhoneTunnel()
    enum Status: Equatable { case off, connecting, ready, failed(String) }

    /// As you would write it after `ssh`; empty: not used.
    var server = UserDefaults.standard.string(forKey: "phoneRelay") ?? "" {
        didSet { if server != oldValue { UserDefaults.standard.set(server, forKey: "phoneRelay"); address = nil; asked = ""; stop() } }
    }
    /// Only plugged in: macOS ignores it on battery.
    var staysAwake = UserDefaults.standard.bool(forKey: "phoneAwake") { didSet { UserDefaults.standard.set(staysAwake, forKey: "phoneAwake") } }
    private(set) var status = Status.off
    /// The server's, once known.
    private(set) var address: String?

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var input: FileHandle?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var next = Date.distantPast
    @ObservationIgnored private var assertion: IOPMAssertionID?
    @ObservationIgnored private var watching = false
    /// Server whose address was already looked up.
    @ObservationIgnored private var asked = ""
    private static var key: URL { Paths.home.appendingPathComponent("Library/Application Support/Hypercoder/relay-key") }

    /// Every 5 s. `wanted`: there is a device to talk to.
    func tick(wanted: Bool, port: UInt16) {
        keepAwake(wanted && staysAwake)
        // Before there is any device: the code it scans already carries it.
        if address == nil, asked != server, Remote.isValidHost(server) { asked = server; findAddress() }
        guard wanted, Remote.isValidHost(server) else { if process != nil || status != .off { stop() }; return }
        if !watching {
            watching = true
            // After sleeping the old connection is dead, though ssh takes a while to notice.
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { PhoneTunnel.shared.stop() }
            }
        }
        if process != nil { try? input?.write(contentsOf: Data(".".utf8)); return }
        if Date() >= next { start(port) }
    }

    func stop() {
        let p = process
        process = nil
        try? input?.close()
        input = nil
        p?.terminate()
        status = .off
        failures = 0
        next = .distantPast
    }

    private func start(_ port: UInt16) {
        guard Self.publicKey() != nil else { status = .failed(tr("The key for the server could not be created.")); next = Date().addingTimeInterval(60); return }
        if status == .off { status = .connecting }
        let p = Process(), i = Pipe(), o = Pipe(), e = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        p.arguments = PhoneRelay.arguments(server, key: Self.key.path, port: port, back: Int.random(in: 20_000...60_000))
        p.standardInput = i; p.standardOutput = o; p.standardError = e
        _ = fcntl(i.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        // Not for the agents started later: it has to close when Hypercoder ends.
        _ = fcntl(i.fileHandleForWriting.fileDescriptor, F_SETFD, FD_CLOEXEC)
        nonisolated(unsafe) var said = ""
        let lock = NSLock()
        e.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            lock.withLock { said = String((said + String(decoding: d, as: UTF8.self)).suffix(2000)) }
        }
        o.fileHandleForReading.readabilityHandler = { [weak self, weak p] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            let text = String(decoding: d, as: UTF8.self)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let p, self.process === p else { return }
                    if text.contains("ready") { self.status = .ready; self.failures = 0 }
                    if text.contains("busy") { lock.withLock { said = tr("Port \(String(PhoneRelay.publicPort)) is taken on the server.") } }
                }
            }
        }
        p.terminationHandler = { [weak self] p in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                MainActor.assumeIsolated {
                    guard let self, self.process === p else { return }
                    self.process = nil
                    self.input = nil
                    self.failures += 1
                    self.next = Date().addingTimeInterval([2, 5, 15, 30][min(self.failures - 1, 3)])
                    let why = lock.withLock { said }.split(separator: "\n").last.map(String.init) ?? tr("The connection was cut.")
                    // One cut is mended without saying anything.
                    self.status = self.failures > 1 ? .failed(why) : .connecting
                }
            }
        }
        guard (try? p.run()) != nil else { status = .failed("ssh"); next = Date().addingTimeInterval(60); return }
        process = p
        input = i.fileHandleForWriting
    }

    private func findAddress() {
        let s = server
        DispatchQueue.global(qos: .utility).async {
            let d = ServerFiles.program("/usr/bin/ssh", ["-G", s])
            let h = d.flatMap { PhoneRelay.host(in: String(decoding: $0, as: UTF8.self)) }
            DispatchQueue.main.async { MainActor.assumeIsolated { if PhoneTunnel.shared.server == s { PhoneTunnel.shared.address = h } } }
        }
    }

    /// Its own key, made the first time, so it can be limited to this.
    static func publicKey() -> String? {
        let pub = key.path + ".pub", fm = FileManager.default
        if !fm.fileExists(atPath: key.path) {
            try? fm.createDirectory(at: key.deletingLastPathComponent(), withIntermediateDirectories: true)
            _ = ServerFiles.program("/usr/bin/ssh-keygen", ["-q", "-t", "ed25519", "-N", "", "-C", "hypercoder-relay", "-f", key.path])
        }
        return try? String(contentsOfFile: pub, encoding: .utf8)
    }

    private func keepAwake(_ on: Bool) {
        if on, assertion == nil {
            var id = IOPMAssertionID(0)
            if IOPMAssertionCreateWithName(kIOPMAssertionTypePreventSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Hypercoder: iPhone and iPad" as CFString, &id) == kIOReturnSuccess { assertion = id }
        } else if !on, let id = assertion {
            IOPMAssertionRelease(id)
            assertion = nil
        }
    }
}
