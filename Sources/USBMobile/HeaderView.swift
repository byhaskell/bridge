import AppKit

/// Шапка вікна: колір, напис і міст разом показують стан підключення.
final class HeaderView: NSView {
    let bridge = BridgeView()

    private let title = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private var color = Theme.granite

    init() {
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: 22, weight: .semibold, width: .expanded)
        title.textColor = .white
        title.maximumNumberOfLines = 3
        title.isSelectable = false
        detail.font = .systemFont(ofSize: 13)
        detail.textColor = NSColor.white.withAlphaComponent(0.85)
        detail.lineBreakMode = .byTruncatingTail
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let text = NSStackView(views: [title, detail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 6
        for view in [text, bridge] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 168),
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            text.trailingAnchor.constraint(lessThanOrEqualTo: bridge.leadingAnchor, constant: -24),
            text.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -26),
            bridge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
            bridge.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) не використовується") }

    override var mouseDownCanMoveWindow: Bool { true }

    func show(title: String, detail: String, color: NSColor) {
        self.title.stringValue = title
        self.detail.stringValue = detail
        self.detail.isHidden = detail.isEmpty
        self.color = color
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        bounds.fill()
    }
}
