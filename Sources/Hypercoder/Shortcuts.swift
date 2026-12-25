import SwiftUI

/// Hypercoder's shortcut list, grouped like in Apple's apps.
enum ShortcutCatalog {
    struct Item: Identifiable { let id = UUID(); let keys: [String]; let text: String.LocalizationValue }
    struct Group: Identifiable { let id = UUID(); let title: String.LocalizationValue; let symbol: String; let items: [Item] }

    static let groups: [Group] = [
        Group(title: "Proyectos", symbol: "folder", items: [
            Item(keys: ["⌘", "O"], text: "Abrir proyecto (recientes de Cursor)"),
            Item(keys: ["⌥", "⌘", "O"], text: "Abrir la carpeta del proyecto en el Finder"),
            Item(keys: ["⌃", "⌘", "H"], text: "Ocultar o mostrar los proyectos personales"),
            Item(keys: ["⌘", "W"], text: "Proyecto siguiente"),
            Item(keys: ["⇧", "⌘", "W"], text: "Proyecto anterior"),
            Item(keys: ["⌘", "1…9"], text: "Ir al proyecto 1–9"),
        ]),
        Group(title: "Sesiones", symbol: "bubble.left.and.bubble.right", items: [
            Item(keys: ["⌘", "N"], text: "Sesión nueva"),
            Item(keys: ["⇧", "⌘", "N"], text: "Sesión nueva desde una tarea de Faena"),
            Item(keys: ["⌥", "⌘", "T"], text: "Hilos del proyecto"),
            Item(keys: ["⌥", "⌘", "F"], text: "Fork de la sesión (desde el final)"),
            Item(keys: ["⌃", "⇥"], text: "Sesión siguiente"),
            Item(keys: ["⌃", "⇧", "⇥"], text: "Sesión anterior"),
            Item(keys: ["↩"], text: "Abrir la sesión seleccionada"),
            Item(keys: ["⌥", "⌘", "↓"], text: "Siguiente sesión abierta (todos los proyectos)"),
            Item(keys: ["⌥", "⌘", "↑"], text: "Anterior sesión abierta (todos los proyectos)"),
        ]),
        Group(title: "Vista", symbol: "rectangle.split.2x1", items: [
            Item(keys: ["⌘", "T"], text: "Cambiar entre chat y terminal"),
            Item(keys: ["⌃", "⌘", "S"], text: "Esconder / mostrar las sesiones"),
            Item(keys: ["⌥", "⌘", "I"], text: "Esconder / mostrar el panel derecho"),
            Item(keys: ["⌥", "⌘", "P"], text: "Plegar / desplegar las secciones del panel derecho"),
            Item(keys: ["⌘", "+"], text: "Chat y terminal: texto más grande"),
            Item(keys: ["⌘", "−"], text: "Chat y terminal: texto más pequeño"),
            Item(keys: ["⌘", "0"], text: "Chat y terminal: tamaño normal"),
            Item(keys: ["⌥", "⌘", "+"], text: "Paneles: texto más grande"),
            Item(keys: ["⌥", "⌘", "−"], text: "Paneles: texto más pequeño"),
            Item(keys: ["⌥", "⌘", "0"], text: "Paneles: tamaño normal"),
            Item(keys: ["⌘", ","], text: "Ajustes"),
            Item(keys: ["⌃", "⌘", "E"], text: "Estilo Clásico ↔ Apple"),
            Item(keys: ["⌘", "/"], text: "Atajos de teclado"),
            Item(keys: ["⌃", "⌘", "K"], text: "Ver u ocultar los atajos junto a los botones"),
        ]),
        Group(title: "Chat", symbol: "text.bubble", items: [
            Item(keys: ["↩"], text: "Enviar"),
            Item(keys: ["⇧", "↩"], text: "Nueva línea"),
            Item(keys: ["esc"], text: "Detener a Claude"),
            Item(keys: ["⌘", "V"], text: "Pegar una imagen"),
        ]),
        Group(title: "Varios agentes", symbol: "point.3.connected.trianglepath.dotted", items: [
            Item(keys: ["⌥", "⌘", "W"], text: "Abrir o cerrar los workflows"),
            Item(keys: ["⌥", "⌘", "S"], text: "Abrir o cerrar los swarms"),
            Item(keys: ["⌘", "↩"], text: "Ejecutar"),
        ]),
        Group(title: "Selector de proyectos", symbol: "magnifyingglass", items: [
            Item(keys: ["↑", "↓"], text: "Moverte por la lista"),
            Item(keys: ["↩"], text: "Abrir"),
            Item(keys: ["esc"], text: "Cerrar"),
        ]),
        Group(title: "App", symbol: "macwindow", items: [
            Item(keys: ["⌘", "Q"], text: "Salir (avisa si hay sesiones abiertas)"),
            Item(keys: ["⌘", "H"], text: "Ocultar Hypercoder"),
            Item(keys: ["⌘", "M"], text: "Minimizar la ventana"),
        ]),
    ]
}

/// A key drawn like in macOS menus.
struct KeyCap: View {
    let label: String
    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .medium, design: label.count > 2 ? .default : .rounded))
            .padding(.horizontal, label.count > 1 ? 6 : 0)
            .frame(minWidth: 22, minHeight: 22)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
                    .shadow(color: .black.opacity(0.25), radius: 0, x: 0, y: 1)
            )
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color.primary.opacity(0.14), lineWidth: 0.5))
    }
}

struct ShortcutsView: View {
    var body: some View {
        ScrollView { ShortcutsContent() }
            .frame(minWidth: 720, idealWidth: 760, minHeight: 520, idealHeight: 600)
            .background(SolidWindow())
            .background(PanelBackground())
    }
}

struct ShortcutsContent: View {
    private let columns = [GridItem(.flexible(), spacing: 28, alignment: .top), GridItem(.flexible(), spacing: 28, alignment: .top)]

    var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text("Atajos de teclado").font(.system(size: 20, weight: .semibold))
                Text("Dentro de la terminal valen además los de Claude Code (⌃V para imágenes, ⇧⇥ para el modo, /comandos…).")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .padding(.bottom, 14)
                LazyVGrid(columns: columns, alignment: .leading, spacing: 26) {
                    ForEach(ShortcutCatalog.groups) { g in
                        VStack(alignment: .leading, spacing: 0) {
                            Label(tr(g.title), systemImage: g.symbol)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.bottom, 8)
                            ForEach(Array(g.items.enumerated()), id: \.element.id) { i, item in
                                HStack(spacing: 12) {
                                    Text(tr(item.text)).font(.system(size: 13))
                                    Spacer(minLength: 8)
                                    HStack(spacing: 3) { ForEach(item.keys, id: \.self) { KeyCap(label: $0) } }
                                }
                                .padding(.vertical, 6)
                                if i < g.items.count - 1 { Divider().opacity(0.5) }
                            }
                        }
                    }
                }
            }
            .padding(28)
    }
}

/// Help menu item that opens the shortcuts window.
struct ShortcutsMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Atajos de teclado") { openWindow(id: "atajos") }
            .keyboardShortcut("/")
    }
}
