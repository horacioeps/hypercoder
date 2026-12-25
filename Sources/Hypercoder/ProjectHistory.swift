import SwiftUI
import AppKit

/// A folder you have worked in, with what is known about when.
struct KnownProject: Identifiable, Equatable {
    let path: String
    /// Last time it was open, itself (not a project inside it). Nil: no record of it.
    var opened: Date?
    var created: Date?
    /// Last time something changed directly in the folder.
    var changed: Date?
    /// Other projects of the list that live inside it.
    var inside = 0
    /// The project in use that this one is part of.
    var partOf: String?
    var id: String { path }
}

/// The projects opened lately and the ones left alone, for the ⌘O window.
struct ProjectHistory: Equatable {
    static let quietDays = 30

    var recent: [KnownProject] = []
    /// Not opened in 30 days, nor any project inside them; oldest folder first.
    var unused: [KnownProject] = []

    /// `candidates` in Cursor's order (it breaks ties); `uses`: folders that were in use and when, subfolders included.
    static func build(candidates: [String], uses: [(folder: String, at: Date)], open: [String], now: Date = Date(),
                      dates: (String) -> (created: Date?, changed: Date?)) -> ProjectHistory {
        var paths: [String] = [], seen = Set<String>()
        for c in candidates.map(normPath) where seen.insert(c).inserted { paths.append(c) }
        var opened: [String: Date] = [:]   // by the innermost project
        var used: [String: Date] = [:]     // by every project that contains the folder
        for (folder, at) in uses {
            let around = paths.filter { isInside(folder, $0) }
            for p in around { used[p] = max(used[p] ?? .distantPast, at) }
            if let p = around.max(by: { $0.count < $1.count }) { opened[p] = max(opened[p] ?? .distantPast, at) }
        }
        let limit = now.addingTimeInterval(-Double(quietDays) * 86_400)
        func known(_ p: String) -> KnownProject {
            let d = dates(p)
            return KnownProject(path: p, opened: opened[p], created: d.created, changed: d.changed)
        }
        // Cursor closes all its windows at once, so those share the minute: its own order decides.
        func minute(_ p: String) -> Int { Int((opened[p] ?? .distantPast).timeIntervalSince1970 / 60) }
        let recent = paths.enumerated().filter { (opened[$0.element] ?? .distantPast) >= limit }
            .sorted { (minute($0.element), $1.offset) > (minute($1.element), $0.offset) }.map { known($0.element) }
        let quiet = paths.filter { p in (used[p] ?? .distantPast) < limit && !open.contains { isInside($0, p) } }
        var unused: [KnownProject] = quiet.map(known)
        for i in unused.indices {
            let p = unused[i].path
            unused[i].inside = quiet.filter { $0 != p && isInside($0, p) }.count
            unused[i].partOf = paths.filter { $0 != p && isInside(p, $0) && (used[$0] ?? .distantPast) >= limit }.max { $0.count < $1.count }
        }
        unused.sort { a, b in
            let x = a.created ?? .distantFuture, y = b.created ?? .distantFuture
            return x == y ? a.path < b.path : x < y
        }
        return ProjectHistory(recent: recent, unused: unused)
    }

    /// Whether a folder can be a project: yours, and not the system's, a tool's or one of the big ones of your home folder.
    static func isProjectFolder(_ path: String, home: String = Paths.home.path) -> Bool {
        let p = normPath(path), h = normPath(home)
        guard p != h, isInside(p, h) else { return false }
        let parts = p.dropFirst(h.count + 1).split(separator: "/")
        guard !parts.contains(where: { $0.hasPrefix(".") }), parts.first != "Library" else { return false }
        return parts.count > 1 || !["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public", "Applications"].contains(String(parts[0]))
    }

    /// Reads everything from disk; takes a moment, so off the main thread.
    static func load(open: [String], lastUse: [String: Double], cursorRecents: Bool) -> ProjectHistory {
        let fm = FileManager.default
        let cursor = CursorWorkspaces.uses()
        let sessions = Scanner(cacheFile: URL(fileURLWithPath: "/dev/null")).folderUses()
            + (CodexSessions.sessions(for: Paths.home.path) + CursorCLISessions.sessions(for: Paths.home.path)).map { (folder: $0.cwd, at: $0.modified) }
        // `lastUse` includes projects that were closed here long ago.
        let here = lastUse.map { (folder: $0.key, at: Date(timeIntervalSince1970: $0.value)) }
        var candidates = open + (cursorRecents ? CursorRecents.load() + cursor.map(\.folder) : []) + here.map(\.folder)
        // A folder where only a terminal was opened counts unless it is part of a project.
        let main = candidates.map(normPath).filter { isProjectFolder($0) }
        for f in sessions.map({ repoFolder($0.folder) }) + ClaudeFolders.known() where !main.contains(where: { isInside(f, $0) }) { candidates.append(f) }
        candidates = candidates.filter { p in
            var dir: ObjCBool = false
            return isProjectFolder(p) && fm.fileExists(atPath: p, isDirectory: &dir) && dir.boolValue
        }
        return build(candidates: candidates, uses: cursor + sessions + here, open: open) { p in
            let v = try? URL(fileURLWithPath: p).resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
            return (v?.creationDate, v?.contentModificationDate)
        }
    }
}

/// Folders opened in Cursor and when each was last in use: Cursor writes a small database per folder.
enum CursorWorkspaces {
    static func uses() -> [(folder: String, at: Date)] {
        let root = Paths.home.appendingPathComponent("Library/Application Support/Cursor/User/workspaceStorage")
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { d in
            guard let data = try? Data(contentsOf: d.appendingPathComponent("workspace.json")),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let uri = o["folder"] as? String, let url = URL(string: uri), url.isFileURL,
                  let at = try? d.appendingPathComponent("state.vscdb").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { return nil }
            return (normPath(url.path), at)
        }
    }
}

/// Every folder Claude has been opened in, also those whose conversations it has already deleted.
enum ClaudeFolders {
    static func known() -> [String] {
        guard let d = try? Data(contentsOf: Paths.home.appendingPathComponent(".claude.json")),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let p = o["projects"] as? [String: Any] else { return [] }
        return p.keys.sorted()
    }
}

/// A project moved to the Trash from the ⌘O window, and where it is now, to bring it back.
struct TrashedProject: Equatable {
    var place: URL?
    var error: String?
}

extension AppStore {
    /// Why a project can't be thrown away right now; nil if it can.
    func reasonToKeep(_ path: String) -> String? {
        if projects.contains(where: { isInside($0.path, path) }) { return tr("Está abierto en Hypercoder: ciérralo antes.") }
        if live.contains(where: { isInside($0.cwd, path) }) { return tr("Tiene una sesión abierta: ciérrala antes.") }
        return nil
    }
}

/// The two lists beside the picker. `matches` applies what you type there.
struct ProjectHistoryPanels: View {
    @Environment(AppStore.self) private var store
    let height: CGFloat
    let matches: (String) -> Bool
    let choose: (String) -> Void
    @State private var history: ProjectHistory?
    /// Rows stay in their place once in the Trash, so the next click can't fall on another project.
    @State private var trashed: [String: TrashedProject] = [:]

    var body: some View {
        VStack(spacing: sp(10)) {
            panel("Abiertos hace poco", count: shown(history?.recent).count, height: height * 0.42) {
                ForEach(shown(history?.recent)) { p in recentRow(p) }
            }
            panel("Sin abrir en los últimos 30 días", count: shown(history?.unused).filter { trashed[$0.path]?.place == nil }.count, height: height * 0.58) {
                ForEach(shown(history?.unused)) { p in unusedRow(p) }
            }
        }
        .task {
            let open = store.projects.map(\.path), use = store.lastUse, cursor = store.useCursorRecents
            history = await Task.detached(priority: .userInitiated) { ProjectHistory.load(open: open, lastUse: use, cursorRecents: cursor) }.value
        }
    }

    private func shown(_ list: [KnownProject]?) -> [KnownProject] { (list ?? []).filter { !store.isHidden($0.path) && matches($0.path) } }

    private func panel(_ title: LocalizedStringKey, count: Int, height: CGFloat, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.system(size: fs(12), weight: .semibold)).foregroundStyle(.secondary)
                if history == nil { ProgressView().controlSize(.mini) } else { Text(verbatim: "\(count)").font(.system(size: fs(12))).foregroundStyle(.tertiary) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, sp(14)).padding(.vertical, sp(9))
            Divider()
            ScrollView {
                LazyVStack(spacing: sp(1)) { rows() }.padding(sp(6))
            }
        }
        .frame(height: height - sp(5))
        .pickerCard()
    }

    private func title(_ p: KnownProject, struck: Bool = false) -> some View {
        let parent = ((p.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        return HStack(spacing: sp(8)) {
            Text(ProjectNames.shown(p.path)).font(.system(size: fs(13))).strikethrough(struck).lineLimit(1).layoutPriority(1)
            Text(parent).font(.system(size: fs(11.5))).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
        }
    }

    private func recentRow(_ p: KnownProject) -> some View {
        Button { choose(p.path) } label: {
            HStack(spacing: sp(8)) {
                title(p)
                Spacer(minLength: 0)
                if let at = p.opened { Text(verbatim: compactAge(at)).font(.system(size: fs(11.5))).foregroundStyle(.secondary).fixedSize() }
            }
            .padding(.horizontal, sp(8)).padding(.vertical, sp(5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: p.path))
    }

    private func unusedRow(_ p: KnownProject) -> some View {
        let gone = trashed[p.path]
        let inTrash = gone?.place != nil
        return HStack(spacing: sp(8)) {
            Button { choose(p.path) } label: {
                VStack(alignment: .leading, spacing: sp(1)) {
                    title(p, struck: inTrash)
                    if let e = gone?.error { Text(verbatim: e).font(.system(size: fs(11.5))).foregroundStyle(.orange) }
                    else { Text(verbatim: inTrash ? tr("En la Papelera") : detail(p)).font(.system(size: fs(11.5))).foregroundStyle(.secondary).lineLimit(2) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(inTrash)
            .help(Text(verbatim: p.path))
            if inTrash {
                Button("Deshacer") { restore(p) }.controlSize(.small)
            } else {
                Button { discard(p) } label: { Image(systemName: "trash").frame(width: 24, height: 22).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("Mover la carpeta a la Papelera")
                    .accessibilityLabel("Mover la carpeta a la Papelera")
            }
        }
        .padding(.horizontal, sp(8)).padding(.vertical, sp(5))
        .opacity(inTrash ? 0.6 : 1)
    }

    private func detail(_ p: KnownProject) -> String {
        func day(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).year()) }
        var parts: [String] = []
        if let c = p.created { parts.append(tr("Creado el \(day(c))")) }
        parts.append(p.opened.map { tr("abierto por última vez el \(day($0))") } ?? tr("sin fecha de apertura"))
        // Not opened, yet something writes there: worth knowing before throwing it away.
        if let c = p.changed, c > Date().addingTimeInterval(-Double(ProjectHistory.quietDays) * 86_400) { parts.append(tr("con cambios el \(day(c))")) }
        if let w = p.partOf { parts.append(tr("dentro de «\(ProjectNames.shown(w))», que sí usas")) }
        if p.inside > 0 { parts.append(p.inside == 1 ? tr("contiene otro proyecto de la lista") : tr("contiene otros \(p.inside) proyectos de la lista")) }
        return parts.joined(separator: " · ")
    }

    private func discard(_ p: KnownProject) {
        if let why = store.reasonToKeep(p.path) { trashed[p.path] = TrashedProject(error: why); return }
        Task {
            let r = await Task.detached { () -> TrashedProject in
                var place: NSURL?
                do {
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: p.path), resultingItemURL: &place)
                    return TrashedProject(place: place as URL?)
                } catch { return TrashedProject(error: error.localizedDescription) }
            }.value
            trashed[p.path] = r
            ActivityLog.write("project-trash", project: p.path, r.place.map { "to=\($0.path)" } ?? "error=\(r.error ?? "-")")
        }
    }

    private func restore(_ p: KnownProject) {
        guard let place = trashed[p.path]?.place else { return }
        do {
            try FileManager.default.moveItem(at: place, to: URL(fileURLWithPath: p.path))
            trashed[p.path] = nil
            ActivityLog.write("project-restored", project: p.path)
        } catch {
            // Still in the Trash: said in an alert, so the row keeps its Undo.
            let a = NSAlert()
            a.messageText = tr("No se ha podido recuperar")
            a.informativeText = error.localizedDescription
            a.runModal()
        }
    }
}

extension View {
    /// Background, border and shadow of the ⌘O window.
    func pickerCard() -> some View {
        background(RoundedRectangle(cornerRadius: rad(12)).fill(Color(nsColor: .windowBackgroundColor)))
            .clipShape(RoundedRectangle(cornerRadius: rad(12)))
            .overlay(RoundedRectangle(cornerRadius: rad(12)).stroke(Color.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
    }
}
