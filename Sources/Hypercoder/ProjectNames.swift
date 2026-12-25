import AppKit

/// Names you give to projects, only to show them: the folder keeps its own.
enum ProjectNames {
    /// By normalized path.
    nonisolated(unsafe) private(set) static var given: [String: String] = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
    private static let key = "projectNames"

    static func shown(_ path: String) -> String { given[normPath(path)] ?? (path as NSString).lastPathComponent }

    @MainActor static func set(_ name: String, for path: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        given[normPath(path)] = n.isEmpty || n == (path as NSString).lastPathComponent ? nil : n
        UserDefaults.standard.set(given, forKey: key)
        AppStore.shared.tick += 1
    }

    @MainActor static func ask(_ project: Project) {
        let a = NSAlert()
        a.messageText = tr("Nombre del proyecto en Hypercoder")
        a.informativeText = tr("La carpeta no cambia. Vacío: vuelve a llamarse como la carpeta.")
        let field = NSTextField(string: project.name)
        field.frame = NSRect(x: 0, y: 0, width: 320, height: 24)
        a.accessoryView = field
        a.addButton(withTitle: tr("Guardar")); a.addButton(withTitle: tr("Cancelar"))
        a.window.initialFirstResponder = field
        if a.runModal() == .alertFirstButtonReturn { set(field.stringValue, for: project.path) }
    }
}
