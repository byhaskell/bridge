import AppKit

/// Мови в правому верхньому куті вікна, поточна підсвічена.
final class LanguageFlags: NSTitlebarAccessoryViewController {
    private static let languages = [("🇬🇧", "English", "en"), ("🇺🇦", "Українська", "uk")]

    init() {
        super.init(nibName: nil, bundle: nil)
        layoutAttribute = .trailing
        let flags = NSStackView(views: Self.languages.indices.map(button))
        flags.spacing = 4
        flags.edgeInsets = NSEdgeInsets(top: 6, left: 0, bottom: 0, right: 14)
        flags.frame.size = flags.fittingSize
        view = flags
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) не використовується") }

    private func button(_ index: Int) -> NSButton {
        let (flag, name, language) = Self.languages[index]
        let button = NSButton(title: flag, target: self, action: #selector(choose))
        let isCurrent = language == LanguageMenu.current
        button.tag = index
        button.isBordered = false
        button.font = .systemFont(ofSize: 17)
        button.toolTip = name
        button.setAccessibilityLabel(name)
        button.alphaValue = isCurrent ? 1 : 0.6
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        button.layer?.backgroundColor = NSColor.white.withAlphaComponent(isCurrent ? 0.25 : 0).cgColor
        button.widthAnchor.constraint(equalToConstant: 32).isActive = true
        button.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return button
    }

    @objc private func choose(_ button: NSButton) { LanguageMenu.choose(Self.languages[button.tag].2) }
}
