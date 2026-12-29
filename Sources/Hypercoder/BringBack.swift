import Foundation

/// A conversation of a server that goes on, as a copy, on this Mac. The project's files don't travel: they go through its repository.
struct BringBack {
    struct Failure: Error { let text: String }
    /// How the session is there.
    struct There: Equatable {
        /// Busy or asking for permission: its conversation is half written.
        var working = false
        var uncommitted = 0, unpushed = 0
        /// nil: its folder is not a git repository, and `uncommitted` counts its files.
        var branch: String?
        var folder = "", file = ""
    }

    /// First line: hc-session|busy|uncommitted|unpushed|branch|folder|file|title of its terminal. `take` adds the conversation.
    static let script = body.replacingOccurrences(of: "@FILES@", with: CursorMove.files.joined(separator: " "))
    private static let body = #"""
    what=$1 kind=$2 id=$3
    cd -P "$HOME/$4" 2>/dev/null || exit 3
    H="$HOME/hypercoder/.hc"
    family() { [ -n "$1" ] || return; echo "$1"; for c in $(pgrep -P "$1"); do family "$c"; done; }
    tm() { tmux -S "$H/tmux.sock" "$@" 2>/dev/null; }
    now=$id busy= title=
    pane=$(tm list-panes -t "=hc-$id:" -F '#{pane_pid}' | head -1)
    if [ "$kind" = claude ]; then
      # After /clear it goes on in another conversation.
      for p in $(family "$pane"); do
        s="$HOME/.claude/sessions/$p.json"
        [ -f "$s" ] || continue
        n=$(grep -oE '"sessionId": ?"[0-9a-f-]+"' "$s" | head -1 | cut -d'"' -f4)
        [ -n "$n" ] && now=$n
        grep -qE '"status": ?"(busy|waiting)"' "$s" && busy=yes
        break
      done
      f=$(ls -t "$HOME"/.claude/projects/*/"$now.jsonl" 2>/dev/null | head -1)
    elif [ "$kind" = cursor ]; then
      # The last one it opened: after /new it goes on in another.
      n=$(python3 -c '
    import json, sys
    mine = set(sys.argv[2:])
    ids = [s["session_id"] for s in json.load(open(sys.argv[1])) if str(s["pid"]) in mine]
    print(ids[-1] if ids else "")' "$HOME/.grok/active_sessions.json" $(family "$pane") 2>/dev/null)
      [ -n "$n" ] && now=$n
      f=$(ls -t "$HOME"/.grok/agent-host/projects/*/agent-transcripts/"$now/$now.jsonl" 2>/dev/null | head -1)
      [ -f "$HOME/.grok/agent-host/sessions/$now/session.sqlite" ] || exit 4
      [ -n "$pane" ] && title=$(tm display-message -p -t "=hc-$id:" '#{pane_title}' | tr -d '\n')
    else
      now=$(cat "$H/ids/$id" 2>/dev/null)
      [ -n "$now" ] && f=$(find "$HOME/.codex/sessions" -name "rollout-*-$now.jsonl" 2>/dev/null | head -1)
      [ -n "$pane" ] && title=$(tm display-message -p -t "=hc-$id:" '#{pane_title}' | tr -d '\n')
    fi
    [ -f "$f" ] || exit 4
    if git rev-parse --git-dir >/dev/null 2>&1; then
      u=$(git status --porcelain 2>/dev/null | wc -l)
      n=$(git rev-list --count HEAD --not --remotes 2>/dev/null)
      b=$(git symbolic-ref --short HEAD 2>/dev/null || echo HEAD)
    else
      u=$(find . -type f ! -path ./AGENTS.md 2>/dev/null | head -1000 | wc -l) n=0 b=
    fi
    printf '\nhc-session|%s|%s|%s|%s|%s|%s|%s\n' "$busy" "$((u))" "$((n))" "$b" "$PWD" "$f" "$title"
    if [ "$what" = take ] && [ "$kind" = cursor ]; then
      cd "$HOME/.grok/agent-host/sessions/$now" || exit 4
      tar cf - $(ls @FILES@ 2>/dev/null) -C "${f%/*}" "$now.jsonl"
    elif [ "$what" = take ]; then cat "$f"; fi
    exit 0
    """#

    static func ask(_ what: String, _ r: RemoteSession) -> Data? {
        let words = [what, r.kind.rawValue, r.id, r.dir].map(Remote.quote).joined(separator: " ")
        return ServerFiles.ssh(r.host, "bash -l -s -- " + words, Data(script.utf8))
    }

    /// The answer of the script: how the session is and its conversation.
    static func parse(_ d: Data) -> (there: There, conversation: Data)? {
        // The server may print something of its own first.
        guard let m = d.range(of: Data("\nhc-session|".utf8)), let end = d[m.upperBound...].firstIndex(of: 10) else { return nil }
        let f = String(decoding: d[m.upperBound..<end], as: UTF8.self).split(separator: "|", maxSplits: 6, omittingEmptySubsequences: false).map(String.init)
        guard f.count == 7, f[4].hasPrefix("/"), f[5].hasSuffix(".jsonl") else { return nil }
        let t = There(working: !f[0].isEmpty || TerminalSession.agentStatus(title: f[6]) != .idle, uncommitted: Int(f[1]) ?? 0, unpushed: Int(f[2]) ?? 0,
                      branch: f[3].isEmpty ? nil : f[3], folder: f[4], file: f[5])
        return (t, Data(d[d.index(after: end)...]))
    }

    /// The conversation as if it had been held in the project's folder on this Mac, with an id of its own.
    static func copy(_ d: Data, kind: AgentKind, there: There, project: String, title: String) throws -> (id: String, data: Data, name: String) {
        let old = String((there.file as NSString).lastPathComponent.dropLast(6))
        var data = moved(d, from: there.folder, to: project)
        if kind == .claude {
            let f = try Scanner.forked(data: data, oldId: old, atUserUuid: nil, title: title)
            return (f.id, f.data, f.id + ".jsonl")
        }
        let oldId = String(old.suffix(36)), id = UUID().uuidString.lowercased()
        guard old.hasPrefix("rollout-"), UUID(uuidString: oldId) != nil else { throw Failure(text: tr("Its conversation was not found there.")) }
        replace(&data, oldId, id)
        return (id, data, old.dropLast(36) + id + ".jsonl")
    }

    /// Changes the folder of each line; what the messages say stays.
    static func moved(_ d: Data, from: String, to: String) -> Data {
        func json(_ s: String) -> String {
            let e = JSONEncoder(); e.outputFormatting = .withoutEscapingSlashes
            return (try? e.encode(s)).map { String(String(decoding: $0, as: UTF8.self).dropFirst().dropLast()) } ?? s
        }
        var out = d
        for tail in ["\"", "/"] { replace(&out, "\"cwd\":\"" + json(from) + tail, "\"cwd\":\"" + json(to) + tail) }
        return out
    }

    private static func replace(_ d: inout Data, _ a: String, _ b: String) {
        let a = Data(a.utf8), b = Data(b.utf8)
        var out = Data(), at = d.startIndex
        while let r = d.range(of: a, in: at..<d.endIndex) { out.append(d[at..<r.lowerBound]); out.append(b); at = r.upperBound }
        out.append(d[at...])
        d = out
    }

    /// Where each agent keeps it on this Mac. Never replaces a file.
    static func save(_ c: (id: String, data: Data, name: String), kind: AgentKind, there: There, project: String, home: String = NSHomeDirectory()) throws {
        let folder: String
        if kind == .claude {
            folder = home + "/.claude/projects/" + ServerFiles.slug(MacFiles.realPath(project) ?? project)
        } else {
            guard let r = there.file.range(of: "/.codex/sessions/") else { throw Failure(text: tr("Its conversation was not found there.")) }
            let day = (String(there.file[r.upperBound...]) as NSString).deletingLastPathComponent
            guard day.range(of: #"^\d{4}/\d{2}/\d{2}$"#, options: .regularExpression) != nil else { throw Failure(text: tr("Its conversation was not found there.")) }
            folder = home + "/.codex/sessions/" + day
        }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let file = URL(fileURLWithPath: folder + "/" + c.name)
        try c.data.write(to: file, options: .withoutOverwriting)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    // MARK: What the question says

    /// Work that is only in one place; nil if there is none.
    static func pending(_ uncommitted: Int, _ unpushed: Int) -> String? {
        var parts: [String] = []
        if uncommitted > 0 { parts.append(uncommitted == 1 ? tr("1 file without commit") : tr("\(uncommitted) files without commit")) }
        if unpushed > 0 { parts.append(unpushed == 1 ? tr("1 commit without push") : tr("\(unpushed) commits without push")) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    static func question(_ t: There, host: String, branchHere: String?) -> String {
        var s = [tr("The conversation is copied and goes on in the project's folder on this Mac. The one on \(host) is closed, not deleted. No file of the project is moved or changed.")]
        if let b = t.branch {
            if let p = pending(t.uncommitted, t.unpushed) {
                s.append(tr("⚠️ Only on \(host): \(p). To have it here, cancel and ask the agent there to commit and push."))
            } else { s.append(tr("Everything there is in the repository. If this Mac doesn't have it yet, do a git pull.")) }
            if let h = branchHere, h != b { s.append(tr("There it is on the branch \(b); here, on \(h).")) }
        } else if t.uncommitted > 0 {
            s.append(tr("⚠️ Its folder on \(host) has no git repository: the files it has there (\(t.uncommitted)) stay there."))
        }
        return s.joined(separator: "\n\n")
    }
}
