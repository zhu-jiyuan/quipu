import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let sticker = CommandLine.arguments.dropFirst(2).first
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let cord: [CGPoint] = [
    (628, 40), (628, 180), (628, 229), (636, 323), (674, 340), (706, 306), (680, 266), (632, 285), (615, 321),
    (624, 376), (628, 399), (636, 493), (674, 510), (706, 476), (680, 436), (632, 455), (615, 491), (624, 546),
    (628, 569), (636, 663), (674, 680), (706, 646), (680, 606), (632, 625), (615, 661), (624, 716), (628, 800),
].map { CGPoint(x: $0.0, y: $0.1) }
let hand: [CGPoint] = [
    (-68, 820), (161, 665), (245, 598), (253, 533), (280, 463), (318, 458), (327, 512), (325, 572), (425, 512),
    (522, 450), (575, 435), (595, 453), (572, 497), (477, 564), (432, 601), (476, 645), (468, 696), (420, 708),
    (390, 658), (412, 727), (387, 768), (339, 769), (314, 716), (326, 781), (298, 811), (255, 805), (239, 770),
    (180, 824), (14, 940),
].map { CGPoint(x: $0.0, y: $0.1) }

func color(_ hex: UInt32) -> CGColor {
    CGColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: 1
    )
}

func smooth(_ points: [CGPoint]) -> CGPath {
    let p = [points[0]] + points + [points[points.count - 1]]
    let path = CGMutablePath()
    path.move(to: points[0])
    for i in 1..<p.count - 2 {
        path.addCurve(
            to: p[i + 1],
            control1: CGPoint(x: p[i].x + (p[i + 1].x - p[i - 1].x) / 6, y: p[i].y + (p[i + 1].y - p[i - 1].y) / 6),
            control2: CGPoint(x: p[i + 1].x - (p[i + 2].x - p[i].x) / 6, y: p[i + 1].y - (p[i + 2].y - p[i].y) / 6)
        )
    }
    return path
}

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let context = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    let scale = CGFloat(pixels) / 1024
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: scale, y: -scale)

    let body = CGPath(
        roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil
    )
    context.saveGState()
    // Shadow offsets are in pixels, not affected by the scale above.
    context.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 28 * scale, color: CGColor(gray: 0, alpha: 0.25))
    context.addPath(body)
    context.setFillColor(color(0xF4F2EC))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(body)
    context.clip()
    context.setFillColor(color(0xE6C4AE))
    context.fillEllipse(in: CGRect(x: 640 - 248, y: 480 - 248, width: 496, height: 496))
    context.setStrokeColor(color(0x1D1B18))
    context.setLineCap(.round)
    context.setLineJoin(.round)
    for (line, width) in [(cord, 26.0), (hand, 28.0)] {
        context.addPath(smooth(line))
        context.setLineWidth(width)
        context.strokePath()
    }
    context.restoreGState()
    if let sticker { stick(sticker, on: context, scale: scale) }
    return rep.representation(using: .png, properties: [:])!
}

func stick(_ word: String, on context: CGContext, scale: CGFloat) {
    let bold = NSFont.systemFont(ofSize: 150, weight: .heavy)
    let font = NSFont(descriptor: bold.fontDescriptor.withDesign(.rounded) ?? bold.fontDescriptor, size: 150) ?? bold
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: word, attributes: [
        .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(0x1D1B18),
    ]))
    let text = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    let label = CGPath(
        roundedRect: CGRect(x: -text.width / 2 - 64, y: -104, width: text.width + 128, height: 208),
        cornerWidth: 72, cornerHeight: 72, transform: nil
    )
    context.saveGState()
    context.translateBy(x: 704, y: 792)
    context.rotate(by: -0.14)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -6 * scale), blur: 16 * scale, color: CGColor(gray: 0, alpha: 0.3))
    context.addPath(label)
    context.setLineWidth(40)
    context.setLineJoin(.round)
    context.setStrokeColor(color(0xFDFCF8))
    context.strokePath()
    context.restoreGState()
    context.addPath(label)
    context.setFillColor(color(0xF6E3A1))
    context.fillPath()
    context.scaleBy(x: 1, y: -1)
    context.textPosition = CGPoint(x: -text.midX, y: -text.midY)
    CTLineDraw(line, context)
    context.restoreGState()
}

for points in [16, 32, 128, 256, 512] {
    try render(pixels: points).write(to: output.appendingPathComponent("icon_\(points)x\(points).png"))
    try render(pixels: points * 2).write(to: output.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
