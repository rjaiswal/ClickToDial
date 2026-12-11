// Draws the Click to Dial app icon and writes AppIcon.icns.
// Run from the project folder: swift scripts/make-icon.swift
import AppKit

func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let px = Int(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: size / 1024, y: size / 1024)

    // Background: the macOS icon grid's 824-point rounded square, green gradient.
    let bg = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                          xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28,
                  color: NSColor.black.withAlphaComponent(0.3).cgColor)
    NSColor(red: 0.16, green: 0.68, blue: 0.33, alpha: 1).setFill()
    bg.fill()
    ctx.restoreGState()
    NSGradient(starting: NSColor(red: 0.36, green: 0.85, blue: 0.47, alpha: 1),
               ending: NSColor(red: 0.12, green: 0.60, blue: 0.29, alpha: 1))!
        .draw(in: bg, angle: -90)

    // Handset, drawn upright around the origin, then tilted.
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 512)
    ctx.rotate(by: -.pi / 4)
    ctx.translateBy(x: -30, y: 0)
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18,
                  color: NSColor.black.withAlphaComponent(0.25).cgColor)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    NSColor.white.set()

    let handle = NSBezierPath()
    handle.move(to: NSPoint(x: 20, y: 200))
    handle.curve(to: NSPoint(x: 20, y: -200),
                 controlPoint1: NSPoint(x: -95, y: 110),
                 controlPoint2: NSPoint(x: -95, y: -110))
    handle.lineWidth = 92
    handle.lineCapStyle = .round
    handle.stroke()

    for y in [215.0, -215.0] {
        let cup = NSBezierPath(roundedRect: NSRect(x: -20, y: y - 85, width: 230, height: 170),
                               xRadius: 70, yRadius: 70)
        cup.fill()
    }
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let png = drawIcon(size: CGFloat(base * scale)).representation(using: .png, properties: [:])!
        try! png.write(to: iconset.appendingPathComponent(name))
    }
}
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", "AppIcon.icns"]
try! task.run()
task.waitUntilExit()
try! drawIcon(size: 1024).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/dev/null"))
print(task.terminationStatus == 0 ? "Wrote AppIcon.icns" : "iconutil failed")
