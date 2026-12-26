import Foundation
import Testing
@testable import Hypercoder

@Suite struct LinksTests {
    private let disk: Set<String> = [
        "/var", "/var/T", "/var/T/claude-chrome-screenshots-izSbGw", "/var/T/claude-chrome-screenshots-izSbGw/shot-0.jpg",
        "/w", "/w/Sources", "/w/Sources/A.swift", "/w/README.md", "/w/scripts", "/d", "/d/Documentación personal",
        "/d/Documentación personal/nota final.md", "/d/Documentación personal/nota",
    ]
    private func exists(_ p: String) -> Bool { disk.contains(p) }
    private func found(_ s: String) -> [(String, LinkTarget)] {
        let c = Array(s)
        return LinkFinder.links(in: c, folder: "/w", exists: exists).map { (String(c[$0.range]), $0.target) }
    }

    @Test func addressesLoseTheClosingPunctuation() {
        let l = found("Mira (https://a.com/x_(1)), https://b.com/y. Y http://c.com/?q=1, fin")
        #expect(l.map(\.0) == ["https://a.com/x_(1))", "https://b.com/y", "http://c.com/?q=1"] || l.map(\.0) == ["https://a.com/x_(1)", "https://b.com/y", "http://c.com/?q=1"])
        #expect(found("https:// nada").isEmpty)
    }

    @Test func onlyFilesThatExistAreLinks() {
        #expect(found("Captura: /var/T/claude-chrome-screenshots-izSbGw/shot-0.jpg.").first?.1 == .file("/var/T/claude-chrome-screenshots-izSbGw/shot-0.jpg"))
        #expect(found("/model o /var/T/no.jpg, y/o").map(\.1) == [.file("/var/T")] || found("/model o /var/T/no.jpg, y/o").isEmpty)
        #expect(found("en `Sources/A.swift:12` y README.md").map(\.0) == ["Sources/A.swift:12", "README.md"])
        #expect(found("la carpeta scripts de siempre").isEmpty)
    }

    @Test func namesWithSpaces() {
        let l = found("Está en /d/Documentación personal/nota final.md y ya")
        #expect(l.map(\.0) == ["/d/Documentación personal/nota final.md"])
    }

    private func screen(_ lines: [String], width: Int) -> [[Character]] {
        lines.map { Array($0) + Array(repeating: " ", count: max(0, width - $0.count)) }
    }

    @Test func aPathCutByTheTerminalIsOneLink() {
        let rows = screen(["  - Ronda Sur: /var/T/claude-chrome-screens", "    hots-izSbGw/shot-0.jpg", "  - Otra cosa"], width: 45)
        for (r, c) in [(0, 20), (1, 8)] {
            let l = LinkFinder.onScreen(rows: rows, row: r, col: c, folder: "/w", exists: exists)
            #expect(l?.target == .file("/var/T/claude-chrome-screenshots-izSbGw/shot-0.jpg"))
            #expect(l?.cells == [0: 15...42, 1: 4...25])
        }
        #expect(LinkFinder.onScreen(rows: rows, row: 0, col: 5, folder: "/w", exists: exists) == nil)
        #expect(LinkFinder.onScreen(rows: rows, row: 2, col: 5, folder: "/w", exists: exists) == nil)
    }

    @Test func aPathCutAtASpaceIsOneLink() {
        let rows = screen(["Está en /d/Documentación", "personal/nota final.md"], width: 60)
        #expect(LinkFinder.onScreen(rows: rows, row: 1, col: 2, folder: "/w", exists: exists)?.target == .file("/d/Documentación personal/nota final.md"))
    }

    @Test func addressesGoOnOnlyAfterAFullRow() {
        let full = screen(["https://a.com/uno/dos", "tres y más"], width: 21)
        #expect(LinkFinder.onScreen(rows: full, row: 0, col: 3, folder: "/w", exists: exists)?.target == .url(URL(string: "https://a.com/uno/dostres")!))
        let short = screen(["https://a.com/uno/dos", "tres y más"], width: 60)
        #expect(LinkFinder.onScreen(rows: short, row: 0, col: 3, folder: "/w", exists: exists)?.target == .url(URL(string: "https://a.com/uno/dos")!))
    }

    @Test func writtenLinks() {
        #expect(LinkTarget.resolve("Sources/A.swift:12", folder: "/w", exists: exists) == .file("/w/Sources/A.swift"))
        #expect(LinkTarget.resolve("/d/Documentaci%C3%B3n%20personal/nota", folder: "/w", exists: exists) == .file("/d/Documentación personal/nota"))
        #expect(LinkTarget.resolve("https://a.com", folder: "/w", exists: exists) == .url(URL(string: "https://a.com")!))
        #expect(LinkTarget.resolve("ssh://a.com", folder: "/w", exists: exists) == nil)
    }

    @Test func pathsToAskAnotherMachineAbout() {
        let c = LinkFinder.candidates(in: Array("Está en ~/Garden/plan final.pdf y en `notes/a.md:3`, no en https://a.com/b.pdf"), folder: "~/w", home: "~")
        #expect(c.isSuperset(of: ["~/Garden", "~/Garden/plan final.pdf", "~/w/notes", "~/w/notes/a.md"]))
        #expect(!c.contains { $0.contains("a.com/b.pdf") && $0.hasPrefix("~/w/https") })
        let cut = LinkFinder.paragraph(rows: screen(["Está en /d/Documentación", "personal/nota final.md, que", "tiene más líneas y otras", "cosas que contar hasta", "el final."], width: 60), row: 0, col: 2)!
        #expect(LinkFinder.candidates(in: cut.text, folder: "", home: "~").contains("/d/Documentación personal/nota final.md"))
        #expect(LinkTarget.resolve("file:///d/a%20b", folder: "", home: "~", exists: { $0 == "/d/a b" }) == .file("/d/a b"))
    }

    @Test func theOtherMachinesAnswer() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hc \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("in"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("12345".utf8).write(to: dir.appendingPathComponent("a b.txt"))
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/bash"); p.arguments = ["-c", RemoteFiles.finder]
        p.environment = ["HOME": dir.path, "PATH": "/usr/bin:/bin"]; p.standardInput = i; p.standardOutput = o
        try p.run()
        i.fileHandleForWriting.write(Data("~/a b.txt\n~/in\n~/no\n\(dir.path)/a b.txt\n".utf8)); try i.fileHandleForWriting.close()
        let f = RemoteFiles.parse(String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
        #expect(f["~/a b.txt"] == .init(path: dir.path + "/a b.txt", isFolder: false, size: 5))
        #expect(f["~/in"]?.isFolder == true && f["~/no"] == nil && f.count == 3)
    }

    @Test func theOtherMachinesDisk() {
        #expect(RemoteDisk.local("/home/me/Garden", home: "/home/me", disk: "/Users/x/lab") == "/Users/x/lab/Garden")
        #expect(RemoteDisk.local("/home/me", home: "/home/me", disk: "/Users/x/lab") == "/Users/x/lab")
        #expect(RemoteDisk.local("/home/mein", home: "/home/me", disk: "/Users/x/lab") == nil)
        #expect(RemoteDisk.isMounted("/") && !RemoteDisk.isMounted("/usr"))
        #expect(RemoteFiles.freeName("book.pdf", 1) == "book.pdf" && RemoteFiles.freeName("book.pdf", 2) == "book 2.pdf" && RemoteFiles.freeName("Makefile", 3) == "Makefile 3")
    }

    @Test func programsAreShownNotOpened() {
        #expect(LinkTarget.wouldRun("/bin/ls"))
        #expect(LinkTarget.wouldRun("/System/Applications/Calculator.app"))
        #expect(!LinkTarget.wouldRun("/etc/hosts"))
        #expect(!LinkTarget.wouldRun("/usr"))
    }
}

@Suite struct NewAgentTests {
    @Test func theIdComesFromTheFileTheProgramKeepsOpen() {
        let a = "/Users/x/.codex/sessions/2026/12/23/rollout-2026-12-23T17-32-53-01a2a3bf-9c37-7a72-b6ea-a4760659257e.jsonl"
        let b = "/Users/x/.codex/sessions/2026/12/23/rollout-2026-12-23T17-40-00-01a2a3bf-b18b-7f82-aff8-acb43927b9c8.jsonl"
        #expect(AgentProgram.sessionId(kind: .codex, openFiles: ["/dev/null", b, a]) == "01a2a3bf-9c37-7a72-b6ea-a4760659257e")
        #expect(AgentProgram.sessionId(kind: .cursor, openFiles: ["/Users/x/.cursor/chats/c8/83b84b75/store.db-wal", "/Users/x/.cursor/chats/c8/83b84b75/store.db"]) == "83b84b75")
        #expect(AgentProgram.sessionId(kind: .cursor, openFiles: [a]) == nil)
    }

    @Test func versionsCompareAsNumbers() {
        #expect(AgentProgram.version("codex-cli 0.36.0") == [0, 36, 0])
        #expect(AgentProgram.version("codex-cli 0.36.0").lexicographicallyPrecedes(AgentProgram.version("codex-cli 0.180.0-alpha.5")))
    }
}
