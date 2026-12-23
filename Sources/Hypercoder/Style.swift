import SwiftUI
import AppKit

/// Estilo «tipo Apple», por partes: cada una se enciende o apaga por separado para ver su efecto.
struct StyleFlags: Codable, Equatable {
    var tipografia = false   // 1. cuatro tamaños de letra fijos (10·11·13·15·20)
    var reticula = false     // 4. márgenes y separaciones en la retícula de 8 pt
    var proporcion = false   // 5. columnas en proporción áurea
    var esquinas = false     // 6. el mismo radio en todo (10 / 6, curva continua)
    var color = false        // 7. un solo color de acento
    var separadores = false  // 8. separar con espacio, no con cajas ni bordes
    var materiales = false   // 9. paneles laterales con el material de macOS (translúcidos)
    var minimal = false      // 11-12. ocultar lo que no se usa, paneles plegables, pantallas vacías cuidadas
    var movimiento = false   // 13. animaciones suaves de 0,2 s
    var lectura = false      // 3. chat a 15 pt, 680 pt de ancho e interlineado 1,45
    var serif = false        // 2. respuestas de Claude en New York (serif de Apple)

    static let classic = StyleFlags()
    static let apple = StyleFlags(tipografia: true, reticula: true, proporcion: true, esquinas: true, color: true,
                                  separadores: true, materiales: true, minimal: true, movimiento: true, lectura: true, serif: false)

    static let parts: [(key: WritableKeyPath<StyleFlags, Bool>, name: String, detail: String)] = [
        (\.tipografia, "Tipografía", "Solo cuatro tamaños de letra, siempre los mismos"),
        (\.lectura, "Lectura del chat", "15 pt, 680 pt de ancho, interlineado 1,45"),
        (\.serif, "Letra serif en las respuestas", "New York, la serif de Apple, para leer"),
        (\.reticula, "Retícula de 8 pt", "Márgenes y separaciones múltiplos de 8"),
        (\.proporcion, "Proporción áurea", "Centro y paneles en relación 1,618 : 1"),
        (\.esquinas, "Esquinas iguales", "10 pt en tarjetas y 6 pt en controles"),
        (\.color, "Un solo color", "Solo el acento del sistema y los estados"),
        (\.separadores, "Espacio en vez de cajas", "Sin fondos ni bordes en las tarjetas"),
        (\.materiales, "Materiales de macOS", "Paneles laterales translúcidos (cristal)"),
        (\.minimal, "Menos es más", "Atajos y A± ocultos, secciones plegables"),
        (\.movimiento, "Movimiento suave", "Animaciones de 0,2 s al abrir y cambiar"),
    ]
}

/// Separación en la retícula de 8 pt (si está encendida).
@MainActor func sp(_ v: CGFloat) -> CGFloat {
    guard AppStore.shared.style.reticula, v > 2 else { return v }
    let grid: [CGFloat] = [4, 8, 12, 16, 24, 32, 40, 48, 64]
    return grid.min { abs($0 - v) < abs($1 - v) } ?? v
}

/// Radio de esquina coherente (si está encendido).
@MainActor func rad(_ v: CGFloat) -> CGFloat {
    guard AppStore.shared.style.esquinas else { return v }
    return v >= 8 ? 10 : (v >= 4 ? 6 : v)
}

/// Escala tipográfica fija de cuatro tamaños (más uno para etiquetas).
@MainActor func typeScale(_ v: CGFloat) -> CGFloat {
    guard AppStore.shared.style.tipografia else { return v }
    switch v {
    case ..<10.6: return 10
    case ..<12.1: return 11
    case ..<14.1: return 13
    case ..<17.6: return 15
    default: return 20
    }
}

/// Fondo de los paneles laterales: sólido o el material de barra lateral de macOS.
struct PanelBackground: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if store.style.materiales {
            VisualEffect(material: .sidebar)
        } else {
            Color(nsColor: .windowBackgroundColor)
        }
    }
}

struct VisualEffect: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// Menú «Estilo» de la barra de pestañas: Clásico / Apple y cada parte por separado.
struct StyleMenu: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        Menu {
            Button { store.applyPreset(.classic) } label: {
                Label("Clásico", systemImage: store.style == .classic ? "checkmark" : "")
            }
            Button { store.applyPreset(.apple) } label: {
                Label("Apple (todo)", systemImage: store.style == .apple ? "checkmark" : "")
            }
            Divider()
            ForEach(Array(StyleFlags.parts.enumerated()), id: \.offset) { _, p in
                Toggle(isOn: Binding(get: { store.style[keyPath: p.key] },
                                     set: { var s = store.style; s[keyPath: p.key] = $0; store.style = s })) {
                    Text(p.name)
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "paintbrush").font(.system(size: fs(11)))
                Text(store.styleName).font(.system(size: fs(10.5)))
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Estilo: Clásico, Apple o cada parte por separado (⌃⌘E alterna Clásico ↔ Apple)")
    }
}
