// Renders the Islet app icon (1024×1024 PNG). Usage: swift make-icon.swift <output.png>
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let size: CGFloat = 1024

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Rounded-square base with a deep ocean gradient.
let inset: CGFloat = 100
let baseRect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let base = NSBezierPath(roundedRect: baseRect, xRadius: 185, yRadius: 185)
NSGradient(colors: [
    NSColor(srgbRed: 0.05, green: 0.36, blue: 0.62, alpha: 1),
    NSColor(srgbRed: 0.02, green: 0.10, blue: 0.24, alpha: 1),
])!.draw(in: base, angle: -90)

// Soft glow behind the island.
let glowRect = NSRect(x: size / 2 - 300, y: size / 2 - 40, width: 600, height: 360)
NSGradient(colors: [
    NSColor(srgbRed: 0.35, green: 0.85, blue: 1.0, alpha: 0.45),
    NSColor(srgbRed: 0.35, green: 0.85, blue: 1.0, alpha: 0),
])!.draw(in: NSBezierPath(ovalIn: glowRect), relativeCenterPosition: .zero)

// The island itself.
let islandRect = NSRect(x: size / 2 - 250, y: size / 2 + 40, width: 500, height: 150)
let island = NSBezierPath(roundedRect: islandRect, xRadius: 75, yRadius: 75)
NSColor.black.setFill()
island.fill()

// Little "album art" and waveform inside the island.
let art = NSBezierPath(roundedRect: NSRect(x: islandRect.minX + 40, y: islandRect.midY - 38, width: 76, height: 76), xRadius: 18, yRadius: 18)
NSGradient(colors: [
    NSColor(srgbRed: 1.0, green: 0.45, blue: 0.35, alpha: 1),
    NSColor(srgbRed: 1.0, green: 0.75, blue: 0.25, alpha: 1),
])!.draw(in: art, angle: -45)
let barHeights: [CGFloat] = [40, 70, 52, 84]
for (i, h) in barHeights.enumerated() {
    let x = islandRect.maxX - 150 + CGFloat(i) * 28
    let bar = NSBezierPath(roundedRect: NSRect(x: x, y: islandRect.midY - h / 2, width: 16, height: h), xRadius: 8, yRadius: 8)
    NSColor(srgbRed: 0.45, green: 0.9, blue: 1.0, alpha: 1).setFill()
    bar.fill()
}

// Waves under the island.
NSColor(srgbRed: 0.55, green: 0.9, blue: 1.0, alpha: 0.35).setStroke()
for row in 0..<3 {
    let y = size / 2 - 90 - CGFloat(row) * 70
    let wave = NSBezierPath()
    wave.lineWidth = 18
    wave.lineCapStyle = .round
    wave.move(to: NSPoint(x: 300, y: y))
    wave.curve(to: NSPoint(x: 512, y: y), controlPoint1: NSPoint(x: 370, y: y + 40), controlPoint2: NSPoint(x: 440, y: y - 40))
    wave.curve(to: NSPoint(x: 724, y: y), controlPoint1: NSPoint(x: 584, y: y + 40), controlPoint2: NSPoint(x: 654, y: y - 40))
    wave.stroke()
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
print("wrote \(output)")
