import Foundation
import Darwin

/// A session closed to free its memory but kept in the lists; it resumes when you go back to it.
struct SleepingSession: Equatable {
    let id: String
    let project: String
    let cwd: String
    /// Process that was running it (it can take a moment to disappear).
    let pid: Int32
    /// Unknown in the ones put to sleep before 0.9.0.
    var since: Date? = nil

    /// As saved between launches.
    var saved: [String: String] {
        var d = ["id": id, "project": project, "cwd": cwd, "kind": AgentKind.claude.rawValue, "asleep": "1"]
        if let since { d["since"] = String(since.timeIntervalSince1970) }
        return d
    }
    /// How long it has been asleep or, when that wasn't saved, the age of its last message.
    func label(lastMessage: Date?) -> String {
        if let since { return compactAge(since) }
        if let lastMessage { return tr("last message: \(compactAge(lastMessage))") }
        return ""
    }
    static func since(saved: [String: String]) -> Date? { saved["since"].flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) }
}

/// Why closing a session's process now would lose something.
enum StopBlocker: Equatable {
    case working      // Claude is busy, or its status is unknown
    case asking       // it stopped to ask for permission or an answer
    case draft        // text typed in the terminal and not sent
    case background   // it left a command running
    case scheduled    // it set a timer, a /loop or a monitor, which live inside the process
    case noHistory    // no messages yet: it can't be resumed

    var text: String {
        switch self {
        case .working: return tr("is working")
        case .asking: return tr("is waiting for your answer")
        case .draft: return tr("has unsent text")
        case .background: return tr("has a command running in the background")
        case .scheduled: return tr("has scheduled tasks (/loop or reminders)")
        case .noHistory: return tr("has no messages yet")
        }
    }
}

/// A process launched by a session.
struct ChildProcess: Equatable {
    let name: String
    let started: Date
}

/// Rules, kept apart from the store so they can be tested.
enum SleepPolicy {
    static let shells: Set<String> = ["sh", "bash", "zsh", "fish", "dash"]

    /// Helpers that start with the session (MCP servers), language servers and caffeinate can be closed;
    /// shells and anything launched later are commands Claude left running.
    static func isBackgroundWork(_ p: ChildProcess, sessionStarted: Date) -> Bool {
        if p.name == "caffeinate" || p.name.contains("lsp") { return false }
        return shells.contains(p.name) || p.started > sessionStarted.addingTimeInterval(120)
    }

    static func blockers(status: String?, draft: Bool, hasHistory: Bool, scheduled: Bool,
                         children: [ChildProcess], sessionStarted: Date) -> [StopBlocker] {
        var out: [StopBlocker] = []
        switch status {
        case "idle": break
        case nil, "", "busy": out.append(.working)
        default: out.append(.asking)
        }
        if draft { out.append(.draft) }
        if children.contains(where: { isBackgroundWork($0, sessionStarted: sessionStarted) }) { out.append(.background) }
        if scheduled { out.append(.scheduled) }
        if !hasHistory { out.append(.noHistory) }
        return out
    }

    /// Idle long enough: neither you nor Claude (nor its subagents) touched it for `minutes`.
    static func isDue(minutes: Double, lastActivity: [Date], now: Date = Date()) -> Bool {
        guard minutes > 0, let last = lastActivity.max() else { return false }
        return now.timeIntervalSince(last) >= minutes * 60
    }
}

/// What the session's files and processes say (slow: off the main thread).
struct SessionInspection {
    var children: [ChildProcess] = []
    var started = Date()
    var scheduled = false
    var lastWrite = Date.distantPast

    static func read(pid: Int32, file: URL?) -> SessionInspection {
        var r = SessionInspection()
        r.started = processInfo(pid)?.started ?? Date()
        r.children = ProcMemory.descendants(of: pid).compactMap(processInfo)
        if let file {
            r.scheduled = hasScheduledWork(in: file, since: r.started)
            r.lastWrite = lastWrite(of: file)
        }
        return r
    }

    static func processInfo(_ pid: Int32) -> ChildProcess? {
        var i = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, size) == size, i.pbi_status != UInt32(SZOMB) else { return nil }
        let name = withUnsafeBytes(of: i.pbi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return ChildProcess(name: name, started: Date(timeIntervalSince1970: Double(i.pbi_start_tvsec)))
    }

    /// Timers and monitors die with the process, so only those set by the current one count.
    static func hasScheduledWork(in file: URL, since: Date) -> Bool {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return false }
        for tool in ["ScheduleWakeup", "CronCreate", "Monitor"] {
            var before = data.endIndex
            while let r = fastLast(Data("\"name\":\"\(tool)\"".utf8), in: data, before: before) {
                let start = data[data.startIndex..<r.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? data.startIndex
                let end = data[r.upperBound..<data.endIndex].firstIndex(of: 10) ?? data.endIndex
                before = start
                guard let o = try? JSONSerialization.jsonObject(with: data.subdata(in: start..<end)) as? [String: Any] else { return true }
                // Claude also writes down the list of tools it has, with their names; only using one counts.
                let content = (o["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
                guard content.contains(where: { $0["type"] as? String == "tool_use" && $0["name"] as? String == tool }) else { continue }
                guard let t = o["timestamp"] as? String, let d = parseISODate(t) else { return true }
                if d >= since { return true }
                break
            }
        }
        return false
    }

    /// Last change in the conversation or in its folder (where background subagents write).
    static func lastWrite(of file: URL) -> Date {
        func mtime(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        var last = mtime(file)
        if let e = FileManager.default.enumerator(at: file.deletingPathExtension(), includingPropertiesForKeys: [.contentModificationDateKey]) {
            for case let u as URL in e { last = max(last, mtime(u)) }
        }
        return last
    }
}

/// Follows what is typed in a terminal to know whether there is an unsent draft.
struct DraftTracker {
    private(set) var hasDraft = false
    private var lastByte: UInt8 = 0
    /// The terminal shows no difference.
    var endsInSpace: Bool { hasDraft && lastByte == 0x20 }

    mutating func typed(_ bytes: ArraySlice<UInt8>) {
        guard let first = bytes.first, let last = bytes.last else { return }
        // Escape sequences: arrows, focus and mouse reports. A bracketed paste does count as text.
        let paste = bytes.starts(with: [0x1b, 0x5b, 0x32, 0x30, 0x30, 0x7e])
        if first == 0x1b && !paste { return }
        if paste { hasDraft = true }
        else if last == 0x0d { hasDraft = (bytes.count > 1 ? bytes[bytes.endIndex - 2] : lastByte) == 0x5c } // "\" + Intro = new line
        else if first == 0x03 { hasDraft = false }                                                          // Ctrl+C clears the box
        else { hasDraft = true }
        lastByte = last
    }
}
