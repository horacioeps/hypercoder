import SwiftUI
import AppKit
import SQLite3

/// Proyectos recientes de Cursor (la misma lista de su «Open Recent»), del más reciente al más antiguo.
enum CursorRecents {
    static func load() -> [String] {
        let fresh = readFromCursor()
        if !fresh.isEmpty {
            UserDefaults.standard.set(fresh, forKey: "cursorRecentsCache")
            return fresh
        }
        // Si Cursor tiene la base de datos ocupada, se usa la última lista buena.
        return (UserDefaults.standard.array(forKey: "cursorRecentsCache") as? [String] ?? [])
            .filter { FileManager.default.fileExists(atPath: $0) }
    }

    private static func readFromCursor() -> [String] {
        guard let json = CursorDB.value(forKey: "history.recentlyOpenedPathsList"),
              let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let entries = obj["entries"] as? [[String: Any]] else { return [] }
        var out: [String] = []
        var seen = Set<String>()
        for e in entries {
            guard let uri = e["folderUri"] as? String, let url = URL(string: uri), url.isFileURL else { continue }
            let path = normPath(url.path)
            guard !seen.contains(path), FileManager.default.fileExists(atPath: path) else { continue }
            seen.insert(path)
            out.append(path)
        }
        return out
    }
}

/// Lectura de la base de datos de ajustes de Cursor (solo lectura, aguantando que Cursor la esté usando).
enum CursorDB {
    static let path = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb").path

    static func value(forKey key: String) -> String? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        // Primero normal (ve los últimos cambios); si está bloqueada, en modo «inmutable».
        for uri in ["file:\(encoded)?mode=ro", "file:\(encoded)?mode=ro&immutable=1"] {
            var handle: OpaquePointer?
            guard sqlite3_open_v2(uri, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
                sqlite3_close(handle); continue
            }
            sqlite3_busy_timeout(handle, 800)
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt); sqlite3_close(handle) }
            guard sqlite3_prepare_v2(handle, "SELECT value FROM ItemTable WHERE key = ?", -1, &stmt, nil) == SQLITE_OK else { continue }
            sqlite3_bind_text(stmt, 1, key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if sqlite3_step(stmt) == SQLITE_ROW, let raw = sqlite3_column_text(stmt, 0) {
                return String(cString: raw)
            }
        }
        return nil
    }
}

/// Sesiones que tienes archivadas en el panel de Claude Code de Cursor.
enum CursorArchive {
    static func load() -> Set<String> {
        guard let json = CursorDB.value(forKey: "Anthropic.claude-code"),
              let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let ids = obj["hiddenSessionIds"] as? [String] else { return [] }
        return Set(ids)
    }
}

/// Selector de proyectos al estilo de Cursor: escribes para filtrar, ↑↓ para moverte, Intro para abrir.
struct ProjectPicker: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var recents: [String] = []
    @State private var index = 0
    @FocusState private var focused: Bool

    private var filtered: [String] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return recents }
        let words = q.split(separator: " ").map(String.init)
        return recents.filter { p in
            let hay = p.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            return words.allSatisfy { hay.contains($0.folding(options: .diacriticInsensitive, locale: nil)) }
        }
    }

    var body: some View {
        let items = filtered
        VStack(spacing: sp(0)) {
            TextField("Abrir proyecto: escribe para buscar en los recientes de Cursor", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: fs(14)))
                .padding(.horizontal, sp(14)).padding(.vertical, sp(11))
                .focused($focused)
                .onChange(of: query) { _, _ in index = 0 }
                .onKeyPress(.downArrow) { index = min(index + 1, min(items.count, 300)); return .handled }
                .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                .onKeyPress(.escape) { store.showPicker = false; return .handled }
                .onKeyPress(.return) { choose(items); return .handled }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: sp(1)) {
                        let entries = Array(items.prefix(300)) + [""]
                        ForEach(0..<entries.count, id: \.self) { i in
                            Group {
                                if entries[i].isEmpty { chooseFolderRow(selected: i == index) }
                                else { row(entries[i], selected: i == index) }
                            }
                            .id(i)
                            .onTapGesture { index = i; choose(items) }
                        }
                    }
                    .padding(sp(6))
                }
                .frame(maxHeight: 420)
                .onChange(of: index) { _, i in proxy.scrollTo(i) }
            }
        }
        .frame(width: 720)
        .background(RoundedRectangle(cornerRadius: rad(12)).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: rad(12)).stroke(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        .onAppear {
            if store.useCursorRecents {
                recents = (UserDefaults.standard.array(forKey: "cursorRecentsCache") as? [String]) ?? []
                DispatchQueue.global(qos: .userInitiated).async {
                    let list = CursorRecents.load()
                    DispatchQueue.main.async { if !list.isEmpty { recents = list } }
                }
            }
            focused = true
        }
    }

    private func row(_ path: String, selected: Bool) -> some View {
        let name = (path as NSString).lastPathComponent
        let parent = ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        let open = store.projects.contains { normPath($0.path) == path }
        return HStack(spacing: sp(8)) {
            Text(name).font(.system(size: fs(13.5)))
            Text(parent).font(.system(size: fs(12))).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer()
            if open { Text("abierto").font(.system(size: fs(11))).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, sp(10)).padding(.vertical, sp(6))
        .background(RoundedRectangle(cornerRadius: rad(6)).fill(selected ? Color.accentColor.opacity(0.35) : .clear))
        .contentShape(Rectangle())
    }

    private func chooseFolderRow(selected: Bool) -> some View {
        HStack(spacing: sp(8)) {
            Image(systemName: "folder")
            Text("Elegir otra carpeta…").font(.system(size: fs(13.5)))
            Spacer()
        }
        .padding(.horizontal, sp(10)).padding(.vertical, sp(6))
        .background(RoundedRectangle(cornerRadius: rad(6)).fill(selected ? Color.accentColor.opacity(0.35) : .clear))
        .contentShape(Rectangle())
    }

    private func choose(_ items: [String]) {
        store.showPicker = false
        if index < min(items.count, 300) { store.addProject(items[index]) } else { store.chooseFolder() }
    }
}
