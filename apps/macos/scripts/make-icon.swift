// Draws the app icon: a white check on a blue-to-teal rounded square. Usage: swift make-icon.swift OUT.iconset
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let size = CGFloat(pixels)
    let inset = size * 0.1
    let square = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
    let shape = NSBezierPath(roundedRect: square, xRadius: size * 0.18, yRadius: size * 0.18)
    NSGradient(
        starting: NSColor(red: 0.09, green: 0.42, blue: 0.86, alpha: 1),
        ending: NSColor(red: 0.13, green: 0.74, blue: 0.70, alpha: 1)
    )!.draw(in: shape, angle: -55)
    let check = NSBezierPath()
    check.move(to: NSPoint(x: size * 0.30, y: size * 0.50))
    check.line(to: NSPoint(x: size * 0.45, y: size * 0.35))
    check.line(to: NSPoint(x: size * 0.71, y: size * 0.65))
    check.lineWidth = size * 0.085
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    NSColor.white.setStroke()
    check.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try render(pixels: points).write(to: output.appendingPathComponent("icon_\(points)x\(points).png"))
    try render(pixels: points * 2).write(to: output.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
