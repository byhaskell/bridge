import AppKit
import UniformTypeIdentifiers

enum Theme {
    static let river = NSColor(srgb: 0x0E5A66)
    static let amber = NSColor(srgb: 0x8A5200)
    static let granite = NSColor(srgb: 0x46515C)
    static let brick = NSColor(srgb: 0x98302A)
    static let lamp = NSColor(srgb: 0xFFC44D)

    /// Річковий колір для елементів на тлі вікна, видимий в обох темах.
    static let accent = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(srgb: 0x43A9B7) : river
    }

    static func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight))
    }

    static func fileSymbol(_ name: String) -> String {
        guard let type = UTType(filenameExtension: (name as NSString).pathExtension) else { return "doc" }
        let symbols: [(UTType, String)] = [
            (.image, "photo"), (.movie, "film"), (.audio, "music.note"), (.archive, "archivebox"),
            (.pdf, "doc.richtext"), (.text, "doc.text"),
        ]
        return symbols.first { type.conforms(to: $0.0) }?.1 ?? "doc"
    }
}

private extension NSColor {
    convenience init(srgb hex: Int) {
        self.init(
            srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

final class ProgressBarView: NSView {
    var share = 0.0 {
        didSet {
            needsDisplay = true
            setAccessibilityValue(share)
        }
    }

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) не використовується") }

    override var intrinsicContentSize: NSSize { NSSize(width: 220, height: 6) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 3, yRadius: 3).fill()
        Theme.accent.setFill()
        let filled = NSRect(x: 0, y: 0, width: bounds.width * share, height: bounds.height)
        NSBezierPath(roundedRect: filled, xRadius: 3, yRadius: 3).fill()
    }
}

final class FileRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { false }
        set {}
    }

    override func drawSelection(in dirtyRect: NSRect) {
        Theme.accent.withAlphaComponent(0.22).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 7, yRadius: 7).fill()
    }
}
