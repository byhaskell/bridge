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
                title: String(localized: "Phone isn’t connected"), color: Theme.granite,
                steps: [
                    String(localized: "Connect the phone straight to the Mac with a cable, without an adapter."),
                    String(localized: "Unlock the phone’s screen."),
                    String(localized: "If the Mac asks to allow an accessory to connect, allow it."),
                    String(localized: "If nothing changes, try another cable: some only charge."),
                ])
        case .tethering:
            return Hint(
                title: String(localized: "Connected as a USB modem, files unavailable"), color: Theme.amber, steps: Self.switchModeSteps)
        case .chargingOnly:
            return Hint(
                title: String(localized: "The phone only charges, files unavailable"), color: Theme.amber, steps: Self.switchModeSteps)
        case .connecting:
            return Hint(title: String(localized: "Connecting to the phone…"), color: Theme.granite)
        case .noAccess:
            return Hint(
                title: String(localized: "The phone is connected but hasn’t allowed access to files"), color: Theme.amber,
                steps: [
                    String(localized: "Unlock the phone’s screen."),
                    String(localized: "If the phone asks about access to its data, tap “Allow”."),
                    String(localized: "If it doesn’t ask, swipe down from the top, tap the USB notification and choose “File transfer” or “File transfer / Android Auto”."),
                ])
        case .photosOnly:
            return Hint(title: String(localized: "Connected in photo transfer mode"), color: Theme.amber)
        case .busy:
            return Hint(
                title: String(localized: "The phone is used by another app"), color: Theme.amber,
                steps: [
                    String(localized: "Quit Photos, Image Capture and other apps that work with the phone."),
                    String(localized: "Unplug the cable and plug it in again."),
                    String(localized: "If that doesn’t help, click “Try again”."),
                ], canRetry: true)
        case .failed(let reason):
            return Hint(
                title: String(localized: "Couldn’t connect to the phone"), color: Theme.brick, reason: reason,
                steps: [String(localized: "Unplug the cable, unlock the phone and plug it in again.")], canRetry: true)
        case .ready:
            return Hint(title: String(localized: "Connected"), color: Theme.river)
        }
    }

    private static let switchModeSteps = [
        String(localized: "Unlock the phone and swipe down from the top to see notifications."),
        String(localized: "Tap the USB notification. If it’s collapsed, tap it twice."),
        String(localized: "Under “Use USB for”, choose “File transfer” or “File transfer / Android Auto”."),
        String(localized: "If the phone asks about access to its data, tap “Allow”."),
    ]
}
