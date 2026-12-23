import Foundation
import Darwin

/// Memoria que usa cada proceso, la misma cifra que la columna «Memoria» del Monitor de Actividad.
enum ProcMemory {
    static func footprint(_ pid: Int32) -> UInt64 {
        var info = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return ok == 0 ? info.ri_phys_footprint : 0
    }

    /// Todos los procesos que cuelgan de `pid` (hijos, nietos…).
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

    /// Memoria de un proceso y de todo lo que ha lanzado.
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

    /// Hypercoder (sin sus sesiones) + las sesiones de Claude de cada proyecto abierto, estén donde estén.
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
        // La app sola: su proceso menos las sesiones que cuelgan de ella (esas ya cuentan en su proyecto).
        snap.app = ProcMemory.footprint(me)
        let ownKids = ProcMemory.descendants(of: me).filter { !counted.contains($0) }
        let underCounted = counted.flatMap { ProcMemory.descendants(of: $0) }
        snap.app += ownKids.filter { !underCounted.contains($0) }.reduce(0) { $0 + ProcMemory.footprint($1) }
        return snap
    }
}

func formatMemory(_ bytes: UInt64) -> String {
    let mb = Double(bytes) / 1_048_576
    if mb >= 1024 { return String(format: "%.1f GB", mb / 1024).replacingOccurrences(of: ".", with: ",") }
    return String(format: "%.0f MB", mb)
}
