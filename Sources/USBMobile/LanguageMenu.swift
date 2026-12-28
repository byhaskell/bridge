import AppKit

final class LanguageMenu: NSMenu, NSMenuItemValidation {
    // Цей самий ключ змінюють «Системні параметри → Мова та регіон → Програми».
    private static let key = "AppleLanguages"

    init() {
        super.init(title: String(localized: "Language"))
        add(String(localized: "Same as macOS"), nil)
        addItem(.separator())
        add("English", "en")
        add("Українська", "uk")
    }

    required init(coder: NSCoder) { fatalError("init(coder:) не використовується") }

    /// `UserDefaults` повернув би й мови системи, а тут потрібен лише вибір для Bridge.
    static var chosen: String? {
        let languages = CFPreferencesCopyValue(
            key as CFString, kCFPreferencesCurrentApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return (languages as? [String])?.first.map { String($0.prefix(2)) }
    }

    static var current: String { Bundle.main.preferredLocalizations[0] }

    static func choose(_ language: String?) {
        UserDefaults.standard.set(language.map { [$0] }, forKey: key)
        let next = Bundle.preferredLocalizations(
            from: ["en", "uk"], forPreferences: UserDefaults.standard.stringArray(forKey: key))
        guard next.first != current else { return }
        Dialogs.show(
            String(localized: "The language will change after a restart"),
            String(localized: "Quit Bridge and open it again."))
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.state = item.representedObject as? String == Self.chosen ? .on : .off
        return true
    }

    private func add(_ title: String, _ language: String?) {
        let item = NSMenuItem(title: title, action: #selector(chooseItem), keyEquivalent: "")
        item.target = self
        item.representedObject = language
        addItem(item)
    }

    @objc private func chooseItem(_ item: NSMenuItem) { Self.choose(item.representedObject as? String) }
}
