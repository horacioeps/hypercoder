import SwiftUI
import AppKit

// A CARD THAT EXPLAINS A BUTTON: leave the mouse still on it for a few seconds (4 unless changed in Settings) and a card says what
// it is, in the words of the manual's section; a click on the card opens the manual there. The system's yellow tag (`.help`) still
// comes out first, with the name and the shortcut, and makes way for the card.
//
// The card takes neither the keyboard nor the clicks of what is under it. It goes away when the mouse leaves the button (with a
// moment to reach the card), and on any click, key or turn of the wheel.

extension View {
    /// `topic`: section of the manual that explains this.
    func explains(_ topic: String) -> some View { background(ExplainedArea(topic: topic)) }
}

/// Marks where the button is; the smallest area under the mouse is the one explained.
private struct ExplainedArea: NSViewRepresentable {
    let topic: String
    func makeNSView(context: Context) -> Area { let v = Area(); v.topic = topic; return v }
    func updateNSView(_ v: Area, context: Context) { v.topic = topic }

    final class Area: NSView {
        var topic = ""
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { Explainer.shared.areas.add(self) } else { Explainer.shared.areas.remove(self) }
        }
        /// On the screen, without the part scrolled out of sight.
        var frameOnScreen: CGRect? {
            guard let window, window.isVisible, !isHiddenOrHasHiddenAncestor else { return nil }
            let seen = visibleRect.intersection(bounds) // views don't clip: the visible part may be larger than the view
            return seen.isEmpty ? nil : window.convertToScreen(convert(seen, to: nil))
        }
    }
}

/// When the card comes out: the mouse has been still long enough. It says so for a moment, in case the panels were being
/// redrawn just then, until `cancel`; after that, not again until the mouse moves.
struct StillMouse {
    private var at = CGPoint(x: -1, y: -1)
    private var since = 0.0
    private var spent = true

    mutating func rested(at p: CGPoint, now: Double, for delay: Double) -> Bool {
        if hypot(p.x - at.x, p.y - at.y) > 2 { at = p; since = now; spent = false; return false }
        return !spent && now - since >= delay && now - since < delay + 1.5
    }
    /// Shown, or a click or a key.
    mutating func cancel() { spent = true }
}

@MainActor final class Explainer {
    static let shared = Explainer()
    static let delays: [Double] = [2, 4, 6, 10]
    /// Time to go from the button to the card.
    private static let grace = 0.5

    fileprivate let areas = NSHashTable<ExplainedArea.Area>.weakObjects()
    private var still = StillMouse()
    private var panel: NSPanel?
    private(set) var shown: String?
    private var around = CGRect.zero
    private var lastInside = 0.0
    /// The button just clicked: nothing more about it until the mouse leaves.
    private var done: CGRect?
    /// Tests put the mouse where they want.
    var testMouse: CGPoint?
    private var mouse: CGPoint { testMouse ?? NSEvent.mouseLocation }

    func start() {
        let t = Timer(timeInterval: 0.2, repeats: true) { _ in MainActor.assumeIsolated { Explainer.shared.tick() } }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]) { e in
            MainActor.assumeIsolated { Explainer.shared.passes(e) } ? e : nil
        }
    }

    private func passes(_ e: NSEvent) -> Bool {
        if e.type == .leftMouseDown, let panel, e.window === panel { openManual(); return false }
        still.cancel()
        if e.type != .scrollWheel, e.type != .keyDown { done = area(at: mouse)?.frame }
        hide()
        return true
    }

    /// A click on the card.
    func openManual() {
        let topic = shown
        still.cancel()
        hide()
        if let topic { AppStore.shared.openManual(topic) }
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime, p = mouse
        if shown != nil {
            if around.insetBy(dx: -4, dy: -4).contains(p) || panel?.frame.insetBy(dx: -4, dy: -4).contains(p) == true { lastInside = now }
            if now - lastInside > Self.grace || !(NSApp.isActive || testMouse != nil) { hide() }
            return
        }
        if let d = done, !d.contains(p) { done = nil }
        let store = AppStore.shared
        guard still.rested(at: p, now: now, for: store.explainAfter), store.explainsButtons, done == nil,
              NSApp.isActive || testMouse != nil, NSEvent.pressedMouseButtons == 0,
              let a = area(at: p), let s = ManualBook.shared.section(a.topic) else { return }
        still.cancel()
        show(s, by: a, mouse: p)
        lastInside = now
    }

    /// The smallest one under the mouse, unless another window or an open panel covers it.
    private func area(at p: CGPoint) -> (topic: String, frame: CGRect, window: NSWindow)? {
        let s = AppStore.shared
        let only = ProjectCreator.shared.isShown ? "new-project" : s.showPicker ? "project-lists" : s.showTasks ? "faena" : ReviewStore.shared.isShown ? "review-sessions" : Journal.shared.isShown ? "journal" : s.snoozeTarget != nil ? "snooze" : nil
        let front = testMouse == nil ? NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: 0) : nil
        return areas.allObjects.compactMap { a -> (topic: String, frame: CGRect, window: NSWindow)? in
            guard only == nil || a.topic == only, let w = a.window, front == nil || w.windowNumber == front,
                  let f = a.frameOnScreen, f.contains(p) else { return nil }
            return (a.topic, f, w)
        }
        .min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    private func hide() {
        guard shown != nil else { return }
        shown = nil
        panel?.orderOut(nil)
    }

    private func show(_ s: ManualBook.Section, by a: (topic: String, frame: CGRect, window: NSWindow), mouse p: CGPoint) {
        let panel = panel ?? Self.makePanel()
        self.panel = panel
        let host = NSHostingView(rootView: ExplanationCard(title: s.title, text: s.summary))
        panel.contentView = host
        panel.appearance = a.window.effectiveAppearance
        let size = host.fittingSize
        let screen = (a.window.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        panel.setFrame(NSRect(origin: Self.place(size, by: a.frame, mouse: p, in: screen), size: size), display: true)
        // The yellow tag says less and would be on top.
        for w in NSApp.windows where w.isVisible && String(describing: type(of: w)).contains("ToolTip") { w.orderOut(nil) }
        if DebugSnapshot.isOn { panel.alphaValue = 0; panel.ignoresMouseEvents = true }
        panel.orderFrontRegardless()
        shown = s.id
        around = a.frame
    }

    /// Under the button, or over it if there is no room; next to the mouse when the button is a tall area. Never off the screen.
    nonisolated static func place(_ size: CGSize, by button: CGRect, mouse: CGPoint, in screen: CGRect) -> CGPoint {
        let tall = button.height > 60
        let top = tall ? mouse.y - 14 : button.minY - 6, bottom = tall ? mouse.y + 14 : button.maxY + 6
        let x = max(screen.minX + 6, min(mouse.x - 24, screen.maxX - size.width - 6))
        let y = top - size.height >= screen.minY + 6 ? top - size.height : min(bottom, screen.maxY - size.height - 6)
        return CGPoint(x: x, y: y)
    }

    private static func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.fullScreenAuxiliary, .transient, .ignoresCycle]
        return p
    }
}

struct ExplanationCard: View {
    let title: String
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title).font(.system(size: fs(13), weight: .semibold))
            Text(verbatim: text.replacingOccurrences(of: "\n", with: " ")).font(.system(size: fs(12.5))).lineSpacing(2)
            Text("Read more in the manual ›").font(.system(size: fs(12), weight: .medium)).foregroundStyle(Color.accentColor)
        }
        .fixedSize(horizontal: false, vertical: true)
        // Not `fs`: that is for letters, and with the type scale on it goes up to 20 at most.
        .frame(width: 300 * CGFloat(AppStore.shared.panelScale), alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: rad(9)).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: rad(9)).strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
    }
}
