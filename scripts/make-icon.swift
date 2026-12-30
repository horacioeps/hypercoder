// Hypercoder icon in macOS 26 style. Warm coral gradient (so it stands apart from the
// dark terminal icons in the Dock) with a white window that has project tabs on top
// and a "›_" prompt inside: one window, several projects, a coding agent in each.
import AppKit
let size = CGFloat(Int(CommandLine.arguments[2])!)
// `mobile` as third argument: to the edges, since iOS rounds the corners by itself.
let mobile = CommandLine.arguments.dropFirst(3).first == "mobile"
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}
let coral = rgb(226, 98, 58)
let inset = mobile ? 0 : size * 0.098
let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let r = mobile ? 0 : rect.width * 0.225
let path = NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)
// Background with drop shadow.
NSGraphicsContext.current?.saveGraphicsState()
let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
shadow.shadowBlurRadius = size * 0.03; shadow.shadowOffset = NSSize(width: 0, height: -size * 0.012); shadow.set()
NSGradient(colors: [rgb(255, 140, 84), rgb(222, 72, 34)])!.draw(in: path, angle: -90)
NSGraphicsContext.current?.restoreGraphicsState()
NSGraphicsContext.current?.saveGraphicsState()
path.addClip()
// Soft highlight on the top half.
NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
    .draw(in: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2), angle: -90)
NSGraphicsContext.current?.restoreGraphicsState()
if !mobile { NSColor.white.withAlphaComponent(0.18).setStroke(); path.lineWidth = max(1, size * 0.004); path.stroke() }

// White window: body plus three tabs (the first one active and joined to the body).
let w = rect.width * 0.66, h = rect.width * 0.48
let body = NSRect(x: (size - w) / 2, y: (size - h) / 2 - size * 0.035, width: w, height: h)
let tabW = w * 0.29, tabH = h * 0.18, gap = w * 0.03, tr = tabH * 0.5, br = w * 0.1
let shade = NSShadow(); shade.shadowColor = rgb(110, 25, 0, 0.35)
shade.shadowBlurRadius = size * 0.03; shade.shadowOffset = NSSize(width: 0, height: -size * 0.012)
for i in 1..<3 {
    let tab = NSRect(x: body.minX + CGFloat(i) * (tabW + gap), y: body.maxY - tr, width: tabW, height: tabH + tr)
    NSColor.white.withAlphaComponent(0.5).setFill()
    NSBezierPath(roundedRect: tab, xRadius: tr, yRadius: tr).fill()
}
NSGraphicsContext.current?.saveGraphicsState()
shade.set()
let ctx = NSGraphicsContext.current!.cgContext
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
NSColor.white.setFill()
NSBezierPath(roundedRect: body, xRadius: br, yRadius: br).fill()
NSBezierPath(roundedRect: NSRect(x: body.minX, y: body.maxY - tr, width: tabW, height: tabH + tr), xRadius: tr, yRadius: tr).fill()
NSRect(x: body.minX, y: body.maxY - br, width: tabW, height: br).fill()
ctx.endTransparencyLayer()
NSGraphicsContext.current?.restoreGraphicsState()

// Prompt: graphite chevron and a coral cursor bar, drawn as shapes so they stay crisp.
let u = h * 0.11
let cx = body.minX + w * 0.27, cy = body.midY + h * 0.02
let chevron = NSBezierPath()
chevron.move(to: NSPoint(x: cx - u * 0.9, y: cy + u * 1.5))
chevron.line(to: NSPoint(x: cx + u * 0.9, y: cy))
chevron.line(to: NSPoint(x: cx - u * 0.9, y: cy - u * 1.5))
chevron.lineWidth = u * 0.95; chevron.lineCapStyle = .round; chevron.lineJoinStyle = .round
rgb(38, 38, 44).setStroke(); chevron.stroke()
coral.setFill()
let bar = NSRect(x: cx + u * 2.1, y: cy - u * 1.5 - u * 0.475, width: u * 3.4, height: u * 0.95)
NSBezierPath(roundedRect: bar, xRadius: u * 0.475, yRadius: u * 0.475).fill()
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
