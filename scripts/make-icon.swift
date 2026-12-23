// Draws Resources/AppIcon.icns. Run from the repository root: swift scripts/make-icon.swift
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// The right-hand earbud, drawn around the canvas centre. The left one is its mirror image.
func drawBud() {
    let shadow = NSShadow()
    shadow.shadowColor = color(0x000000, 0.35)
    shadow.shadowBlurRadius = 26
    shadow.shadowOffset = NSSize(width: 0, height: -14)

    // Ear tip, behind the body
    NSGraphicsContext.saveGraphicsState()
    let tilt = NSAffineTransform()
    tilt.translateX(by: 742, yBy: 618)
    tilt.rotate(byDegrees: -18)
    tilt.concat()
    let tip = NSBezierPath(roundedRect: NSRect(x: -62, y: -78, width: 124, height: 156), xRadius: 58, yRadius: 58)
    NSGradient(starting: color(0x9AA6BD), ending: color(0x5F6C86))!.draw(in: tip, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Body and stem as one shape
    let body = NSBezierPath(ovalIn: NSRect(x: 556, y: 520, width: 200, height: 200))
    body.append(NSBezierPath(roundedRect: NSRect(x: 556, y: 296, width: 96, height: 330), xRadius: 48, yRadius: 48))
    body.windingRule = .nonZero
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    color(0xF4F7FC).setFill()
    body.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    body.addClip()
    NSGradient(starting: color(0xFFFFFF), ending: color(0xC9D3E4))!
        .draw(in: NSRect(x: 540, y: 290, width: 230, height: 440), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Microphone slot
    color(0x44506A).setFill()
    NSBezierPath(roundedRect: NSRect(x: 590, y: 330, width: 28, height: 10), xRadius: 5, yRadius: 5).fill()
}

func drawIcon() {
    // Apple's macOS icon grid: an 824 pt tile centred on a 1024 pt canvas.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(colors: [color(0x3D7BFF), color(0x2747B8), color(0x161F47)])!.draw(in: tile, angle: -70)
    NSGraphicsContext.saveGraphicsState()
    tile.addClip()

    // Sound waves
    for (index, radius) in [250, 330, 410].enumerated() {
        let wave = NSBezierPath(ovalIn: NSRect(x: 512 - radius, y: 540 - radius, width: radius * 2, height: radius * 2))
        wave.lineWidth = 10
        color(0xFFFFFF, 0.20 - CGFloat(index) * 0.055).setStroke()
        wave.stroke()
    }

    drawBud()
    let mirror = NSAffineTransform()
    mirror.translateX(by: 1024, yBy: 0)
    mirror.scaleX(by: -1, yBy: 1)
    mirror.concat()
    drawBud()
    NSGraphicsContext.restoreGraphicsState()

    let edge = NSBezierPath(roundedRect: NSRect(x: 102, y: 102, width: 820, height: 820), xRadius: 184, yRadius: 184)
    edge.lineWidth = 4
    color(0xFFFFFF, 0.18).setStroke()
    edge.stroke()
}

func png(pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current!.imageInterpolation = .high
    let scale = NSAffineTransform()
    scale.scale(by: CGFloat(pixels) / 1024)
    scale.concat()
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for size in [16, 32, 128, 256, 512] {
    try png(pixels: size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(pixels: size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
try png(pixels: 256).write(to: URL(fileURLWithPath: "docs/icon.png"))
print(iconutil.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns and docs/icon.png" : "iconutil failed")
