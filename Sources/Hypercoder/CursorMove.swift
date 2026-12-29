import Foundation
import SQLite3

/// A conversation of Cursor's program, as a copy with an id of its own that can go on in another folder or machine.
/// It is a small database (~/.grok/agent-host/sessions/<id>) and a text of what was said (projects/<folder>/agent-transcripts/<id>).
/// Those files are Cursor's own: if they are not as expected, nothing is copied. The original is only read.
enum CursorMove {
    static let host = ".grok/agent-host"
    /// Taken when they are there; the first two always must be.
    static let files = ["session.sqlite", "meta.json", "session.sqlite-wal", "grok-session-model", "grok-session-effort"]
    private static let text = "said.jsonl", unknown = "@FOLDER@"
    private static var strange: BringBack.Failure { .init(text: tr("This version of Cursor saves its sessions in another way, so it was not copied.")) }

    /// Cursor's name for a folder's data.
    static func slug(_ path: String) -> String {
        path.replacingOccurrences(of: "[^A-Za-z0-9]+", with: "-", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    // MARK: To the server

    /// What `receive` expects.
    static func pack(id old: String, as id: String, said: URL, title: String, home: String = NSHomeDirectory()) throws -> Data {
        try withFolder { dir in
            let fm = FileManager.default
            for f in files where fm.fileExists(atPath: "\(home)/\(host)/sessions/\(old)/\(f)") {
                try fm.copyItem(atPath: "\(home)/\(host)/sessions/\(old)/\(f)", toPath: "\(dir)/\(f)")
            }
            try fm.copyItem(atPath: said.path, toPath: "\(dir)/\(text)")
            try change(dir, from: old, to: id, folder: unknown, title: title)
            guard let d = ServerFiles.program("/usr/bin/tar", ["--no-mac-metadata", "--no-xattrs", "-cf", "-", "-C", dir, "."]) else { throw strange }
            return d
        }
    }

    /// Command that saves it there, from its input. Never replaces a session.
    static func receive(_ dir: String, id: String) -> String {
        Remote.makeFolder + "\n" + "dir=\(Remote.quote(dir)) id=\(Remote.quote(id))\n" + #"""
        set -e
        make_folder "$dir"
        d=$(cd "$HOME/$dir" && pwd -P)
        A="$HOME/.grok/agent-host"
        umask 077
        mkdir -p "$A/sessions"
        [ ! -e "$A/sessions/$id" ]
        t=$(mktemp -d "$A/hc.XXXXXX")
        trap 'rm -rf "$t"' EXIT
        tar xf - -C "$t"
        sed "s|@FOLDER@|$d|" "$t/meta.json" > "$t/meta.new"
        mv "$t/meta.new" "$t/meta.json"
        p="$A/projects/$(printf %s "$d" | LC_ALL=C sed -E 's/[^A-Za-z0-9]+/-/g; s/^-//; s/-$//')/agent-transcripts/$id"
        mkdir -p "$p"
        mv "$t/said.jsonl" "$p/$id.jsonl"
        mv "$t" "$A/sessions/$id"
        trap - EXIT
        """#
    }

    // MARK: From the server

    /// Saves on this Mac what the script of `BringBack` gave; its new id.
    static func save(_ d: Data, there: BringBack.There, project: String, title: String, home: String = NSHomeDirectory()) throws -> String {
        let old = String((there.file as NSString).lastPathComponent.dropLast(6)), id = UUID().uuidString.lowercased()
        let folder = MacFiles.realPath(project) ?? project, fm = FileManager.default
        return try withFolder { dir in
            guard UUID(uuidString: old) != nil, ServerFiles.program("/usr/bin/tar", ["-xf", "-", "-C", dir] + ["--no-same-owner"], d) != nil else { throw strange }
            let got = try fm.contentsOfDirectory(atPath: dir)
            guard Set(got).isSubset(of: Set(files + ["\(old).jsonl"])), got.contains("\(old).jsonl"),
                  got.allSatisfy({ (try? fm.attributesOfItem(atPath: "\(dir)/\($0)"))?[.type] as? FileAttributeType == .typeRegular }) else { throw strange }
            try change(dir, from: old, to: id, folder: folder, title: title)
            let said = "\(home)/\(host)/projects/\(slug(folder))/agent-transcripts/\(id)", to = "\(home)/\(host)/sessions/\(id)"
            let mine: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
            try fm.createDirectory(atPath: said, withIntermediateDirectories: true, attributes: mine)
            try fm.moveItem(atPath: "\(dir)/\(old).jsonl", toPath: "\(said)/\(id).jsonl")
            try fm.createDirectory(atPath: "\(home)/\(host)/sessions", withIntermediateDirectories: true, attributes: mine)
            try fm.copyItem(atPath: dir, toPath: to)
            return id
        }
    }

    // MARK: The copy

    private static func withFolder<T>(_ body: (String) throws -> T) throws -> T {
        let dir = NSTemporaryDirectory() + "hc-cursor-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(atPath: dir) }
        return try body(dir)
    }

    /// Gives the copy in `dir` its id, folder and title.
    private static func change(_ dir: String, from old: String, to id: String, folder: String, title: String) throws {
        let meta = URL(fileURLWithPath: dir + "/meta.json")
        guard let d = try? Data(contentsOf: meta), var o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              (o["schemaVersion"] as? NSNumber)?.intValue == 1, o["sessionId"] as? String == old else { throw strange }
        o["sessionId"] = id; o["workspacePaths"] = [folder]; o["title"] = title
        try JSONSerialization.data(withJSONObject: o, options: .withoutEscapingSlashes).write(to: meta)

        var h: OpaquePointer?
        defer {
            sqlite3_close(h)
            // Its log is already empty; the system leaves this one behind.
            try? FileManager.default.removeItem(atPath: dir + "/session.sqlite-shm")
        }
        guard sqlite3_open_v2(dir + "/session.sqlite", &h, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { throw strange }
        let key = "agentHost:sessionManifest"
        // What was still in the separate log goes in, so the copy is a single file.
        guard ask(h, "PRAGMA journal_mode=DELETE") == "delete", ask(h, "PRAGMA quick_check") == "ok",
              let v = ask(h, "SELECT value FROM ItemTable WHERE key = ?", [key]),
              var m = try? JSONSerialization.jsonObject(with: Data(v.utf8)) as? [String: Any],
              (m["manifestVersion"] as? NSNumber)?.intValue == 1, m["sessionId"] as? String == old else { throw strange }
        m["sessionId"] = id
        let new = String(decoding: try JSONSerialization.data(withJSONObject: m, options: .withoutEscapingSlashes), as: UTF8.self)
        _ = ask(h, "UPDATE ItemTable SET value = ? WHERE key = ?", [new, key])
        guard ask(h, "SELECT value FROM ItemTable WHERE key = ?", [key]) == new else { throw strange }
    }

    private static func ask(_ h: OpaquePointer?, _ sql: String, _ values: [String] = []) -> String? {
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(h, sql, -1, &st, nil) == SQLITE_OK else { return nil }
        for (i, v) in values.enumerated() { sqlite3_bind_text(st, Int32(i + 1), v, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        guard sqlite3_step(st) == SQLITE_ROW, let t = sqlite3_column_text(st, 0) else { return nil }
        return String(cString: t)
    }
}
