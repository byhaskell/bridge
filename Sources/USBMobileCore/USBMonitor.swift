import Foundation
import IOKit

/// Повідомляє про під'єднання й від'єднання USB-пристроїв. Працює на головному потоці.
public final class USBMonitor {
    public var onChange: (([USBDeviceInfo]) -> Void)?

    private let port = IONotificationPortCreate(kIOMainPortDefault)
    private var iterators: [io_iterator_t] = []
    private var pending: DispatchWorkItem?

    public init() {
        IONotificationPortSetDispatchQueue(port, .main)
    }

    public func start() {
        for name in ["IOUSBHostDevice", "IOUSBHostInterface"] {
            for event in [kIOFirstMatchNotification, kIOTerminatedNotification] { watch(name, event) }
        }
        onChange?(Self.devices())
    }

    private func watch(_ className: String, _ event: String) {
        var iterator: io_iterator_t = 0
        let callback: IOServiceMatchingCallback = { context, iterator in
            USBMonitor.drain(iterator)
            Unmanaged<USBMonitor>.fromOpaque(context!).takeUnretainedValue().scheduleUpdate()
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard
            IOServiceAddMatchingNotification(
                port, event, IOServiceMatching(className), callback, context, &iterator) == KERN_SUCCESS
        else { return }
        // Сповіщення почнуть надходити лише після вичитування ітератора.
        Self.drain(iterator)
        iterators.append(iterator)
    }

    /// Інтерфейси з'являються трохи пізніше за сам пристрій, тому події об'єднуються.
    private func scheduleUpdate() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange?(Self.devices()) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }

    public static func devices() -> [USBDeviceInfo] {
        var devices = services("IOUSBHostDevice") { service in
            USBDeviceInfo(
                id: entryID(service), vendor: UInt16(number(service, "idVendor")),
                product: text(service, "USB Product Name"), interfaces: [])
        }
        let interfaces = services("IOUSBHostInterface") { service in
            var parent: io_registry_entry_t = 0
            IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent)
            defer { IOObjectRelease(parent) }
            let info = USBInterfaceInfo(
                id: entryID(service), class: UInt8(number(service, "bInterfaceClass")),
                subclass: UInt8(number(service, "bInterfaceSubClass")), name: text(service, "kUSBString"))
            return (device: entryID(parent), info: info)
        }
        for index in devices.indices {
            devices[index].interfaces = interfaces.filter { $0.device == devices[index].id }.map(\.info)
        }
        return devices
    }

    private static func services<T>(_ className: String, _ transform: (io_service_t) -> T) -> [T] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [T] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            result.append(transform(service))
            IOObjectRelease(service)
        }
        return result
    }

    private static func entryID(_ service: io_registry_entry_t) -> UInt64 {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(service, &id)
        return id
    }

    private static func property(_ service: io_service_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func number(_ service: io_service_t, _ key: String) -> Int {
        (property(service, key) as? NSNumber)?.intValue ?? 0
    }

    private static func text(_ service: io_service_t, _ key: String) -> String {
        property(service, key) as? String ?? ""
    }
}
