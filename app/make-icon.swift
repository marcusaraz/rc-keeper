// Uygulama simgesini (1024 px PNG) çizer: build-app.sh çalıştırır.
import AppKit

let size = 1024.0
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// macOS simge ızgarası: 1024 tuvalde 824 px yuvarlatılmış kare
let inset = 100.0
let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let path = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
NSGraphicsContext.current?.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.set()
NSColor.black.setFill()
path.fill()
NSGraphicsContext.current?.restoreGraphicsState()
NSGradient(colors: [NSColor(calibratedRed: 0.10, green: 0.42, blue: 0.47, alpha: 1),
                    NSColor(calibratedRed: 0.05, green: 0.20, blue: 0.30, alpha: 1)])!
    .draw(in: path, angle: -90)

// Ortada telefon ve yayın dalgaları (SF Symbol)
let cfg = NSImage.SymbolConfiguration(pointSize: 430, weight: .medium)
    .applying(.init(hierarchicalColor: .white))
if let sym = NSImage(systemSymbolName: "iphone.radiowaves.left.and.right", accessibilityDescription: nil)?
    .withSymbolConfiguration(cfg) {
    let s = sym.size
    let scale = min(620 / s.width, 620 / s.height)
    let w = s.width * scale, h = s.height * scale
    sym.draw(in: NSRect(x: (size - w) / 2, y: (size - h) / 2, width: w, height: h))
}
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
