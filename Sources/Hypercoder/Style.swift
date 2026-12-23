import SwiftUI
import AppKit

/// "Apple-like" style, in parts: each one can be turned on or off separately to see its effect.
struct StyleFlags: Codable, Equatable {
    var tipografia = false   // 1. a fixed set of font sizes (10·11·13·15·20)
    var reticula = false     // 4. margins and spacing on the 8-pt grid
    var proporcion = true    // 5. golden-ratio columns (on in every preset)
    var esquinas = false     // 6. the same corner radius everywhere (10 / 6, continuous curve)
    var color = false        // 7. a single accent color
    var separadores = false  // 8. separate with space, not boxes or borders
    var minimal = false      // 11-12. hide what isn't used, collapsible panels, polished empty states
    var movimiento = false   // 13. smooth 0.2 s animations
    var lectura = false      // 3. chat at 15 pt, 1.45 line height
    var serif = false        // 2. Claude's answers in New York (Apple's serif)

    /// What is written to disk: a ratio lost by dragging a panel comes back on the next launch.
    func toSave(panelsDragged: Bool) -> StyleFlags {
        var s = self
        if panelsDragged { s.proporcion = true }
        return s
    }

    static let classic = StyleFlags()
    static let apple = StyleFlags(tipografia: true, reticula: true, proporcion: true, esquinas: true, color: true,
                                  separadores: true, minimal: true, movimiento: true, lectura: true, serif: false)

    static let parts: [(key: WritableKeyPath<StyleFlags, Bool>, name: String.LocalizationValue, detail: String.LocalizationValue)] = [
        (\.tipografia, "Tipografía", "Solo cuatro tamaños de letra, siempre los mismos"),
        (\.lectura, "Lectura del chat", "15 pt, interlineado 1,45"),
        (\.serif, "Letra serif en las respuestas", "New York, la serif de Apple, para leer"),
        (\.reticula, "Retícula de 8 pt", "Márgenes y separaciones múltiplos de 8"),
        (\.proporcion, "Proporción áurea", "Centro y paneles en relación 1,618 : 1"),
        (\.esquinas, "Esquinas iguales", "10 pt en tarjetas y 6 pt en controles"),
        (\.color, "Un solo color", "Solo el acento del sistema y los estados"),
        (\.separadores, "Espacio en vez de cajas", "Sin fondos ni bordes en las tarjetas"),
        (\.minimal, "Menos es más", "Atajos y A± ocultos hasta pasar el ratón"),
        (\.movimiento, "Movimiento suave", "Animaciones de 0,2 s al abrir y cambiar"),
    ]
}

/// Spacing on the 8-pt grid (when enabled).
@MainActor func sp(_ v: CGFloat) -> CGFloat {
    guard AppStore.shared.style.reticula, v > 2 else { return v }
    let grid: [CGFloat] = [4, 8, 12, 16, 24, 32, 40, 48, 64]
    return grid.min { abs($0 - v) < abs($1 - v) } ?? v
}

/// Consistent corner radius (when enabled).
@MainActor func rad(_ v: CGFloat) -> CGFloat {
    guard AppStore.shared.style.esquinas else { return v }
    return v >= 8 ? 10 : (v >= 4 ? 6 : v)
}

/// Fixed four-size type scale (plus one for labels).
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

/// Background of windows and panels: always solid, nothing behind shows through.
struct PanelBackground: View {
    var body: some View { Color(nsColor: .windowBackgroundColor) }
}

/// Goes in the background of a window's content: makes the window opaque, keeps it inside the screen
/// and leaves its scroll bar always in view (macOS hides it until you scroll).
struct SolidWindow: NSViewRepresentable {
    final class Probe: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, observer == nil else { return }
            // macOS goes back to its own style when a mouse is plugged in or the preference changes.
            observer = NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.apply() }
            }
            DispatchQueue.main.async { [weak self] in
                self?.apply()
                if let w = self?.window, let screen = w.screen ?? .main { w.setFrame(w.constrainFrameRect(w.frame, to: screen), display: true) }
            }
        }

        func apply() {
            guard let window else { return }
            window.isOpaque = true
            window.backgroundColor = .windowBackgroundColor
            func visit(_ v: NSView) {
                if let s = v as? NSScrollView {
                    s.hasVerticalScroller = true
                    s.autohidesScrollers = false
                    s.scrollerStyle = .legacy
                }
                v.subviews.forEach(visit)
            }
            window.contentView.map(visit)
        }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) { DispatchQueue.main.async { v.apply() } }
}

/// "Style" menu in the tab bar: Classic / Apple and each part separately.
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
                    Text(tr(p.name))
                }
            }
        } label: {
            // Only the icon: the room is for the projects.
            Image(systemName: "paintbrush").font(.system(size: fs(11))).accessibilityLabel(store.styleLabel)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Estilo: Clásico, Apple o cada parte por separado (⌃⌘E alterna Clásico ↔ Apple)")
    }
}
