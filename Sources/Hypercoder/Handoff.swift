import AppKit

/// Another app of mine (Faena) asks for a new Claude session: it leaves a file in `requests/` and posts
/// «com.horacio.hypercoder.request». If Hypercoder was closed, the file is read when it opens.
/// A file and not a link, so that no web page can start a session.
struct SessionRequest: Decodable {
    let project: String
    /// First message; it is sent at once.
    let prompt: String
    var name: String?
    /// As in `claude --permission-mode` and `--effort`.
    var mode: String?
    var effort: String?
    /// Gets the link to the session, as when you start from a task here.
    var task: FaenaTask?

    static let modes: Set<String> = ["auto", "acceptEdits", "bypassPermissions", "plan"]
    static let efforts: Set<String> = ["low", "medium", "high", "xhigh", "max"]

    /// What goes after `claude --session-id …`. The «--» keeps a message that starts with a dash from being an option.
    var arguments: [String] {
        var a: [String] = []
        if let mode, Self.modes.contains(mode) { a += ["--permission-mode", mode] }
        if let effort, Self.efforts.contains(effort) { a += ["--effort", effort] }
        if let name = name.map({ String($0.filter { !$0.isNewline }.prefix(80)) }), !name.isEmpty { a += ["--name", name] }
        return a + ["--", prompt]
    }
}

enum Handoff {
    static var folder: URL {
        if let p = ProcessInfo.processInfo.environment["HYPERCODER_REQUESTS"] { return URL(fileURLWithPath: p) }
        return Paths.home.appendingPathComponent("Library/Application Support/Hypercoder/requests")
    }

    static func start() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.horacio.hypercoder.request"), object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { open() } }
        // Once the window and the projects are there.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { open() } }
    }

    /// Reads the waiting requests and deletes them: that tells the other app they have arrived.
    /// One nobody picked up in two minutes is thrown away: a session must not start on its own days later.
    static func take(from folder: URL, now: Date = Date()) -> [SessionRequest] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }.compactMap { f in
            defer { try? FileManager.default.removeItem(at: f) }
            guard let at = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  now.timeIntervalSince(at) < 120, let d = try? Data(contentsOf: f) else { return nil }
            return try? JSONDecoder().decode(SessionRequest.self, from: d)
        }
    }

    @MainActor private static func open() {
        for r in take(from: folder) { AppStore.shared.start(r) }
    }
}

extension AppStore {
    func start(_ r: SessionRequest) {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: r.project, isDirectory: &isFolder), isFolder.boolValue, !r.prompt.isEmpty else { return }
        if !DebugSnapshot.isOn { NSApp.activate(ignoringOtherApps: true) }
        // Asked for by name: the work view can't leave it out of sight.
        if isHidden(normPath(r.project)) { toggleHidingPersonal() }
        showTasks = false
        showPicker = false
        addProject(r.project, via: "faena")
        guard let project = currentPath, normPath(project) == normPath(r.project) else { return }
        FlowStore.shared.panel = nil
        let id = UUID().uuidString.lowercased()
        if let t = r.task { taskDrafts[id] = TaskDraft(text: "", task: t, written: true) } // only the link is left to do
        launch(id: id, project: project, cwd: project, resume: false, opening: r.arguments)
        setToReview(true, id) // it works on its own: you'll have to see what it did
    }
}
