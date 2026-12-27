import AppKit
import USBMobileCore

struct Hint {
    var title: String
    var color: NSColor
    var reason = ""
    var steps: [String] = []
    var canRetry = false
}

extension PhoneState {
    var hint: Hint {
        switch self {
        case .disconnected:
            return Hint(
                title: "Телефон не під'єднано", color: Theme.granite,
                steps: [
                    "Під'єднайте телефон кабелем прямо до Mac, без адаптера.",
                    "Розблокуйте екран телефона.",
                    "Якщо Mac запитає про підключення аксесуара, дозвольте.",
                    "Якщо нічого не змінилося, візьміть інший кабель: деякі лише заряджають.",
                ])
        case .tethering:
            return Hint(
                title: "Під'єднано як USB-модем, файли недоступні", color: Theme.amber, steps: Self.switchModeSteps)
        case .chargingOnly:
            return Hint(
                title: "Телефон лише заряджається, файли недоступні", color: Theme.amber, steps: Self.switchModeSteps)
        case .connecting:
            return Hint(title: "З'єднуюся з телефоном…", color: Theme.granite)
        case .noAccess:
            return Hint(
                title: "Телефон під'єднано, але доступ до файлів не відкрито", color: Theme.amber,
                steps: [
                    "Розблокуйте екран телефона.",
                    "Якщо з'явився запит на доступ до даних, натисніть «Дозволити».",
                    "Якщо запиту немає, опустіть шторку, натисніть сповіщення про USB "
                        + "і виберіть «Передавання файлів» або «Передавання файлів/Android Auto».",
                ])
        case .photosOnly:
            return Hint(title: "Під'єднано в режимі передавання зображень", color: Theme.amber)
        case .busy:
            return Hint(
                title: "Телефон зайнятий іншою програмою", color: Theme.amber,
                steps: [
                    "Закрийте «Фото», «Знімання зображень» та інші програми для роботи з телефоном.",
                    "Від'єднайте кабель і під'єднайте знову.",
                    "Якщо не допомогло, натисніть «Спробувати ще раз».",
                ], canRetry: true)
        case .failed(let reason):
            return Hint(
                title: "Не вдалося зв'язатися з телефоном", color: Theme.brick, reason: reason,
                steps: ["Від'єднайте кабель, розблокуйте телефон і під'єднайте знову."], canRetry: true)
        case .ready:
            return Hint(title: "Під'єднано", color: Theme.river)
        }
    }

    private static let switchModeSteps = [
        "Розблокуйте телефон і опустіть шторку сповіщень.",
        "Натисніть сповіщення про USB. Якщо воно згорнуте, натисніть двічі.",
        "У розділі «Призначення USB» виберіть «Передавання файлів» або «Передавання файлів/Android Auto».",
        "Якщо з'явиться запит на доступ до даних, натисніть «Дозволити».",
    ]
}
