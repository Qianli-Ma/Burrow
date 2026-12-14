// Renders Burrow's app icon (a burrow mound with a sparkle) to a 1024px PNG.
// Usage: swift scripts/make-icon.swift <out.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// macOS icon grid: 824px rounded square centered in 1024.
let inset: CGFloat = 100
let rect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let shape = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)

NSGraphicsContext.current?.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.set()
NSColor.black.setFill()
shape.fill()
NSGraphicsContext.current?.restoreGraphicsState()

// Sky gradient.
NSGradient(colors: [NSColor(calibratedRed: 0.22, green: 0.47, blue: 0.95, alpha: 1),
                    NSColor(calibratedRed: 0.42, green: 0.30, blue: 0.86, alpha: 1)])!
    .draw(in: shape, angle: -90)

shape.addClip()

// Soil mound.
let mound = NSBezierPath()
mound.move(to: NSPoint(x: rect.minX, y: rect.minY))
mound.line(to: NSPoint(x: rect.minX, y: rect.minY + 250))
mound.curve(to: NSPoint(x: rect.maxX, y: rect.minY + 250),
            controlPoint1: NSPoint(x: rect.minX + 200, y: rect.minY + 520),
            controlPoint2: NSPoint(x: rect.maxX - 200, y: rect.minY + 520))
mound.line(to: NSPoint(x: rect.maxX, y: rect.minY))
mound.close()
NSGradient(colors: [NSColor(calibratedRed: 0.55, green: 0.36, blue: 0.22, alpha: 1),
                    NSColor(calibratedRed: 0.36, green: 0.22, blue: 0.13, alpha: 1)])!
    .draw(in: mound, angle: -90)

// Burrow entrance.
let hole = NSBezierPath(ovalIn: NSRect(x: size / 2 - 120, y: rect.minY + 210, width: 240, height: 150))
NSColor(calibratedRed: 0.13, green: 0.08, blue: 0.05, alpha: 1).setFill()
hole.fill()

// Sparkle.
if let symbol = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)?
    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 300, weight: .semibold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))) {
    let s = symbol.size
    symbol.draw(in: NSRect(x: size / 2 - s.width / 2, y: rect.minY + 420, width: s.width, height: s.height))
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
