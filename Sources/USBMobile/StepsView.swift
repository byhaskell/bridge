import AppKit

/// Послідовні кроки, які треба зробити на телефоні.
final class StepsView: NSStackView {
    func show(reason: String, steps: [String], color: NSColor) {
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        orientation = .vertical
        alignment = .leading
        spacing = 18
        if !reason.isEmpty { addArrangedSubview(Self.text(reason)) }
        guard steps.count > 1 else {
            steps.forEach { addArrangedSubview(Self.text($0)) }
            return
        }
        for (index, step) in steps.enumerated() {
            let row = NSStackView(views: [StepNumberView(index + 1, color), Self.text(step)])
            row.alignment = .top
            row.spacing = 14
            addArrangedSubview(row)
        }
    }

    private static func text(_ string: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: string)
        label.font = .systemFont(ofSize: 15)
        label.preferredMaxLayoutWidth = 540
        return label
    }
}

private final class StepNumberView: NSView {
    private let number: Int
    private let color: NSColor

    init(_ number: Int, _ color: NSColor) {
        self.number = number
        self.color = color
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) не використовується") }

    override var intrinsicContentSize: NSSize { NSSize(width: 24, height: 24) }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        NSBezierPath(ovalIn: bounds).fill()
        let text = NSAttributedString(string: "\(number)", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}
