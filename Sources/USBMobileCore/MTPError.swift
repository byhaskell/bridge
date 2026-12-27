import Foundation

public enum MTPError: LocalizedError, Equatable {
    case refused(UInt16)
    case malformedReply
    case connectionLost
    case busy
    case usb(String)
    case cancelled
    case sizeMismatch
    case unsafeName(String)
    case typeConflict(String)
    case unsupported
    case leftUnderTemporaryName(String)

    /// Після такої помилки продовжувати з рештою файлів немає сенсу.
    public var endsSession: Bool {
        switch self {
        case .connectionLost, .busy, .usb, .malformedReply: return true
        default: return false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .refused(let code): return Self.reason(code)
        case .malformedReply: return "Телефон надіслав незрозумілу відповідь."
        case .connectionLost: return "Зв'язок з телефоном перервано."
        case .busy: return "Телефон зайнятий іншою програмою."
        case .usb(let text): return "Помилка USB: \(text)"
        case .cancelled: return "Скасовано."
        case .sizeMismatch: return "Розмір скопійованого файлу не збігається з оригіналом."
        case .unsafeName(let name): return "Неприпустима назва: «\(name)»."
        case .typeConflict(let name): return "«\(name)»: файл і папка мають однакову назву."
        case .unsupported: return "Телефон не підтримує цю дію."
        case .leftUnderTemporaryName(let name): return "Новий файл записано, але він лишився під назвою «\(name)»."
        }
    }

    private static func reason(_ code: UInt16) -> String {
        switch code {
        case 0x2002:
            return "Телефон не зміг виконати дію. У режимі передавання зображень частина дій заборонена: "
                + "виберіть на телефоні «Передавання файлів»."
        case 0x2005: return "Телефон не підтримує цю дію."
        case 0x2009: return "Файлу вже немає на телефоні. Оновіть список."
        case 0x200C: return "На телефоні не вистачає місця."
        case 0x200D: return "Файл захищено від змін."
        case 0x200E: return "Сховище доступне лише для читання."
        case 0x200F: return "Телефон не дозволив цю дію."
        case 0x2012: return "Видалено лише частину вмісту."
        case 0x2013: return "Сховище недоступне. Розблокуйте телефон."
        case 0x2019: return "Телефон зайнятий. Спробуйте ще раз."
        default: return "Телефон відхилив дію (код 0x\(String(code, radix: 16)))."
        }
    }
}
