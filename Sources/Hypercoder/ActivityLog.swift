import Foundation

/// A plain text record, on this Mac only, of the projects you go to and the sessions that start in each,
/// to find out later why a session ended up in a project. No conversation text is written.
enum ActivityLog {
    static var file: URL {
        // A copy under test writes in its own.
        if DebugSnapshot.isOn { return FileManager.default.temporaryDirectory.appendingPathComponent("hypercoder-activity.log") }
        return Paths.home.appendingPathComponent("Library/Logs/Hypercoder/activity.log")
    }
    /// Above this the file is set aside as `activity.log.1`, replacing the previous one.
    private static let limit = 1_000_000

    /// One line: time, event, project folder and details, separated by tabs.
    static func line(_ event: String, project: String, _ details: [String], at date: Date = Date()) -> String {
        let time = date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash)
            .time(includingFractionalSeconds: true).timeSeparator(.colon).timeZone(separator: .colon))
        return ([time, event, project] + details)
            .map { $0.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ") }
            .joined(separator: "\t") + "\n"
    }

    static func write(_ event: String, project: String, _ details: String...) {
        append(line(event, project: project, details), to: file, limit: limit)
    }

    /// Everything it still has, oldest first.
    static func text() -> String {
        [file.appendingPathExtension("1"), file].map { (try? String(contentsOf: $0, encoding: .utf8)) ?? "" }.joined()
    }

    static func append(_ text: String, to file: URL, limit: Int) {
        let fm = FileManager.default
        if let size = (try? fm.attributesOfItem(atPath: file.path))?[.size] as? Int, size > limit {
            let old = file.appendingPathExtension("1")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: file, to: old)
        }
        if !fm.fileExists(atPath: file.path) {
            try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            fm.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let h = try? FileHandle(forWritingTo: file) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: Data(text.utf8))
    }
}
