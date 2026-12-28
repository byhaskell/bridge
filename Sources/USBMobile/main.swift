import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let phone = PhoneController()
    private lazy var browser = BrowserWindowController(phone: phone)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        browser.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        phone.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if browser.isTransferring {
            guard Dialogs.confirmQuit() else {
                browser.showWindow(nil)
                return .terminateCancel
            }
            browser.cancelTransfer()
        }
        let quit = { NSApp.reply(toApplicationShouldTerminate: true) }
        phone.disconnect(completion: quit)
        // Телефон, що не відповідає, не повинен затримувати вихід.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: quit)
        return .terminateLater
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let language = NSMenuItem(title: String(localized: "Language"), action: nil, keyEquivalent: "")
        language.submenu = LanguageMenu()
        add(to: menu, "Bridge", [
            language,
            .separator(),
            NSMenuItem(title: String(localized: "Quit Bridge"), action: #selector(NSApplication.terminate), keyEquivalent: "q")
        ])
        let delete = item(String(localized: "Delete"), #selector(BrowserWindowController.deleteSelected), "\u{8}")
        let up = item(String(localized: "Back"), #selector(BrowserWindowController.goBack), "\u{F700}")
        add(to: menu, String(localized: "File"), [
            item(String(localized: "Copy to Mac…"), #selector(BrowserWindowController.download), "s"),
            item(String(localized: "Copy to phone…"), #selector(BrowserWindowController.upload), "o"),
            item(String(localized: "New folder"), #selector(BrowserWindowController.createFolder), "n"),
            item(String(localized: "Rename"), #selector(BrowserWindowController.renameSelected), "e"),
            delete,
            .separator(),
            up,
            item(String(localized: "Refresh"), #selector(BrowserWindowController.refresh), "r"),
        ])
        add(to: menu, String(localized: "Edit"), [
            NSMenuItem(title: String(localized: "Cut"), action: #selector(NSText.cut), keyEquivalent: "x"),
            NSMenuItem(title: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: String(localized: "Paste"), action: #selector(NSText.paste), keyEquivalent: "v"),
            NSMenuItem(title: String(localized: "Select All"), action: #selector(NSText.selectAll), keyEquivalent: "a"),
        ])
        return menu
    }

    private func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = browser
        return item
    }

    private func add(to menu: NSMenu, _ title: String, _ items: [NSMenuItem]) {
        let submenu = NSMenu(title: title)
        items.forEach(submenu.addItem)
        let holder = NSMenuItem()
        holder.submenu = submenu
        menu.addItem(holder)
    }
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.run()
