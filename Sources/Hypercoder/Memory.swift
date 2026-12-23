import Foundation
import Darwin

/// Memory used by each process, the same figure as Activity Monitor's "Memory" column.
enum ProcMemory {
    static func footprint(_ pid: Int32) -> UInt64 {
        var info = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return ok == 0 ? info.ri_phys_footprint : 0
    }

    /// All processes under `pid` (children, grandchildren…).
    static func descendants(of pid: Int32) -> [Int32] {
        var out: [Int32] = []
        var queue = [pid]
        while let p = queue.popLast() {
            var buf = [pid_t](repeating: 0, count: 512)
            let n = proc_listchildpids(p, &buf, Int32(buf.count * MemoryLayout<pid_t>.size))
            guard n > 0 else { continue }
            let kids = buf.prefix(Int(n)).filter { $0 > 0 }
            out += kids
            queue += kids
        }
        return out
    }

    /// Memory of a process and everything it launched.
    static func tree(_ pid: Int32) -> UInt64 {
        ([pid] + descendants(of: pid)).reduce(0) { $0 + footprint($1) }
    }
}

struct MemorySnapshot: Equatable {
    var app: UInt64 = 0
    var perProject: [String: UInt64] = [:]
    var perSession: [String: UInt64] = [:]
    var sessionsPerProject: [String: Int] = [:]
    var total: UInt64 { app + perProject.values.reduce(0, +) }

    /// Hypercoder (without its sessions) + the Claude sessions of each open project, wherever they run.
    static func measure(projects: [String], live: [LiveInfo]) -> MemorySnapshot {
        var snap = MemorySnapshot()
        let me = getpid()
        var counted = Set<Int32>()
        for p in projects {
            var bytes: UInt64 = 0
            var n = 0
            for l in live where isInside(l.cwd, p) && !counted.contains(l.pid) {
                counted.insert(l.pid)
                let b = ProcMemory.tree(l.pid)
                bytes += b
                snap.perSession[l.sessionId, default: 0] += b
                n += 1
            }
            snap.perProject[p] = bytes
            snap.sessionsPerProject[p] = n
        }
        // The app alone: its process minus the sessions under it (those already count for their project).
        snap.app = ProcMemory.footprint(me)
        let ownKids = ProcMemory.descendants(of: me).filter { !counted.contains($0) }
        let underCounted = counted.flatMap { ProcMemory.descendants(of: $0) }
        snap.app += ownKids.filter { !underCounted.contains($0) }.reduce(0) { $0 + ProcMemory.footprint($1) }
        return snap
    }
}

/// A line of the memory list: a project with its sessions, or the app itself (`project` nil).
struct MemoryPart: Identifiable {
    let project: String?
    let bytes: UInt64
    let sessions: [(info: LiveInfo, bytes: UInt64)]
    var id: String { project ?? "" }

    static func list(_ m: MemorySnapshot, projects: [String], live: [LiveInfo]) -> [MemoryPart] {
        var used = Set<Int32>()
        var out = [MemoryPart(project: nil, bytes: m.app, sessions: [])]
        for p in projects {
            // The same rule as `measure`: a session counts for the first project it is inside of.
            let mine = live.filter { isInside($0.cwd, p) && used.insert($0.pid).inserted }
            var seen = Set<String>()
            let sessions = mine.filter { seen.insert($0.sessionId).inserted }
                .map { (info: $0, bytes: m.perSession[$0.sessionId] ?? 0) }.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }
            out.append(MemoryPart(project: p, bytes: m.perProject[p] ?? 0, sessions: sessions))
        }
        return out.sorted { $0.bytes > $1.bytes }
    }
}

func formatMemory(_ bytes: UInt64) -> String {
    let mb = Double(bytes) / 1_048_576
    if mb >= 1024 {
        let gb = String(format: "%.1f GB", mb / 1024)
        return AppLanguage.isSpanish ? gb.replacingOccurrences(of: ".", with: ",") : gb
    }
    return String(format: "%.0f MB", mb)
}
