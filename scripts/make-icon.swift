import AppKit

let output = CommandLine.arguments[1]
for (size, name) in [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"), (128, "128x128"),
    (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"), (512, "512x512"), (1024, "512x512@2x")]
{
    let side = CGFloat(size)
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let unit = side / 100
    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * unit, y: y * unit) }
    func line(_ from: NSPoint, _ to: NSPoint, width: CGFloat, alpha: CGFloat) {
        let path = NSBezierPath()
        path.move(to: from)
        path.line(to: to)
        path.lineWidth = width * unit
        path.lineCapStyle = .round
        NSColor.white.withAlphaComponent(alpha).setStroke()
        path.stroke()
    }

    let frame = NSRect(x: 10 * unit, y: 10 * unit, width: 80 * unit, height: 80 * unit)
    NSColor(srgbRed: 0.055, green: 0.353, blue: 0.4, alpha: 1).setFill()
    NSBezierPath(roundedRect: frame, xRadius: 18 * unit, yRadius: 18 * unit).fill()

    // На малих розмірах тонкі ванти зливаються, тому їх менше.
    let stays = size < 64 ? 2 : 4
    for step in 1...stays {
        let reach = 28 * CGFloat(step) / CGFloat(stays)
        let top = 68 - CGFloat(stays - step) * 5
        for direction in [-1.0, 1.0] {
            line(point(50, top), point(50 + direction * reach, 36), width: size < 64 ? 2.5 : 1.4, alpha: 0.6)
        }
    }
    line(point(20, 36), point(80, 36), width: 4.5, alpha: 1)
    line(point(50, 23), point(50, 68), width: 4.5, alpha: 1)
    NSColor(srgbRed: 1, green: 0.769, blue: 0.302, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 45 * unit, y: 69 * unit, width: 10 * unit, height: 10 * unit)).fill()

    let png = bitmap.representation(using: .png, properties: [:])!
    try png.write(to: URL(fileURLWithPath: "\(output)/icon_\(name).png"))
}
