import SwiftUI
import AppKit

/// Settings window (⌘,). Everything is saved in ~/Library/Preferences/com.horacio.hypercoder.plist.
struct SettingsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var s = store
        Form {
            Section("Aspecto") {
                LabeledContent("Tamaño del texto") {
                    HStack {
                        Slider(value: Binding(get: { store.fontScale }, set: { v in
                            store.fontScale = (v * 10).rounded() / 10
                            store.zoom(0 * 0 + 99) // applies and saves without changing the value
                        }), in: AppStore.minScale...AppStore.maxScale, step: 0.1)
                        Text("\(Int((store.fontScale * 100).rounded())) %").monospacedDigit().frame(width: 44)
                    }
                }
                Picker("Al abrir una sesión, ver", selection: Binding(get: { store.chatMode }, set: { store.setChatMode($0) })) {
                    Text("Chat (como Cursor)").tag(true)
                    Text("Terminal").tag(false)
                }
                Toggle("Mostrar la memoria en la barra de pestañas", isOn: $s.showMemory)
                Toggle("Color en el proyecto seleccionado; los demás, de blanco a gris (de negro a gris en oscuro)", isOn: $s.tintTabs)
            }
            Section("Estilo") {
                Picker("Conjunto", selection: Binding(get: { store.styleName }, set: { v in
                    if v == "Clásico" { store.applyPreset(.classic) } else if v == "Apple" { store.applyPreset(.apple) }
                })) {
                    Text("Clásico").tag("Clásico")
                    Text("Apple").tag("Apple")
                    if store.styleName == "Personalizado" { Text("Personalizado").tag("Personalizado") }
                }
                ForEach(Array(StyleFlags.parts.enumerated()), id: \.offset) { _, p in
                    Toggle(isOn: Binding(get: { store.style[keyPath: p.key] },
                                         set: { var x = store.style; x[keyPath: p.key] = $0; store.style = x })) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.name)
                            Text(p.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Terminal") {
                Picker("Tema", selection: $s.claudeTheme) {
                    Text("Automático (como el sistema)").tag("auto")
                    Text("Oscuro").tag("dark")
                    Text("Claro").tag("light")
                    Text("Oscuro, para daltonismo").tag("dark-daltonized")
                    Text("Claro, para daltonismo").tag("light-daltonized")
                    Text("Oscuro, colores de la terminal").tag("dark-ansi")
                    Text("Claro, colores de la terminal").tag("light-ansi")
                }
                LabeledContent("Tamaño de letra") {
                    HStack {
                        Slider(value: $s.terminalFontSize, in: 10...20, step: 1)
                        Text("\(Int(store.terminalFontSize)) pt").monospacedDigit().frame(width: 44)
                    }
                }
                LabeledContent("Interlineado") {
                    HStack {
                        Slider(value: $s.terminalLineSpacing, in: 1.0...1.8, step: 0.02)
                        Text(String(format: "%.2f", store.terminalLineSpacing)).monospacedDigit().frame(width: 44)
                    }
                }
                LabeledContent("Ancho máximo de lectura") {
                    HStack {
                        Slider(value: $s.terminalMaxWidth, in: 0...1600, step: 50)
                        Text(store.terminalMaxWidth == 0 ? "sin límite" : "\(Int(store.terminalMaxWidth)) pt").monospacedDigit().frame(width: 70)
                    }
                }
                TextField("Ruta de claude (vacío = la de tu terminal)", text: $s.claudePathOverride)
            }
            Section("Cursor") {
                Toggle("Usar los proyectos recientes de Cursor en ⌘O", isOn: $s.useCursorRecents)
                Toggle("Separar las sesiones archivadas en Cursor", isOn: $s.useCursorArchive)
            }
            Section {
                HStack {
                    Text("Fichero de ajustes").foregroundStyle(.secondary)
                    Spacer()
                    Button("Mostrar en Finder") {
                        let url = FileManager.default.homeDirectoryForCurrentUser
                            .appendingPathComponent("Library/Preferences/com.horacio.hypercoder.plist")
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
            } footer: {
                Text("~/Library/Preferences/com.horacio.hypercoder.plist · Para editarlo a mano, cierra antes Hypercoder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
}
