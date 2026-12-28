import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// What the clipboard or a drag brings to the chat's box.
enum ChatClip {
    /// The copied files or, if there are none and no text either, the copied image as a file.
    static func files(_ pb: NSPasteboard) -> [URL] {
        // Files first: Finder also puts their names as text.
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { return urls }
        return pb.string(forType: .string) == nil ? image(pb).map { [$0] } ?? [] : []
    }

    static func image(_ pb: NSPasteboard) -> URL? {
        if let png = pb.data(forType: .png) { return save(png: png) }
        return pb.data(forType: .tiff).flatMap(save(image:)) ?? NSImage(pasteboard: pb)?.tiffRepresentation.flatMap(save(image:))
    }

    /// Any image format, saved as PNG.
    static func save(image data: Data) -> URL? {
        NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]).flatMap(save(png:))
    }

    private static func save(png: Data) -> URL? {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("hypercoder-\(UUID().uuidString.prefix(8)).png")
        return (try? png.write(to: f)) == nil ? nil : f
    }

    /// Formats the agents take as an image; any other file goes as its path.
    static func isImage(_ f: URL) -> Bool { ["png", "jpg", "jpeg", "gif", "webp"].contains(f.pathExtension.lowercased()) }
}

/// The text box refuses a clipboard without text before SwiftUI hears about it (its Paste is disabled),
/// so ⌘V and ⌃V are caught before they reach it. It also puts the cursor in the box when the chat opens:
/// asked for while the view appears, `FocusState` alone is ignored.
struct PasteCatcher: NSViewRepresentable {
    let active: Bool
    let focus: () -> Void
    /// True if it took what was in the clipboard; otherwise the box pastes as usual.
    let paste: () -> Bool

    final class Catcher: NSView {
        var active = false
        var paste: () -> Bool = { false }
        var focus: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
            guard window != nil else { return }
            Task { [weak self] in
                for wait in [0, 50, 150, 300, 600] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    guard let self, let w = self.window, !(w.firstResponder is NSText) else { return }
                    self.focus()
                }
            }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                let mods = e.modifierFlags.intersection([.command, .shift, .control, .option])
                guard mods == [.command] || mods == [.control], e.charactersIgnoringModifiers?.lowercased() == "v" else { return e }
                return MainActor.assumeIsolated {
                    // In the box, or with the cursor nowhere (after a click on the conversation).
                    guard let self, let w = self.window, e.window === w, w.firstResponder === w || (self.active && w.firstResponder is NSTextView) else { return false }
                    return self.paste()
                } ? nil : e
            }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ v: Catcher, context: Context) { v.active = active; v.focus = focus; v.paste = paste }
    static func dismantleNSView(_ v: Catcher, coordinator: ()) { v.paste = { false }; v.focus = {} }
}

/// The images that go with the next message, each with its ✕.
struct ChatImages: View {
    @Binding var images: [URL]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: sp(8)) {
                ForEach(images, id: \.self) { f in
                    Group {
                        if let i = NSImage(contentsOf: f) { Image(nsImage: i).resizable().scaledToFill() } else { Image(systemName: "photo") }
                    }
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: rad(8)))
                    .overlay(RoundedRectangle(cornerRadius: rad(8)).stroke(Color.primary.opacity(0.15)))
                    .overlay(alignment: .topTrailing) {
                        Button { images.removeAll { $0 == f } } label: {
                            Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.65))
                        }
                        .buttonStyle(.plain).padding(3).help("Remove image")
                    }
                }
            }
        }
        .frame(height: 64)
    }
}
