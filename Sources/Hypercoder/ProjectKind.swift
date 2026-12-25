import Foundation

/// What a project is for. A project you haven't said counts as personal when hiding, so nothing shows by an oversight.
enum ProjectKind: String, CaseIterable {
    case work, personal

    var label: String { self == .work ? tr("Trabajo") : tr("Personal") }

    /// Of the closest labelled folder that contains this one; nil if there is none.
    static func of(_ folder: String, kinds: [String: ProjectKind]) -> ProjectKind? {
        if let k = kinds[normPath(folder)] { return k }
        return kinds.filter { isInside(folder, $0.key) }.max { $0.key.count < $1.key.count }?.value
    }

    /// First suggestion for a new project.
    static func guess(_ path: String) -> ProjectKind {
        path.lowercased().split(separator: "/").contains("personal") ? .personal : .work
    }
}

extension AppStore {
    /// The app and the projects in sight.
    var shownMemory: UInt64 { shownProjects.reduce(memory.app) { $0 + (memory.perProject[$1.path] ?? 0) } }
}
