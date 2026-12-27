import Foundation

/// A session that was in the middle of something when Hypercoder, or the whole Mac, stopped.
struct CutSession: Equatable, Codable {
    let info: LiveInfo
    let title: String
    /// Last time it was seen working.
    let at: Date
}

/// What was working, written to disk all the time: after a power cut or a crash there is no chance to save anything.
struct WorkRecord: Equatable, Codable {
    var working: [CutSession] = []
    /// Cut some time before and not taken up again yet.
    var cut: [CutSession] = []

    /// Busy, or stopped halfway to ask you for something. On another machine it goes on without us.
    static func isWorking(_ l: LiveInfo) -> Bool {
        guard !l.isAutomatic, l.host == nil else { return false }
        return l.status == "busy" || (!["", "idle"].contains(l.status) && l.promptedAt > 0)
    }

    /// At launch: everything that was working and whose process is gone, plus what was already pending. Newest first.
    func cutNow(live: [LiveInfo]) -> [CutSession] {
        let gone = working.filter { w in !live.contains { $0.sessionId == w.info.sessionId && $0.pid == w.info.pid } }
        let ids = Set(working.map(\.info.sessionId))
        return Self.pending(gone + cut.filter { !ids.contains($0.info.sessionId) }, live: live).sorted { $0.at > $1.at }
    }

    /// Reopening one isn't taking it up again: it stays until you write in it.
    static func pending(_ list: [CutSession], live: [LiveInfo]) -> [CutSession] {
        list.filter { c in !live.contains { $0.sessionId == c.info.sessionId && $0.promptedAt / 1000 > c.at.timeIntervalSince1970 } }
    }

    // MARK: On disk

    /// Copies of the app with another identifier (tests) keep their own.
    static var file: URL {
        let id = Bundle.main.bundleIdentifier ?? "dev"
        return Paths.home.appendingPathComponent("Library/Application Support/Hypercoder/" + (id == "com.horacio.hypercoder" ? "working.json" : "working-\(id).json"))
    }

    static func read(_ file: URL) -> WorkRecord {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(WorkRecord.self, from: $0) } ?? WorkRecord()
    }

    /// Written aside, forced down to the disk and swapped, so a power cut leaves either the old one or the new one.
    func write(to file: URL) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        let fm = FileManager.default, new = file.appendingPathExtension("new")
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard fm.createFile(atPath: new.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let h = try? FileHandle(forWritingTo: new) else { return }
        do {
            try h.write(contentsOf: data)
            if fcntl(h.fileDescriptor, F_FULLFSYNC) == -1 { fsync(h.fileDescriptor) }
            try h.close()
        } catch { return }
        rename(new.path, file.path)
    }
}

extension AppStore {
    /// The reminder: the cut sessions that aren't doing something again.
    var shownCut: [CutSession] {
        cutSessions.filter { c in
            let id = c.info.sessionId
            return !isHidden(c.info.cwd) && !hiddenAsArchived(id) && !DayStore.shared.isSnoozed(id) && DayStore.shared.returned[id] == nil
                && !live.contains { $0.sessionId == id && $0.status != "idle" }
        }
    }

    func forgetCut(_ id: String) {
        cutSessions.removeAll { $0.info.sessionId == id }
        recordWork()
    }
}
