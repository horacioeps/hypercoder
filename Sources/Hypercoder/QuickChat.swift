import AppKit

// «Quick Chat»: a project for questions that belong to no project. Its folder tells the agent to answer as in a chat, and
// where your other projects are, so that it can look things up in them.

enum QuickChat {
    static let name = "Quick Chat"
    /// Where it is, once known: every row of the lists asks.
    @MainActor static var folder: String?

    /// Its instructions, in the two files the agents read. If you change them, yours stay.
    static let rules = """
    # Quick Chat

    This folder is for conversations, not for a software project.

    - Answer as in a chat: first the answer, then only the detail that helps, in the language of the question.
    - Don't create or change files, here or anywhere else, unless you are asked to. Nothing has to be saved, committed or logged at the end.
    - `my-projects.md` lists this person's projects: where each one is and its latest sessions. When a question has to do with one, read what you need from its folder (start with its README), and say which files you used.
    - Read only what the question needs. Leave alone files with keys, passwords or tokens.
    - If something may have changed lately, search the web and give the source.

    """

    static func list(_ projects: [(name: String, path: String, titles: [String])], vault: String?) -> String {
        var out = "# My projects\n\nHypercoder writes this file again with each new chat: what you add here is lost.\n"
        if let vault { out += "\nNotes, in Obsidian: `\(vault)`\n" }
        for p in projects { out += "\n## \(p.name)\n\n`\(p.path)`\n" + (p.titles.isEmpty ? "" : "\n" + p.titles.map { "- \($0)\n" }.joined()) }
        return out
    }

    /// Claude may read those folders without asking each time; not the files with keys. The rest of the Mac, asking.
    static func settings(reads folders: [String]) -> Data {
        let keys = [".env", ".env.*", "*.pem", "*.key", "*.p12", "*.pfx", "*.kdbx", "id_rsa*", "id_ed25519*", "secrets*", "credentials*", "token*.json"]
        let o: [String: Any] = ["permissions": ["allow": folders.map { "Read(/\($0)/**)" } + ["WebSearch", "WebFetch"], "deny": keys.map { "Read(//**/\($0))" }]]
        return (try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    /// The folders that hold several projects, and the projects that are in none of them.
    static func folders(of projects: [String]) -> [String] {
        let parents = Dictionary(grouping: projects.map(normPath), by: { ($0 as NSString).deletingLastPathComponent })
        let home = normPath(Paths.home.path)
        let found = parents.flatMap { parent, inside in inside.count > 1 && isInside(parent, home) && parent != home ? [parent] : inside }
        return found.filter { f in !found.contains { $0 != f && isInside(f, $0) } }.sorted()
    }

    static func prepare(_ folder: String, list: String, settings: Data) throws {
        let fm = FileManager.default, u = URL(fileURLWithPath: folder)
        try fm.createDirectory(at: u.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        for n in ["CLAUDE.md", "AGENTS.md"] where !fm.fileExists(atPath: u.appendingPathComponent(n).path) {
            try rules.write(to: u.appendingPathComponent(n), atomically: true, encoding: .utf8)
        }
        try list.write(to: u.appendingPathComponent("my-projects.md"), atomically: true, encoding: .utf8)
        // What you approve yourself goes to settings.local.json, which stays.
        try settings.write(to: u.appendingPathComponent(".claude/settings.json"), options: .atomic)
    }
}

extension AppStore {
    /// Beside most of your projects, the first time; then, wherever it was.
    var quickChatFolder: String {
        if let f = QuickChat.folder { return f }
        let f = normPath(findQuickChat())
        QuickChat.folder = f
        return f
    }
    private func findQuickChat() -> String {
        if DebugSnapshot.isOn { return "/private" + FileManager.default.temporaryDirectory.appendingPathComponent("hypercoder-quick/\(QuickChat.name)").path }
        if let f = UserDefaults.standard.string(forKey: "quickChatFolder"), FileManager.default.fileExists(atPath: f) { return f }
        let f = ((NewProject.usualBase(projects.map(\.path)) ?? Paths.home.appendingPathComponent("Documents").path) as NSString).appendingPathComponent(QuickChat.name)
        return f
    }
    func isQuickChat(_ path: String?) -> Bool { path.map { normPath($0) == quickChatFolder } ?? false }

    /// A new conversation in it.
    func openQuickChat() {
        let folder = quickChatFolder, open = projects.map(\.path), use = lastUse, cursor = useCursorRecents
        Task {
            let known = await Task.detached { ProjectHistory.load(open: open, lastUse: use, cursorRecents: cursor).recent.map(\.path) }.value
            var seen = Set<String>()
            // Those hidden in the work view stay out, as in the lists.
            let paths = (open + known).map(normPath).filter { $0 != normPath(folder) && !isHidden($0) && seen.insert($0).inserted }
            let list = paths.map { p in (name: ProjectNames.shown(p), path: p, titles: (scanned[p] ?? []).prefix(6).map { String(title(of: $0).prefix(100)) }) }
            let vault = ProjectNotes.shared.vault
            do {
                try QuickChat.prepare(folder, list: QuickChat.list(list, vault: vault), settings: QuickChat.settings(reads: QuickChat.folders(of: paths) + (vault.map { [$0] } ?? [])))
            } catch { promptNote = error.localizedDescription; NSSound.beep(); return }
            UserDefaults.standard.set(folder, forKey: "quickChatFolder")
            if !projectKinds.isEmpty, kind(of: folder) == nil { setKind(.work, of: folder) }
            showPicker = false; showTasks = false
            FlowStore.shared.panel = nil
            addProject(folder, via: "quick-chat")
            let kind = agent(for: folder)
            guard isInstalled(kind) else { return }
            launch(id: UUID().uuidString.lowercased(), project: normPath(folder), cwd: normPath(folder), resume: false, kind: kind)
        }
    }
}
