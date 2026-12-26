import AppKit
import SwiftUI

/// Files of another machine named on screen: which exist there, and bringing them to this Mac.
@MainActor final class RemoteFiles {
    struct Entry: Equatable {
        let path: String
        let isFolder: Bool
        let size: Int
    }

    private static var all: [String: RemoteFiles] = [:]
    static func of(_ host: String) -> RemoteFiles {
        if let f = all[host] { return f }
        let f = RemoteFiles(host)
        all[host] = f
        return f
    }

    let host: String
    private init(_ host: String) { self.host = host }

    private var known: [String: (entry: Entry?, at: Date)] = [:]
    private var wanted: (paths: Set<String>, then: () -> Void)?
    private var asking = false

    func entry(_ path: String) -> Entry? { known[path]?.entry }

    /// Something not there may be created at any moment; something there seldom goes away.
    nonisolated static func isFresh(found: Bool, seconds: Double) -> Bool { seconds < (found ? 300 : 20) }

    private func unknown(_ paths: Set<String>) -> Set<String> {
        let now = Date()
        return paths.filter { p in known[p].map { !Self.isFresh(found: $0.entry != nil, seconds: now.timeIntervalSince($0.at)) } ?? true }
    }

    /// Looks for them there, all in one question, once the mouse has stopped for a moment; only the last request counts.
    func look(for paths: Set<String>, then: @escaping () -> Void) {
        guard !unknown(paths).isEmpty else { wanted = nil; return }
        let first = wanted == nil
        wanted = (paths, then)
        if first, !asking { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in MainActor.assumeIsolated { self?.ask() } } }
    }

    private func ask() {
        guard !asking, let w = wanted else { return }
        wanted = nil
        let paths = unknown(w.paths)
        guard !paths.isEmpty else { w.then(); return }
        asking = true
        Remote.run("/usr/bin/ssh", Self.connection + [host, "bash -c " + Remote.quote(Self.finder)], input: Data((paths.joined(separator: "\n") + "\n").utf8)) { out in
            let found = Self.parse(out ?? "")
            DispatchQueue.main.async { MainActor.assumeIsolated {
                let now = Date()
                if self.known.count > 20_000 { self.known = [:] }
                for p in paths { self.known[p] = (found[p], now) }
                self.asking = false
                w.then()
                self.ask()
            } }
        }
    }

    /// One connection stays open for a minute, so only the first question waits for it.
    nonisolated static let connection = Remote.sshOptions + ["-o", "BatchMode=yes", "-o", "ControlMaster=auto", "-o", "ControlPath=~/.ssh/hc-%C", "-o", "ControlPersist=60"]

    /// Reads paths and prints the ones it can read: kind, size, full path and the path as asked.
    nonisolated static let finder = #"""
    while IFS= read -r p; do
      case "$p" in "~/"*) q="$HOME/${p#??}";; *) q="$p";; esac
      if [ -d "$q" ]; then printf "d\t0\t%s\t%s\n" "$q" "$p"
      elif [ -f "$q" ] && [ -r "$q" ]; then printf "f\t%s\t%s\t%s\n" "$(wc -c < "$q" | tr -d " ")" "$q" "$p"; fi
    done
    """#

    nonisolated static func parse(_ out: String) -> [String: Entry] {
        var found: [String: Entry] = [:]
        for l in out.split(separator: "\n") {
            let f = l.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 4, let size = Int(f[1]), f[2].hasPrefix("/") else { continue }
            found[f[3]] = Entry(path: f[2], isFolder: f[0] == "d", size: size)
        }
        return found
    }

    /// Saves a file of that machine in Downloads, without replacing anything, and gives where (nil if it fails).
    func download(_ e: Entry, then done: @escaping @MainActor (URL?) -> Void) {
        let host = host
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.fetch(e, host: host)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(result) } }
        }
    }

    nonisolated private static func fetch(_ e: Entry, host: String) -> URL? {
        let fm = FileManager.default
        guard let folder = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return nil }
        let part = folder.appendingPathComponent(".hypercoder-\(UUID().uuidString.prefix(8)).part")
        guard fm.createFile(atPath: part.path, contents: nil), let h = try? FileHandle(forWritingTo: part) else { return nil }
        defer { try? fm.removeItem(at: part) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        p.arguments = connection + [host, "cat -- " + Remote.quote(e.path)]
        p.environment = ShellEnv.get().env
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = h
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        try? h.close()
        guard p.terminationStatus == 0 else { return nil }
        for n in 1...999 {
            let to = folder.appendingPathComponent(freeName((e.path as NSString).lastPathComponent, n))
            // Fails if there is one with that name.
            if (try? fm.moveItem(at: part, to: to)) != nil { return to }
            guard fm.fileExists(atPath: to.path) else { return nil }
        }
        return nil
    }

    /// «book.pdf», «book 2.pdf»…
    nonisolated static func freeName(_ name: String, _ n: Int) -> String {
        guard n > 1 else { return name }
        let ext = (name as NSString).pathExtension, base = (name as NSString).deletingPathExtension
        return ext.isEmpty ? "\(name) \(n)" : "\(base) \(n).\(ext)"
    }
}

/// Where this Mac shows your home folder of another machine (rclone, sshfs…), and how to mount it.
struct RemoteDisk: Codable, Equatable {
    var folder = ""
    var command = ""

    var path: String { (folder.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath }

    /// The same folder seen from this Mac; nil if it isn't inside the home folder.
    static func local(_ path: String, home: String, disk: String) -> String? {
        guard !home.isEmpty, path == home || path.hasPrefix(home + "/") else { return nil }
        return disk + path.dropFirst(home.count)
    }

    /// Asks the system for its list, which doesn't wait for a disk that no longer answers.
    static func isMounted(_ path: String) -> Bool {
        let n = getfsstat(nil, 0, MNT_NOWAIT)
        guard n > 0 else { return false }
        var list = Array(repeating: Darwin.statfs(), count: Int(n) + 8)
        let got = getfsstat(&list, Int32(list.count * MemoryLayout<Darwin.statfs>.stride), MNT_NOWAIT)
        return list.prefix(Int(max(0, got))).contains { s in
            withUnsafePointer(to: s.f_mntonname) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } } == path
        }
    }

    /// Shows a folder of that machine in the Finder, mounting the disk first if needed. `done` is always called.
    @MainActor static func open(_ folder: String, on host: String, then done: @escaping @MainActor () -> Void) {
        func fail(_ title: String, _ text: String) {
            done()
            let a = NSAlert()
            a.messageText = title
            a.informativeText = text
            a.runModal()
        }
        let disk = AppStore.shared.remoteDisks[host] ?? RemoteDisk(), root = disk.path
        guard root.hasPrefix("/") else {
            fail(tr("Falta decir dónde se ve \(host) en este Mac"), tr("En Ajustes → Terminal, escribe la carpeta donde montas tu carpeta personal de \(host) y, si quieres, el comando que la monta."))
            return
        }
        // Links there may lead somewhere else, and this Mac can't follow them: the real path is asked first.
        let ask = "p=\(Remote.quote(folder)); case \"$p\" in \"~/\"*) p=\"$HOME/${p#??}\";; esac; cd \"$p\" && pwd -P && cd && pwd -P"
        Remote.run("/usr/bin/ssh", RemoteFiles.connection + [host, "bash -c " + Remote.quote(ask)]) { out in
            let l = (out ?? "").split(separator: "\n").map(String.init)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard l.count >= 2 else { fail(tr("No se ha podido abrir la carpeta en \(host)"), tr("Comprueba la conexión (¿necesita VPN?) y vuelve a intentarlo.")); return }
                guard let path = local(l[l.count - 2], home: l[l.count - 1], disk: root) else {
                    fail(tr("Esa carpeta no está en el disco montado"), l[l.count - 2])
                    return
                }
                mount(disk) { ok in
                    guard ok else { fail(tr("No se ha podido montar el disco de \(host)"), disk.command.isEmpty ? tr("Móntalo y vuelve a intentarlo, o escribe en Ajustes → Terminal el comando que lo monta.") : tr("Comprueba la conexión (¿necesita VPN?) y vuelve a intentarlo.")); return }
                    show(path) { shown in
                        if shown { done() } else { fail(tr("El disco de \(host) no responde"), tr("Desmóntalo y vuelve a intentarlo.")) }
                    }
                }
            } }
        }
    }

    @MainActor private static func mount(_ disk: RemoteDisk, then done: @escaping @MainActor (Bool) -> Void) {
        let root = disk.path, command = disk.command.trimmingCharacters(in: .whitespaces)
        if isMounted(root) { done(true); return }
        guard !command.isEmpty else { done(false); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", command]
            p.environment = ShellEnv.get().env
            // Not read: a mount that stays in the background would keep them open.
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            var ok = false
            if (try? p.run()) != nil {
                let limit = Date().addingTimeInterval(40)
                while !ok, Date() < limit {
                    let ended = !p.isRunning
                    ok = isMounted(root)
                    if ended { break }
                    if !ok { usleep(300_000) }
                }
            }
            let mounted = ok
            DispatchQueue.main.async { MainActor.assumeIsolated { done(mounted) } }
        }
    }

    /// Off the main thread and with a limit: a disk whose connection was lost can take minutes to answer.
    @MainActor private static func show(_ path: String, then done: @escaping @MainActor (Bool) -> Void) {
        var answered = false
        func finish(_ ok: Bool) { if !answered { answered = true; done(ok) } }
        if let i = LinkTarget.intercept { i(.file(path)); finish(true); return }
        Remote.run("/usr/bin/open", [path]) { out in DispatchQueue.main.async { MainActor.assumeIsolated { finish(out != nil) } } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { MainActor.assumeIsolated { finish(false) } }
    }
}

/// Opens in the Finder the project's folder on the machine where the session runs.
struct RemoteFolderButton: View {
    let host: String
    let project: String
    @State private var opening = false

    var body: some View {
        Button {
            opening = true
            RemoteDisk.open("~/hypercoder/" + Remote.folder(for: project), on: host) { opening = false }
        } label: {
            ZStack {
                if opening { ProgressView().controlSize(.mini) } else { Image(systemName: "folder").font(.system(size: fs(12))) }
            }
            .frame(width: sp(24), height: sp(20)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(.secondary).disabled(opening)
        .help(tr("Abrir en el Finder la carpeta de este proyecto en \(host)"))
        .accessibilityLabel(tr("Abrir en el Finder la carpeta de este proyecto en \(host)"))
    }
}
