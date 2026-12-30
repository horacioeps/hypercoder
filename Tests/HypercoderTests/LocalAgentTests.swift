import Foundation
import Testing
@testable import Hypercoder

/// One at a time, and nothing here waits for the end of its input: programs started at the same time hold each other's pipes.
@Suite(.serialized) struct LocalAgentTests {
    @Test func modelsAreRead() {
        let m = LocalModel.parse("Welcome\nhcm|garden:7b|4683087561|tools|32768\nhcm|old:7b|0|talk|2048\nhcm||1|tools|1\n")
        #expect(m == [LocalModel(name: "garden:7b", size: 4_683_087_561, tools: true, context: 32768), LocalModel(name: "old:7b", tools: false, context: 2048)])
        #expect(m[0].shown.hasPrefix("garden:7b · ") && m[0].shown.hasSuffix(" · 5 GB") && m[0].fit == nil && m[1].released == nil)
        let full = LocalModel.parse("hcm|someone/garden:latest|18000000000|tools|2|2026-08-14|4|4|gpu|1\nhcm|b|1|talk|2||4|4|part|0\nhcm|c|1|talk|2|x|0|4|no|0")
        #expect(full[0].shown.hasPrefix("✓ garden · 14 Aug") && full[0].shown.contains("2026 · 18 GB · ") && full[0].measured && full[0].gpus == 4)
        #expect(full[1].shown.hasPrefix("⚠︎ b · ") && full[1].shown.contains("≈") && full[1].released == nil && full[2].shown.hasPrefix("✗ c · "))
        #expect(PlaceInfo.parse("hc|claude||missing\nhcm|garden:7b|1|tools|2")?.models.count == 1)
    }

    /// The program's own rules, with cards of 24 GB.
    @Test func datesAndCards() throws {
        let base = NSTemporaryDirectory() + "hc-rules-" + UUID().uuidString.prefix(8)
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: base) }
        try LocalAgent.program.write(toFile: base + "/agent.py", atomically: true, encoding: .utf8)
        let check = """
        import sys; sys.dont_write_bytecode = True; sys.path.insert(0, sys.argv[1])
        import agent as a
        def fit(gb, layers, n=4): return a.fits({"size": gb * 1e9, "max": 65536}, {"general.architecture": "g", "g.block_count": layers, "g.attention.head_count": 32, "g.attention.head_count_kv": 8, "g.embedding_length": 4096}, [24 * 2 ** 30] * n, 100e9)
        print(a.released("qwen3.8:27b"), a.released("someone/x-muse-glimmer-30b:latest"), a.released("qwen2.5-coder:7b"), a.released("qwen2.5-coder:32b"), a.released("unknown") == "")
        print(fit(5, 32), fit(43, 80), fit(90, 56), fit(400, 80), fit(43, 80, 1))
        """
        let out = String(decoding: try #require(ServerFiles.program("/usr/bin/python3", ["-c", check, base])), as: UTF8.self).split(separator: "\n").map(String.init)
        #expect(out[0] == "2026-08-14 2026-08-10 2024-09-19 2024-11-12 True")
        #expect(out[1] == "(1, 'gpu') (4, 'gpu') (4, 'part') (4, 'no') (1, 'part')")
    }

    /// What runs without asking: looking through the Mac, also in a row or filtered. And /auto, kept for the next session.
    @Test func whatDoesNotAsk() throws {
        let base = MacFiles.realPath(NSTemporaryDirectory())! + "/hc-free-" + UUID().uuidString.prefix(8)
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: base) }
        try LocalAgent.program.write(toFile: base + "/agent.py", atomically: true, encoding: .utf8)
        let check = #"""
        import os, sys; sys.dont_write_bytecode = True; sys.path.insert(0, sys.argv[1])
        import agent as a
        h = a.Hands(sys.argv[1], None); m = "~/Hypercoder-remote-mac/.mac/mac "
        yes = [m + "ls 'a b'; echo ---; " + m + "ls c", m + "find x 'w/s' 2>&1 | head -40", m + "search 'a;b' w | grep -i x | sort -u | wc -l", m + "ls a 2>/dev/null;", m + "ls a && " + m + "read b | tail -n 5"]
        no = [m + "put a b", m + "ls a; rm x", m + "ls a > f", m + "ls a | tee f", m + "read a | sort -of", m + "read a | sort -o f", m + "ls $(rm x)", m + "ls a & rm x", m + "ls a | grep x /etc/passwd",
              "head .env", m + "ls a\nrm x", m + "run 'ls'; echo", m + "ls a; (rm x)", m + "read a | bash", "X=1 " + m + "ls", m + "ls a | uniq - f", m + "ls a 2>&1f", m + "ls a ;; rm x", m + "ls a | grep -f f", "", ";"]
        print([c for c in yes if not h.looks(c)], [c for c in no if h.looks(c)])
        h.set_auto(True); print(a.Hands(sys.argv[1], None).auto); h.set_auto(False); print(a.Hands(sys.argv[1], None).auto)
        """#
        let out = String(decoding: try #require(ServerFiles.program("/usr/bin/env", ["HOME=" + base, "/usr/bin/python3", "-c", check, base])), as: UTF8.self)
        #expect(out.hasPrefix("[] []\n") && out.contains("\nTrue\n") && out.hasSuffix("\nFalse\n"), "\(out)")
    }

    @Test func onlyOnServers() {
        #expect(AgentCheck.kinds(at: .ssh("labserver")).contains(.local))
        #expect(!AgentCheck.kinds(at: .mac).contains(.local) && !AgentCheck.kinds(at: .cloud).contains(.local))
        #expect(whereText(.local, host: "labserver", model: "someone/garden:7b") == "garden:7b · labserver")
        var r = RemoteSession(id: "a", project: "/w/Garden", host: "labserver", kind: .local, light: false, model: "garden:7b")
        #expect(r.localArguments(spanish: true) == ["--lang", "es", "--model", "garden:7b"])
        r.model = nil
        #expect(r.localArguments(spanish: false) == ["--lang", "en"])
        // Linux takes 128 KB in one argument.
        #expect(Remote.command(r).args.last!.utf8.count < 120_000)
    }

    /// The real script with an Ollama that isn't: answers in order what each test says, and keeps what it was asked.
    private func talk(_ answers: [String], say: String, files: [String: String] = [:], twice: String? = nil) throws -> (out: String, asked: [[String: Any]], read: (String) -> String?) {
        let home = MacFiles.realPath(NSTemporaryDirectory())! + "/hc-local-" + UUID().uuidString.prefix(8)
        let fm = FileManager.default
        defer { try? fm.removeItem(atPath: home) }
        try fm.createDirectory(atPath: home + "/hypercoder/.hc", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: home + "/w", withIntermediateDirectories: true)
        for (n, t) in files { try t.write(toFile: home + "/w/" + n, atomically: true, encoding: .utf8) }
        try JSONSerialization.data(withJSONObject: answers).write(to: URL(fileURLWithPath: home + "/answers"))
        let fake = #"""
        import http.server, json, os, sys
        os.closerange(3, 1024)
        home = sys.argv[1]; answers = json.load(open(home + "/answers"))
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def say(self, d):
                self.send_response(200); self.end_headers(); self.wfile.write(d.encode())
            def do_GET(self):
                self.say(json.dumps({"version": "0.32.1"} if self.path == "/api/version" else {"models": [{"name": "garden:7b", "size": 5}, {"name": "far:cloud"}, {"name": "far2", "remote_host": "https://x"}]}))
            def do_POST(self):
                b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                if self.path == "/api/show": return self.say(json.dumps({"capabilities": ["completion", "tools"], "model_info": {"g.context_length": 9000}}))
                with open(home + "/asked", "a") as f: f.write(json.dumps(b) + "\n")
                m = json.loads(answers.pop(0))
                self.say(json.dumps({"message": m}) + "\n" + json.dumps({"done": True, "prompt_eval_count": 10, "eval_count": 5}) + "\n")
        s = http.server.HTTPServer(("127.0.0.1", 0), H)
        open(home + "/port.new", "w").write(str(s.server_port)); os.rename(home + "/port.new", home + "/port")
        s.serve_forever()
        """#
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3"); server.arguments = ["-c", fake, home]
        try server.run()
        defer { server.terminate(); server.waitUntilExit() }
        for _ in 0..<200 where !fm.fileExists(atPath: home + "/port") { usleep(50_000) }
        let port = try String(contentsOfFile: home + "/port", encoding: .utf8)
        let more = Data(["--lang", "en", "--model", "garden:7b"].map { $0 + "\0" }.joined().utf8).base64EncodedString()
        func run(_ s: String) -> String {
            ServerFiles.program("/usr/bin/env", ["-i", "HOME=" + home, "PATH=/usr/bin:/bin", "HYPERCODER_ONLY_PORT=" + port, "/bin/bash", "-c", Remote.script, "run.sh", "inner", "local", "s1", "w", "dark", "ask", more], Data((s + "/exit\n").utf8))
                .map { String(decoding: $0, as: UTF8.self) } ?? "failed"
        }
        var out = run(say)
        if let twice { out += run(twice) }
        let asked = ((try? String(contentsOfFile: home + "/asked", encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        var kept: [String: String] = [:]
        for n in (try? fm.contentsOfDirectory(atPath: home + "/w")) ?? [] { kept[n] = try? String(contentsOfFile: home + "/w/" + n, encoding: .utf8) }
        return (out, asked, { [kept] in kept[$0] })
    }
    private func call(_ name: String, _ args: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: ["role": "assistant", "content": "", "tool_calls": [["function": ["name": name, "arguments": args]]]]), as: UTF8.self)
    }
    private func text(_ s: String) -> String { "{\"role\":\"assistant\",\"content\":\"\(s)\"}" }
    private func last(_ a: [String: Any]?) -> String { ((a?["messages"] as? [[String: Any]])?.last?["content"] as? String) ?? "" }

    @Test func itChangesAFileIfYouAllowIt() throws {
        let edit = call("edit_file", ["path": "bed.txt", "old": "tulips", "new": "roses"])
        let r = try talk([call("read_file", ["path": "bed.txt"]), edit, text("Done")], say: "Plant roses\ny\n", files: ["bed.txt": "red tulips\n"])
        #expect(r.read("bed.txt") == "red roses\n" && r.out.contains("Done"))
        #expect(r.asked.count == 3 && last(r.asked[1]) == "1\tred tulips" && last(r.asked[2]) == "Changed.")
        // The size of the context never goes over the model's.
        #expect((r.asked[0]["options"] as? [String: Any])?["num_ctx"] as? Int == 9000)
    }

    @Test func withoutPermissionNothingHappens() throws {
        let r = try talk([call("run", ["command": "touch made"]), call("write_file", ["path": "made", "content": "x"]), text("Fine")], say: "Go\nn\nuse another name\n")
        #expect(r.read("made") == nil)
        #expect(last(r.asked[1]) == "The user did not allow it." && last(r.asked[2]).hasSuffix("They say: use another name"))
    }

    @Test func alwaysIsForThatProgramOnly() throws {
        let r = try talk([call("run", ["command": "printf one"]), call("run", ["command": "printf two"]), call("run", ["command": "printf three; touch made"]), text("Fine")], say: "Go\na\nn\n")
        #expect(last(r.asked[1]) == "one\n[exit code 0]" && last(r.asked[2]) == "two\n[exit code 0]")
        #expect(last(r.asked[3]) == "The user did not allow it." && r.read("made") == nil)
    }

    @Test func keysAreAskedFor() throws {
        let r = try talk([call("read_file", ["path": ".env"]), text("Fine")], say: "Go\nn\n", files: [".env": "KEY=1"])
        #expect(last(r.asked[1]) == "The user did not allow it.")
    }

    @Test func itGoesOnWhereItWas() throws {
        let r = try talk([text("Hello"), text("Again")], say: "First\n", twice: "Second\n")
        let said = (r.asked[1]["messages"] as? [[String: Any]])?.dropFirst().compactMap { $0["content"] as? String }
        #expect(said == ["First", "Hello", "Second"] && r.out.contains("Earlier in this session:"))
    }

    @Test func modelsOfTheCloudAreNotOffered() throws {
        let r = try talk([], say: "/model nothing\n\n")
        #expect(r.out.contains("garden:7b") && !r.out.contains("far"))
    }
}
