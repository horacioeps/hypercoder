// Icono de Hypercoder al estilo de macOS 26: cuadrado de esquinas continuas con degradado grafito,
// brillo suave arriba y el símbolo «›_» en blanco con el cursor en naranja.
import AppKit
let size = CGFloat(Int(CommandLine.arguments[2])!)
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let inset = size * 0.098
let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let r = rect.width * 0.225
let path = NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)
NSGraphicsContext.current?.saveGraphicsState()
let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowBlurRadius = size * 0.03; shadow.shadowOffset = NSSize(width: 0, height: -size * 0.012); shadow.set()
NSGradient(colors: [NSColor(calibratedRed: 0.20, green: 0.20, blue: 0.23, alpha: 1),
                    NSColor(calibratedRed: 0.07, green: 0.07, blue: 0.09, alpha: 1)])!.draw(in: path, angle: -90)
NSGraphicsContext.current?.restoreGraphicsState()
// Brillo en la mitad de arriba.
path.addClip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.10), NSColor.white.withAlphaComponent(0)])!
    .draw(in: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2), angle: -90)
// Borde fino.
NSColor.white.withAlphaComponent(0.08).setStroke(); path.lineWidth = max(1, size * 0.004); path.stroke()
// Símbolo.
let font = NSFont.monospacedSystemFont(ofSize: size * 0.30, weight: .semibold)
let chevron = NSAttributedString(string: "›", attributes: [.font: font, .foregroundColor: NSColor.white])
let cursor = NSAttributedString(string: "_", attributes: [.font: font, .foregroundColor: NSColor(calibratedRed: 1.0, green: 0.58, blue: 0.24, alpha: 1)])
let cw = chevron.size(), uw = cursor.size()
let total = cw.width + uw.width * 0.9
let x0 = (size - total) / 2, y0 = (size - cw.height) / 2 + size * 0.01
chevron.draw(at: NSPoint(x: x0, y: y0))
cursor.draw(at: NSPoint(x: x0 + cw.width * 0.95, y: y0))
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
