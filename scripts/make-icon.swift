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
    let frame = NSRect(x: side * 0.1, y: side * 0.1, width: side * 0.8, height: side * 0.8)
    let shape = NSBezierPath(roundedRect: frame, xRadius: side * 0.18, yRadius: side * 0.18)
    NSGradient(starting: NSColor(red: 0.16, green: 0.62, blue: 0.47, alpha: 1),
        ending: NSColor(red: 0.05, green: 0.36, blue: 0.42, alpha: 1))!.draw(in: shape, angle: -90)
    let configuration = NSImage.SymbolConfiguration(pointSize: side * 0.42, weight: .medium)
        .applying(.init(paletteColors: [.white]))
    let symbol = NSImage(systemSymbolName: "cable.connector", accessibilityDescription: nil)!
        .withSymbolConfiguration(configuration)!
    symbol.draw(in: NSRect(
        x: (side - symbol.size.width) / 2, y: (side - symbol.size.height) / 2,
        width: symbol.size.width, height: symbol.size.height))
    let png = bitmap.representation(using: .png, properties: [:])!
    try png.write(to: URL(fileURLWithPath: "\(output)/icon_\(name).png"))
}
