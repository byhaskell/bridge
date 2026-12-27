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
        let rest = failures.count > shown.count ? ["…і ще \(failures.count - shown.count)"] : []
        show("Не скопійовано: \(failures.count)", (shown + rest).joined(separator: "\n"))
    }

    static func askName(_ title: String, initial: String, button: String) -> String? {
        let field = NSTextField(string: initial)
        field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        let alert = NSAlert()
        alert.messageText = title
        alert.accessoryView = field
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Скасувати")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != initial else { return nil }
        guard !name.contains("/"), name != ".", name != ".." else {
            show("Така назва неможлива", "Назва не може містити «/» або складатися з крапок.")
            return nil
        }
        return name
    }

    static func confirmDelete(_ objects: [MTPObject]) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = objects.count == 1
            ? "Видалити «\(objects[0].name)»?" : "Видалити вибране (\(objects.count))?"
        let folders = objects.contains(where: \.isFolder) ? "Папки буде видалено разом з усім вмістом. " : ""
        alert.informativeText = folders + "На телефоні немає кошика, відновити файли не вийде."
        alert.addButton(withTitle: "Видалити").hasDestructiveAction = true
        alert.addButton(withTitle: "Скасувати")
        // Enter не повинен видаляти.
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func confirmQuit() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Копіювання ще триває"
        alert.informativeText = "Якщо вийти зараз, його буде скасовано."
        alert.addButton(withTitle: "Продовжити копіювання")
        alert.addButton(withTitle: "Скасувати й вийти")
        return alert.runModal() == .alertSecondButtonReturn
    }

    static func resolveConflict(_ name: String) -> (answer: ConflictAnswer, forAll: Bool) {
        let alert = NSAlert()
        alert.messageText = "«\(name)» вже існує"
        alert.informativeText = "Замінити наявний файл новим?"
        alert.addButton(withTitle: "Пропустити")
        alert.addButton(withTitle: "Замінити").hasDestructiveAction = true
        alert.addButton(withTitle: "Скасувати")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Для всіх"
        let response = alert.runModal()
        let forAll = alert.suppressionButton?.state == .on
        switch response {
        case .alertFirstButtonReturn: return (.skip, forAll)
        case .alertSecondButtonReturn: return (.replace, forAll)
        default: return (.cancel, forAll)
        }
    }
}
