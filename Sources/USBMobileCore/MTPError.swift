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
        case .malformedReply: return String(localized: "The phone sent an unexpected reply.")
        case .connectionLost: return String(localized: "The connection to the phone was lost.")
        case .busy: return String(localized: "The phone is used by another app.")
        case .usb(let text): return String(localized: "USB error: \(text)")
        case .cancelled: return String(localized: "Cancelled.")
        case .sizeMismatch: return String(localized: "The copied file’s size doesn’t match the original.")
        case .unsafeName(let name): return String(localized: "This name isn’t allowed: “\(name)”.")
        case .typeConflict(let name): return String(localized: "“\(name)”: a file and a folder have the same name.")
        case .unsupported: return String(localized: "The phone doesn’t support this action.")
        case .leftUnderTemporaryName(let name): return String(localized: "The new file was written but is still named “\(name)”.")
        }
    }

    private static func reason(_ code: UInt16) -> String {
        switch code {
        case 0x2002:
            return String(localized: "The phone couldn’t do this. Some actions are blocked in photo transfer mode: choose “File transfer” on the phone.")
        case 0x2005: return String(localized: "The phone doesn’t support this action.")
        case 0x2009: return String(localized: "The file is no longer on the phone. Refresh the list.")
        case 0x200C: return String(localized: "The phone doesn’t have enough space.")
        case 0x200D: return String(localized: "The file is write-protected.")
        case 0x200E: return String(localized: "The storage is read-only.")
        case 0x200F: return String(localized: "The phone didn’t allow this action.")
        case 0x2012: return String(localized: "Only part of the contents was deleted.")
        case 0x2013: return String(localized: "The storage is unavailable. Unlock the phone.")
        case 0x2019: return String(localized: "The phone is busy. Try again.")
        default: return String(localized: "The phone refused this action (code 0x\(String(code, radix: 16))).")
        }
    }
}
