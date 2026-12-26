import SwiftUI
import AppKit

/// Settings window (⌘,). Everything is saved in ~/Library/Preferences/com.horacio.hypercoder.plist.
struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var language = AppLanguage.saved
    @State private var languageChanged = false

    var body: some View {
        @Bindable var s = store
        Form {
            Section("Idioma") {
                Picker("Idioma de la interfaz", selection: $language) {
                    Text("El del sistema").tag(AppLanguage.auto)
                    Text(verbatim: "Español").tag(AppLanguage.es)
                    Text(verbatim: "English").tag(AppLanguage.en)
                }
                .onChange(of: language) { _, l in AppLanguage.saved = l; languageChanged = true }
                if languageChanged {
                    HStack {
                        Text("El cambio se aplica al reiniciar Hypercoder.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Reiniciar") { store.requestRestart() }
                    }
                }
            }
            Section("Memoria") {
                Picker("Dormir las sesiones paradas", selection: $s.sleepMinutes) {
                    Text("A los 15 minutos").tag(15.0)
                    Text("A los 30 minutos").tag(30.0)
                    Text("A la hora").tag(60.0)
                    Text("A las 2 horas").tag(120.0)
                    Text("Nunca").tag(0.0)
                }
                Text("Cierra el proceso de las sesiones que no usas para liberar memoria; al volver a una se retoma sola. No duerme las que trabajan, te esperan, tienen texto sin enviar o han dejado algo en marcha.")
                    .font(.caption).foregroundStyle(.secondary)
            }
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
                Picker("Proyectos", selection: $s.projectsInBar) {
                    Text("En el panel izquierdo").tag(false)
                    Text("En la barra superior").tag(true)
                }
                Toggle("Mostrar la memoria (proyecto y sesiones)", isOn: $s.showMemory)
                Toggle("Claude: ver solo el resultado, sin los pasos intermedios", isOn: $s.onlyResults)
                Text("Es la vista «focus» de Claude, dentro de la misma ventana. Las sesiones paradas se reabren solas; las que trabajan o tienen algo a medias cambian la próxima vez que se abran. En una sesión, /focus vuelve a enseñar los pasos.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Partir en varias líneas los nombres largos de los paneles", isOn: $s.wrapLines)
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
                            Text(tr(p.name))
                            Text(tr(p.detail)).font(.caption).foregroundStyle(.secondary)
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
                LabeledContent("Ancho máximo del chat y la terminal") {
                    HStack {
                        Slider(value: $s.terminalMaxWidth, in: 0...1600, step: 50)
                        Text(store.terminalMaxWidth == 0 ? tr("todo") : "\(Int(store.terminalMaxWidth)) pt").monospacedDigit().frame(width: 70)
                    }
                }
                TextField("Ruta de claude (vacío = la de tu terminal)", text: $s.claudePathOverride)
                TextField("Otras máquinas por SSH para sesiones nuevas, separadas por comas", text: $s.remoteHost)
                ForEach(store.remoteHosts, id: \.self) { h in
                    TextField(tr("Carpeta de este Mac donde montas \(h)"), text: Binding(get: { store.remoteDisks[h]?.folder ?? "" }, set: { store.remoteDisks[h, default: RemoteDisk()].folder = $0 }))
                    TextField(tr("Comando que monta \(h) (opcional)"), text: Binding(get: { store.remoteDisks[h]?.command ?? "" }, set: { store.remoteDisks[h, default: RemoteDisk()].command = $0 }))
                }
                if !store.remoteHosts.isEmpty {
                    Text("Con la carpeta (rclone, sshfs…), el botón de carpeta de una sesión abre su proyecto de la otra máquina en el Finder. Debe mostrar tu carpeta personal de allí.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Cursor") {
                Toggle("Usar los proyectos recientes de Cursor en ⌘O", isOn: $s.useCursorRecents)
                Toggle("Separar las sesiones archivadas en Cursor", isOn: $s.useCursorArchive)
            }
            Section {
                @Bindable var faena = FaenaStore.shared
                TextField("Servidor de Faena (vacío = sin usar)", text: $faena.server)
                TextField("Fichero con el token de Faena", text: $faena.tokenFile)
            } header: { Text(verbatim: "Faena") } footer: {
                Text("Enlaza sesiones de Claude con tareas. El fichero lleva una línea FAENA_TOKEN=…").font(.caption).foregroundStyle(.secondary)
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
        .scrollContentBackground(.hidden)
        // Never taller than the screen: the rest is reached by scrolling.
        .frame(width: 540, height: min(820, (NSScreen.main?.visibleFrame.height ?? 800) * 0.8))
        .background(SolidWindow())
        .background(PanelBackground())
    }
}
