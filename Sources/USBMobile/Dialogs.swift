import AppKit
import USBMobileCore

enum Dialogs {
    static func show(_ title: String, _ text: String) {
        let alert = NSAlert()
        // Вихід під час діалогу заблокував би головну чергу назавжди.
        alert.window.preventsApplicationTerminationWhenModal = true
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    static func show(_ failures: [TransferFailure]) {
        guard !failures.isEmpty else { return }
        let shown = failures.prefix(10).map { "• \($0.name): \($0.reason)" }
        let rest = failures.count > shown.count ? [String(localized: "…and \(failures.count - shown.count) more")] : []
        show(String(localized: "Not copied: \(failures.count)"), (shown + rest).joined(separator: "\n"))
    }

    static func askName(_ title: String, initial: String, button: String) -> String? {
        let field = NSTextField(string: initial)
        field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        let alert = NSAlert()
        alert.messageText = title
        alert.accessoryView = field
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != initial else { return nil }
        guard !name.contains("/"), name != ".", name != ".." else {
            show(String(localized: "This name can’t be used"), String(localized: "A name can’t contain “/” or be “.” or “..”."))
            return nil
        }
        return name
    }

    static func confirmDelete(_ objects: [MTPObject]) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = objects.count == 1
            ? String(localized: "Delete “\(objects[0].name)”?") : String(localized: "Delete the selected items (\(objects.count))?")
        let folders = objects.contains(where: \.isFolder) ? String(localized: "Folders are deleted with everything in them. ") : ""
        alert.informativeText = folders + String(localized: "The phone has no Trash, so the files can’t be restored.")
        alert.addButton(withTitle: String(localized: "Delete")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        // Enter не повинен видаляти.
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func confirmQuit() -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Copying is still in progress")
        alert.informativeText = String(localized: "If you quit now, it will be cancelled.")
        alert.addButton(withTitle: String(localized: "Continue Copying"))
        alert.addButton(withTitle: String(localized: "Cancel and Quit"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    static func resolveConflict(_ name: String) -> (answer: ConflictAnswer, forAll: Bool) {
        let alert = NSAlert()
        alert.messageText = String(localized: "“\(name)” already exists")
        alert.informativeText = String(localized: "Replace the existing file with the new one?")
        alert.addButton(withTitle: String(localized: "Skip"))
        alert.addButton(withTitle: String(localized: "Replace")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = String(localized: "Apply to all")
        let response = alert.runModal()
        let forAll = alert.suppressionButton?.state == .on
        switch response {
        case .alertFirstButtonReturn: return (.skip, forAll)
        case .alertSecondButtonReturn: return (.replace, forAll)
        default: return (.cancel, forAll)
        }
    }
}
