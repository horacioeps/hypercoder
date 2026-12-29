import Foundation
import Testing
@testable import Hypercoder

@Suite struct RemoteLinkTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    private func link(_ marks: [(String, Double)], expected: Bool = false, working: Bool = false) -> RemoteLink {
        var l = RemoteLink(phase: .connecting(expected: expected))
        for (m, s) in marks { l.take("hc-link|" + m, working: working, now: t0.addingTimeInterval(s)) }
        return l
    }

    @Test func openingASessionSaysNothing() {
        #expect(link([("new", 0)]).news == nil && link([("alive", 0)]).news == nil && link([("resumed|5", 0)]).news == nil)
        #expect(link([("new", 0)]).phase == .on)
    }
    @Test func aCutThatEndsWell() {
        let l = link([("alive", 0), ("lost|x", 10), ("lost|y", 20)])
        #expect(l.phase == .lost(since: t0.addingTimeInterval(10), reason: "y", before: true))
        #expect(link([("alive", 0), ("lost|x", 10), ("alive", 310)]).news == .fine(away: 300))
        #expect(link([("alive", 0)], expected: true).news == .fine(away: nil))
    }
    @Test func aSessionThatHadStopped() {
        let l = link([("alive", 0), ("lost|x", 10), ("resumed|90", 310)], working: true)
        #expect(l.news == .resumed(restarted: true, wasWorking: true) && l.news?.isProblem == true)
        #expect(link([("alive", 0), ("lost|x", 10), ("resumed|900000", 310)]).news == .resumed(restarted: false, wasWorking: false))
        #expect(link([("resumed|900000", 0)], expected: true).news == .resumed(restarted: false, wasWorking: false))
        #expect(link([("alive", 0), ("lost|", 10), ("new", 20)]).news == .gone)
        // Another cut takes the news away.
        #expect(link([("alive", 0), ("lost|", 10), ("alive", 20), ("lost|", 30)]).news == nil)
    }
    @Test func aFirstConnectionThatTakesLong() {
        let l = link([("lost|x", 0)])
        #expect(l.phase == .lost(since: t0, reason: "x", before: false))
        #expect(link([("lost|x", 0), ("new", 60)]).news == nil)
    }
    @Test func theReasonIsPlain() {
        #expect(RemoteLink.reason("ssh: Could not resolve hostname labserver: nodename nor servname provided") != RemoteLink.reason("x"))
        #expect(RemoteLink.reason("ssh: connect to host labserver port 22: Operation timed out").contains("VPN"))
        #expect(RemoteLink.reason("something new") == "something new" && !RemoteLink.reason("").isEmpty)
    }

    /// The real script, with a connection that fails as each time says.
    @Test func theTerminalConnectsAgainByItself() throws {
        let base = NSTemporaryDirectory() + "hc-link-" + UUID().uuidString.prefix(8)
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: base) }
        func run(_ codes: String) -> (Int32, String) {
            let fake = "#!/bin/bash\nn=$(cat '\(base)/n' 2>/dev/null || echo 0); echo $((n+1)) > '\(base)/n'; set -- \(codes); shift $n; echo \"why $1\" >&2; exit $1\n"
            try? fake.write(toFile: base + "/ssh", atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: base + "/ssh")
            try? FileManager.default.removeItem(atPath: base + "/n")
            let c = Remote.command(RemoteSession(id: "a", project: "/w/Garden", host: "labserver", kind: .claude, light: false))
            let p = Process(), o = Pipe()
            p.executableURL = URL(fileURLWithPath: c.path)
            p.arguments = c.args.map { $0.replacingOccurrences(of: "/usr/bin/ssh", with: "'\(base)/ssh'").replacingOccurrences(of: "sleep 5", with: "sleep 0.1") }
            p.standardOutput = o; p.standardError = FileHandle.nullDevice
            try? p.run()
            let d = o.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (p.terminationStatus, String(decoding: d, as: UTF8.self))
        }
        let (code, out) = run("255 143 0")
        #expect(code == 0 && out.contains("\u{1b}]2;hc-link|lost|why 255\u{7}") && out.contains("hc-link|lost|why 143"))
        let (bad, said) = run("1") // it couldn't start: what it says is shown
        #expect(bad == 1 && said.contains("why 1") && !said.contains("hc-link"))
    }
}
