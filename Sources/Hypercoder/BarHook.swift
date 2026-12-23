import AppKit

/// The Barra Superior (another app of mine, in apps-mac-os) shows a session of Hypercoder when it finishes.
/// A click there posts «com.horacio.hypercoder.show» with the session id as object, and this brings it up:
/// its project's tab and the session selected, as a click on its notification does.
enum BarHook {
    static func start() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.horacio.hypercoder.show"), object: nil, queue: .main
        ) { n in
            guard let id = n.object as? String else { return }
            let cwd = n.userInfo?["cwd"] as? String
            MainActor.assumeIsolated {
                let store = AppStore.shared
                guard let project = store.terminals[id]?.project ?? cwd else { return }
                store.show(sessionId: id, project: project)
            }
        }
    }
}
