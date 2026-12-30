import AppKit
import SwiftUI

/// A session that runs on another machine over SSH: this Mac only holds the connection.
/// There it lives inside tmux, so it goes on when Hypercoder quits, the Mac sleeps or the network drops.
struct RemoteSession: Codable, Equatable {
    let id: String
    let project: String
    let host: String
    let kind: AgentKind
    /// Theme it was started with: the program keeps it when you reconnect.
    var light: Bool
    var title: String?
    /// The title is yours: the program's no longer replaces it.
    var named = false
    var modified = Date()
    /// Page of a cloud session, once created.
    var url: String?
    /// Its folder there, from the home folder. Sessions started before 0.27.0 don't have it: they share one for each project.
    var folder: String?
    /// Not started yet: the server is prepared first.
    var fresh: Bool?
    /// Local model it was started with.
    var model: String?
    /// On Claude's or Cursor's cloud instead of a machine of yours.
    var isCloud: Bool { host.isEmpty }
    var dir: String { folder ?? "hypercoder/" + Remote.folder(for: project) }
}

enum Remote {
    /// Something ssh takes as a machine name, never as an option.
    static func isValidHost(_ h: String) -> Bool {
        h.range(of: "^[A-Za-z0-9_][A-Za-z0-9._@-]*$", options: .regularExpression) != nil
    }

    /// Machines in the Settings text, without repeats.
    static func hosts(_ text: String) -> [String] {
        var out: [String] = []
        for h in text.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace }).map(String.init) where isValidHost(h) && !out.contains(h) { out.append(h) }
        return out
    }

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Folder of the project there (~/hypercoder/<name>), without accents or odd characters.
    static func folder(for project: String) -> String {
        let name = (project as NSString).lastPathComponent.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
        let clean = name.replacingOccurrences(of: "[^A-Za-z0-9._-]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
        return clean.isEmpty ? "project" : clean
    }

    /// Folder of a new session there: one for each project and, inside, one for each session.
    static func sessionFolder(project: String, id: String, day: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return "\(root)/\(folder(for: project))/\(f.string(from: day))-\(id.prefix(8))"
    }
    static let root = "Hypercoder-remote-mac"

    /// Shell function that makes a session's folder. If the project already has its own there (~/hypercoder/<project>, with files),
    /// the session's is a link to it, so it works on what is already there.
    static let makeFolder = #"""
    make_folder() {
      [ -d "$HOME/$1" ] && return
      p=${1#*/}; p=${p%/*}
      mkdir -p "$HOME/${1%/*}"
      if [ "${1%%/*}" = Hypercoder-remote-mac ] && [ -n "$(ls -A "$HOME/hypercoder/$p/" 2>/dev/null)" ]; then ln -s "$HOME/hypercoder/$p" "$HOME/$1"
      else mkdir -p "$HOME/$1"; fi
    }
    """#

    static let sshOptions = ["-o", "ClearAllForwardings=yes", "-o", "ConnectTimeout=10", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=3"]

    /// What the terminal runs: connects, and connects again whenever the connection (not the session) is lost.
    /// `extra`: more arguments for the agent, which may have several lines; they only count when it starts.
    /// `setup`: what prepares the server before the first time; it is tried again, too, until there is connection.
    static func command(_ r: RemoteSession, setup: [String] = [], trusts: Bool = false, extra: [String] = []) -> (path: String, args: [String]) {
        let b64 = Data(script.utf8).base64EncodedString()
        let there = "mkdir -p ~/hypercoder/.hc && cd ~/hypercoder/.hc && echo \(b64) | base64 -d > run.$$ && mv run.$$ run.sh && exec bash -l run.sh open \(r.kind.rawValue) \(quote(r.id)) \(quote(r.dir)) \(r.light ? "light" : "dark") \(trusts ? "trust" : "ask") \(extra.isEmpty ? "-" : Data(extra.map { $0 + "\0" }.joined().utf8).base64EncodedString())"
        let lost = tr("No connection to \(r.host). Trying again in 5 seconds… (does it need a VPN?)")
        let loop = """
        said=$(mktemp); trap 'rm -f "$said"' EXIT
        ready=\(setup.isEmpty ? "yes" : "")
        while :; do
          if [ -z "$ready" ]; then \(setup.isEmpty ? ":" : setup.map(quote).joined(separator: " ")); [ $? -ne 255 ] && ready=yes; fi
          : > "$said"
          if [ -n "$ready" ]; then
            began=$(date +%s)
            /usr/bin/ssh -t "$@" 2>"$said"
            r=$?
            # It ended, or it couldn't start. If tmux dies there (the server restarts), it is 1 after a while.
            if [ $r -eq 0 ] || { [ $r -lt 128 ] && [ $(($(date +%s) - began)) -lt 10 ]; }; then cat "$said"; exit $r; fi
          fi
          printf '\\033]2;hc-link|lost|%s\\007' "$(grep -v '^Killed by signal' "$said" | grep . | tail -1 | tr -d '[:cntrl:]' | cut -c1-200)"
          printf '\\033[?1049l\\033[?1000l\\033[?1002l\\033[?1003l\\033[?1006l\\033[?2004l\\r\\n%s\\r\\n' \(quote(lost))
          sleep 5
        done
        """
        return ("/bin/sh", ["-c", loop, "hypercoder-ssh"] + sshOptions + [r.host, there])
    }

    /// Asks which agents that machine has; it changes nothing there. nil if there's no connection.
    static func check(_ host: String, then done: @escaping @Sendable (String?) -> Void) {
        let b64 = Data(script.utf8).base64EncodedString()
        run("/usr/bin/ssh", sshOptions + ["-o", "BatchMode=yes", host, "echo \(b64) | base64 -d | bash -l -s check"], then: done)
    }

    /// Ends the session there. The conversation stays in that machine.
    static func end(_ r: RemoteSession, then done: @escaping @Sendable (Bool) -> Void = { _ in }) {
        run("/usr/bin/ssh", sshOptions + ["-o", "BatchMode=yes", r.host, "tmux -S ~/hypercoder/.hc/tmux.sock kill-session -t \(quote("=hc-" + r.id))"]) { done($0 != nil) }
    }

    /// Copies files there and gives their paths on that machine (nil if it fails).
    static func upload(_ files: [URL], to host: String, then done: @escaping @MainActor ([String]?) -> Void) {
        let batch = String(UUID().uuidString.prefix(8)).lowercased()
        let dir = "hypercoder/.hc/files/\(batch)"
        // A single file of normal size goes in the same connection, which takes half the time.
        if files.count == 1, let f = files.first, let v = try? f.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
           v.isRegularFile == true, (v.fileSize ?? .max) < 30_000_000, let data = try? Data(contentsOf: f) {
            let name = f.lastPathComponent
            run("/usr/bin/ssh", sshOptions + ["-o", "BatchMode=yes", host, "mkdir -p ~/\(dir) && cd ~/\(dir) && cat > \(quote("./" + name)) && pwd"], input: data) { out in
                let base = out?.split(separator: "\n").last.map(String.init).flatMap { $0.hasPrefix("/") ? $0 : nil }
                DispatchQueue.main.async { MainActor.assumeIsolated { done(base.map { [$0 + "/" + name] }) } }
            }
            return
        }
        run("/usr/bin/ssh", sshOptions + ["-o", "BatchMode=yes", host, "mkdir -p ~/\(dir) && cd ~/\(dir) && pwd"]) { out in
            guard let base = out?.split(separator: "\n").last.map(String.init), base.hasPrefix("/") else {
                DispatchQueue.main.async { MainActor.assumeIsolated { done(nil) } }
                return
            }
            run("/usr/bin/scp", ["-q", "-r"] + sshOptions + ["-o", "BatchMode=yes"] + files.map(\.path) + ["\(host):\(dir)/"]) { ok in
                DispatchQueue.main.async { MainActor.assumeIsolated { done(ok == nil ? nil : files.map { base + "/" + $0.lastPathComponent }) } }
            }
        }
    }

    /// Command that saves there, from its input, a conversation started on this Mac.
    static func receive(_ r: RemoteSession, claudeId: String) -> String {
        makeFolder + "\nmake_folder \(quote(r.dir)) && d=$(cd ~/\(quote(r.dir)) && pwd -P | sed 's/[^A-Za-z0-9]/-/g') && mkdir -p ~/.claude/projects/$d && cat > ~/.claude/projects/$d/\(claudeId).jsonl"
    }

    /// `path`: under ~/.codex/sessions. If it's already there, that copy may have gone on: it is kept.
    static func receive(_ r: RemoteSession, codexId: String, path: String) -> String {
        let f = "~/.codex/sessions/" + quote(path), dir = "~/.codex/sessions/" + quote((path as NSString).deletingLastPathComponent)
        return makeFolder + "\nmake_folder \(quote(r.dir)) && mkdir -p \(dir) ~/hypercoder/.hc/ids && { [ -e \(f) ] || cat > \(f); } && echo \(quote(codexId)) > ~/hypercoder/.hc/ids/\(quote(r.id))"
    }

    /// Runs a program off the main thread and gives what it printed, or nil if it failed.
    static func run(_ path: String, _ args: [String], input: Data? = nil, then done: @escaping @Sendable (String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            p.environment = ShellEnv.get().env
            let stdin = Pipe()
            if input != nil { p.standardInput = stdin } else { p.standardInput = FileHandle.nullDevice }
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { done(nil); return }
            if let input {
                let w = stdin.fileHandleForWriting
                _ = fcntl(w.fileDescriptor, F_SETNOSIGPIPE, 1) // the program may end without reading it all
                try? w.write(contentsOf: input)
                try? w.close()
            }
            let d = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            done(p.terminationStatus == 0 ? String(decoding: d, as: UTF8.self) : nil)
        }
    }

    /// Which question of the program this is the terminal's automatic answer to; nil if it's something you typed.
    static func reply(_ d: ArraySlice<UInt8>) -> String? {
        let s = String(decoding: d, as: UTF8.self)
        if s.hasPrefix("\u{1b}P") { return "dcs" }
        // Text and background colour are two questions, asked together.
        if s.hasPrefix("\u{1b}]") { return "osc" + s.dropFirst(2).prefix { $0.isNumber } }
        if s.hasSuffix("c"), s.hasPrefix("\u{1b}[?") { return "da1" }
        if s.hasSuffix("c"), s.hasPrefix("\u{1b}[>") { return "da2" }
        return nil
    }

    /// Ctrl+V, plain or in the extended keyboard encodings.
    static func isControlV(_ d: ArraySlice<UInt8>) -> Bool {
        ["\u{16}", "\u{1b}[118;5u", "\u{1b}[118;5:1u", "\u{1b}[27;5;118~"].contains(String(decoding: d, as: UTF8.self))
    }

    /// Session name in a terminal title («✳ Topic», «Topic - grok»); nil if it says nothing about the conversation.
    static func sessionTitle(_ title: String, folder: String, host: String) -> String? {
        guard !title.hasPrefix("~"), !title.hasPrefix("/") else { return nil } // a folder
        var t = title
        while let f = t.unicodeScalars.first, !CharacterSet.alphanumerics.contains(f), !"«¿¡\"(".unicodeScalars.contains(f) { t.unicodeScalars.removeFirst() }
        for tail in [" - grok", " - Cursor Agent", " | " + folder] where t.hasSuffix(tail) { t.removeLast(tail.count) }
        t = t.trimmingCharacters(in: .whitespaces)
        let generic = ["", "claude", "claude code", "codex", "local", "grok", "cursor", "cursor agent", "cursor-agent", "bash", "tmux", "node", folder.lowercased(), host.lowercased()]
        guard !generic.contains(t.lowercased()), !t.contains("@") else { return nil }
        return shortTitle(t)
    }

    /// Runs on the other machine (Linux). `open` attaches to the session or starts it; `inner` is what runs inside tmux.
    /// Shell function that prints what the agent there is told.
    static let guideFunction = "guide() {\n  cat <<'GUIDE'\n" + MacBridge.guide + "\nGUIDE\n}"

    static let script = makeFolder + "\n" + LocalAgent.function + "\n" + guideFunction + "\n" + scriptBody
    private static let scriptBody = #"""
    # Written by Hypercoder on every connection; changes here are lost.
    H="$HOME/hypercoder/.hc"
    [ "$1" = check ] || { mkdir -p "$H/ids"; chmod 700 "$H"; }

    newest() {
      for p in "$@"; do
        [ -x "$p" ] || continue
        v=$(timeout 10 "$p" --version </dev/null 2>/dev/null | grep -oE '[0-9]+(\.[0-9]+)+' | head -1)
        [ -n "$v" ] && echo "$v $p"
      done | sort -V | tail -1 | cut -d' ' -f2-
    }
    last() { ls -d "$@" 2>/dev/null | sort -V | tail -1; }
    family() { [ -n "$1" ] || return; echo "$1"; for c in $(pgrep -P "$1"); do family "$c"; done; }

    program() {
      case "$1" in
        claude) newest "$(command -v claude)" "$(last "$HOME"/.cursor/extensions/anthropic.claude-code-*/resources/native-binary/claude)";;
        codex) newest "$(command -v codex)" "$(last "$HOME"/.cursor/extensions/openai.chatgpt-*/bin/linux-*/codex)";;
        cursor) command -v cursor-agent;;
        local) command -v python3;;
      esac
    }

    # One line per agent: hc|agent|version|what it says about your account (only whether there is one).
    check_one() {
      exe=$(program "$1")
      [ -n "$exe" ] || { echo "hc|$1||missing"; return; }
      case "$1" in claude) ask="auth status";; codex) ask="login status";; cursor) ask="status";; esac
      v=$(timeout 10 "$exe" --version </dev/null 2>/dev/null | head -1 | tr -d '|')
      a=$(timeout 15 "$exe" $ask </dev/null 2>&1)
      case "$a" in
        *'"loggedIn": false'*|*[Nn]"ot logged in"*) a=no;;
        *'"loggedIn": true'*|*"ogged in"*) a=yes;;
        *) a=unknown;;
      esac
      echo "hc|$1|$v|$a"
    }
    check() {
      command -v tmux >/dev/null && echo "hc|tmux||yes" || echo "hc|tmux||missing"
      for k in claude codex cursor; do check_one $k & done
      command -v python3 >/dev/null && local_agent | timeout 25 python3 - --list 2>/dev/null &
      wait
    }

    # Codex chooses its own session id. It is in the path of the file it keeps open; if that can't be read,
    # the first conversation started in this folder since then that no other session here has.
    watch_codex() {
      while sleep 3 && kill -0 "$1" 2>/dev/null; do
        f=$(for p in $(family "$1"); do ls -l "/proc/$p/fd" 2>/dev/null; done | grep -oE 'rollout-[^/]*\.jsonl' | sort | head -1)
        if [ -z "$f" ]; then
          for c in $(find "$HOME/.codex/sessions" -name 'rollout-*.jsonl' -newer "$H/ids/$2.start" 2>/dev/null | sort); do
            head -1 "$c" | grep -qF "\"cwd\":\"$PWD\"" || continue
            n=${c%.jsonl}; grep -qsxF "${n: -36}" "$H"/ids/* && continue
            f=${c##*/}; break
          done
        fi
        [ -n "$f" ] && { f=${f%.jsonl}; echo "${f: -36}" > "$H/ids/$2"; rm -f "$H/ids/$2.start"; return; }
      done
    }

    # Claude keeps its title still inside tmux, so whether it works or waits for you comes from the file it
    # publishes, and goes before the title with the marks the other agents use.
    mark_claude() {
      if [ -z "$live" ] || [ ! -f "$live" ]; then
        live=
        for p in $(family "$("${tm[@]}" list-panes -t "=hc-$1:" -F '#{pane_pid}' 2>/dev/null | head -1)"); do
          [ -f "$HOME/.claude/sessions/$p.json" ] && { live="$HOME/.claude/sessions/$p.json"; break; }
        done
      fi
      now=
      [ -n "$live" ] && case "$(grep -oE '"status": ?"[a-z]+"' "$live" 2>/dev/null | head -1)" in
        *busy*) now="⠋ ";;
        *waiting*) now="? Action required - ";;
      esac
      [ "$now" = "$marked" ] || { "${tm[@]}" set -t "=hc-$1:" @hc "$now" 2>/dev/null && marked=$now; }
    }

    # Tells Hypercoder how the session was found.
    link() { printf '\033]2;hc-link|%s\007' "$1"; }
    has_conversation() {
      case "$1" in
        claude) ls "$HOME"/.claude/projects/*/"$2.jsonl";;
        codex) [ -s "$H/ids/$2" ];;
        cursor) ls "$HOME"/.grok/agent-host/projects/*/agent-transcripts/"$2";;
        local) [ -s "$H/local/$2.jsonl" ];;
      esac >/dev/null 2>&1
    }

    # Only if you chose it in Settings: notes the session's folder, and no other, as trusted where each agent
    # notes it when you answer. If anything is unexpected nothing is written, and they ask.
    trust() {
      command -v python3 >/dev/null || return 0
      python3 -I - "$1" "$PWD" <<'PY' 2>/dev/null
    import json, os, re, subprocess, sys, tempfile, time
    kind, folder = sys.argv[1:]
    home = os.path.realpath(os.path.expanduser("~"))
    if not folder.startswith(home + "/"): sys.exit()

    def replace(path, text, mode):
        fd, new = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".hc-trust-")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as f: f.write(text)
            os.chmod(new, mode); os.replace(new, path)
        except BaseException:
            os.unlink(new); raise

    if kind != "cursor":
        # In a repository it is noted for its root. One that begins above this folder holds more than the session: it asks.
        r = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--show-toplevel"], cwd=folder, capture_output=True, text=True)
        if r.returncode == 0 and os.path.realpath(r.stdout.strip()) != folder: sys.exit()
    if kind == "claude":
        path = os.path.realpath(home + "/.claude.json")
        lock = home + "/.claude.json.lock" # the one Claude takes to write it
        for _ in range(50):
            try: os.mkdir(lock); break
            except FileExistsError: time.sleep(0.1)
        else: sys.exit()
        try:
            with open(path, encoding="utf-8") as f: d = json.load(f)
            p = d.setdefault("projects", {}).setdefault(folder, {})
            if p.get("hasTrustDialogAccepted") is not True:
                p["hasTrustDialogAccepted"] = True
                replace(path, json.dumps(d, indent=2, ensure_ascii=False), os.stat(path).st_mode & 0o777)
        finally: os.rmdir(lock)
    elif kind == "codex":
        # It is its “work in this folder without asking for approval”.
        path = os.path.realpath(os.path.join(os.environ.get("CODEX_HOME") or home + "/.codex", "config.toml"))
        if not os.path.isdir(os.path.dirname(path)): sys.exit()
        old, mode = "", 0o600
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f: old = f.read()
            mode = os.stat(path).st_mode & 0o777
        # What you had already answered stays; written in any other form, nothing is added.
        if folder in old or re.search(r"(?m)^\s*(projects\s*[=.]|\[\s*projects\s*\])", old): sys.exit()
        replace(path, old.rstrip() + ("\n\n" if old.strip() else "") + "[projects." + json.dumps(folder, ensure_ascii=False) + ']\ntrust_level = "trusted"\n', mode)
    elif kind == "cursor":
        import fcntl
        path = home + "/.grok/trusted_folders.toml"
        if not os.path.isdir(home + "/.grok"): sys.exit()
        with open(path + ".lock", "a") as l:
            fcntl.flock(l, fcntl.LOCK_EX | fcntl.LOCK_NB)
            old = open(path, encoding="utf-8").read() if os.path.exists(path) else ""
            head = "[folders." + json.dumps(folder, ensure_ascii=False) + "]"
            # Also if you said no: that answer stays.
            if head not in old:
                replace(path, old.rstrip() + ("\n\n" if old.strip() else "") + head + "\ntrusted = true\ndecided_at = %d\n" % time.time(), 0o600)
    PY
      return 0
    }

    inner() {
      kind=$1 id=$2 dir=$3 theme=$4 more=${6:--}
      export COLORTERM=truecolor
      export HYPERCODER_SESSION=$id
      cd -P "$HOME/$dir" || exit 1
      [ "$5" = trust ] && trust "$kind"
      saved=$(cat "$H/ids/$id" 2>/dev/null)
      case "$kind" in
        claude)
          name="Claude Code"
          exe=$(program claude)
          if ls "$HOME"/.claude/projects/*/"$id.jsonl" >/dev/null 2>&1; then set -- --resume "$id"; else set -- --session-id "$id"; fi
          # What it remembers of the project is shared by all its sessions here.
          case "$dir" in Hypercoder-remote-mac/*/*) memory=",\"autoMemoryDirectory\":\"~/${dir%/*}/memory\"";; *) memory=;; esac
          set -- "$@" --settings "{\"theme\":\"$theme\"$memory}" --append-system-prompt "$(guide)";;
        codex)
          name="Codex"
          exe=$(program codex)
          set --
          [ -n "$saved" ] && set -- resume "$saved"
          [ -n "$exe" ] && "$exe" --help 2>/dev/null | grep -q -- --no-daemon && set -- "$@" --no-daemon
          if [ -n "$exe" ] && ! "$exe" login status >/dev/null 2>&1; then "$exe" login --device-auth; fi;;
        cursor)
          name="Cursor CLI"
          exe=$(program cursor)
          # It is dark unless told otherwise; a theme chosen in its settings is kept.
          grep -qsE '^[[:space:]]*theme[[:space:]]*=' "$HOME/.grok/config.toml" ||
            export GROK_THEME=$([ "$theme" = light ] && echo grokday || echo groknight)
          set --
          # Resuming a session without messages would open its session picker instead.
          if ls "$HOME"/.grok/agent-host/projects/*/agent-transcripts/"$id" >/dev/null 2>&1; then set -- --resume "$id"
          elif [ -n "$exe" ] && "$exe" --help 2>/dev/null | grep -q -- --session-id; then set -- --session-id "$id"; fi;;
        local)
          name="Python 3"
          exe=$(program local)
          mkdir -p "$H/local"; chmod 700 "$H/local"
          local_agent > "$H/local/run.$$" && mv "$H/local/run.$$" "$H/local/agent.py"
          set -- "$H/local/agent.py" --file "$H/local/$id.jsonl" --guide "$(guide)";;
      esac
      if [ "$more" != - ]; then
        while IFS= read -r -d '' a; do set -- "$@" "$a"; done < <(printf %s "$more" | base64 -d)
      fi
      if [ -z "$exe" ]; then echo "$name: not installed on $(hostname)"; read -r _; exit 1; fi
      if [ "$kind" = codex ] && [ -z "$saved" ]; then : > "$H/ids/$id.start"; watch_codex $$ "$id" & fi
      began=$SECONDS
      "$exe" "$@"
      r=$?
      if [ $r -ne 0 ] && [ $((SECONDS - began)) -lt 10 ]; then echo; echo "$name: exit $r"; read -r _; fi
      exit $r
    }

    open() {
      command -v tmux >/dev/null || { echo "tmux is not installed on $(hostname)"; exit 1; }
      # A new folder also says it in the file Codex and Cursor read.
      make_folder "$3"
      case "$3" in Hypercoder-remote-mac/*) [ -L "$HOME/$3" ] || [ -n "$(ls -A "$HOME/$3")" ] || guide > "$HOME/$3/AGENTS.md";; esac
      cat > "$H/tmux.conf" <<'CONF'
    set -g default-terminal "tmux-256color"
    set -ga terminal-overrides ",*:Tc"
    set -g status off
    set -g prefix None
    set -g mouse on
    set -g set-titles on
    set -g set-titles-string "#{@hc}#T"
    set -s escape-time 10
    set -s extended-keys on
    set -s set-clipboard on
    set -g focus-events on
    set -g history-limit 50000
    CONF
      safe=${5:-ask} more=${6:--}
      set -- "$1" "$2" "$3" "$4" tmux -u -S "$H/tmux.sock" -f "$H/tmux.conf"
      k=$1 i=$2 d=$3 t=$4; shift 4
      tm=("$@") live= marked=unknown
      "$@" set -g set-titles-string "#{@hc}#T" 2>/dev/null # sessions started by an earlier version
      if [ "$k" = claude ]; then
        mark_claude "$i" # before connecting: what it said last time may be old
        # $$ is the connection; this ends with it.
        while sleep 1 && kill -0 $$ 2>/dev/null; do mark_claude "$i"; done </dev/null >/dev/null 2>&1 &
      fi
      if "$@" has-session -t "=hc-$i" 2>/dev/null; then link alive; exec "$@" attach-session -d -t "=hc-$i"; fi
      if has_conversation "$k" "$i"; then link "resumed|$(cut -d. -f1 /proc/uptime 2>/dev/null)"; else link new; fi
      exec "$@" new-session -s "hc-$i" -c "$HOME/$d" "exec bash -l '$H/run.sh' inner $k $i '$d' $t $safe $more"
    }

    cmd=$1; shift
    case "$cmd" in open) open "$@";; inner) inner "$@";; check) check;; esac
    exit
    """#
}

/// Marks a session that runs on another machine.
struct HostTag: View {
    let host: String
    /// Just the icon, in a narrow list.
    var compact = false
    var lost = false
    var body: some View {
        HStack(spacing: sp(3)) {
            Image(systemName: lost ? "wifi.slash" : host.isEmpty ? "cloud" : "server.rack").font(.system(size: fs(8)))
            if !compact { Text(verbatim: host.isEmpty ? tr("Cloud") : host).font(.system(size: fs(9.5), weight: .semibold)) }
        }
        .padding(.horizontal, sp(4)).padding(.vertical, sp(1))
        .background(RoundedRectangle(cornerRadius: rad(3)).fill((lost ? Color.orange : Color.blue).opacity(lost ? 0.35 : 0.18)))
        .foregroundStyle(.secondary)
        .lineLimit(1).fixedSize()
        .help(lost ? tr("No connection with \(host). Hypercoder keeps trying") : host.isEmpty ? tr("Runs in the cloud: it goes on even if you turn off the Mac") : tr("Runs on \(host): it goes on even if you quit Hypercoder or close the Mac"))
    }
}
