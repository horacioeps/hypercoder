import AppKit
import Darwin

/// Identity of the app on disk. When it changes, a newer build has been installed over the running one.
struct BundleStamp: Equatable {
    let inode: UInt64
    let size: Int64
    let modified: Int

    static func read(_ url: URL?) -> BundleStamp? {
        var s = stat()
        guard let path = url?.path, stat(path, &s) == 0 else { return nil }
        return BundleStamp(inode: s.st_ino, size: s.st_size, modified: s.st_mtimespec.tv_sec)
    }
}

/// Notices an installed update. Two equal readings in a row are needed, so a half-copied app doesn't count.
struct UpdateWatcher {
    let atLaunch: BundleStamp?
    private var previous: BundleStamp?
    private(set) var available = false

    init(atLaunch: BundleStamp?) { self.atLaunch = atLaunch; previous = atLaunch }

    mutating func check(_ now: BundleStamp?) {
        defer { previous = now }
        guard let atLaunch, let now else { return }
        available = now != atLaunch && now == previous
    }
}

enum Relauncher {
    /// Opens the app again as soon as this process ends (a small shell waits for it).
    static func openAfterExit() -> Bool {
        let app = Bundle.main.bundleURL
        guard app.pathExtension == "app" else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "n=0; while /bin/kill -0 \"$1\" 2>/dev/null && [ $n -lt 150 ]; do n=$((n+1)); sleep 0.2; done; exec /usr/bin/open \"$2\"",
                       "hypercoder-relaunch", "\(getpid())", app.path]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        return (try? p.run()) != nil
    }
}
