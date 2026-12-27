import Foundation

public struct USBInterfaceInfo: Equatable {
    public var id: UInt64
    public var deviceClass: UInt8
    public var subclass: UInt8
    public var name: String

    public init(id: UInt64 = 0, class deviceClass: UInt8, subclass: UInt8, name: String = "") {
        self.id = id
        self.deviceClass = deviceClass
        self.subclass = subclass
        self.name = name
    }
}

public struct USBDeviceInfo: Equatable {
    public var id: UInt64
    public var vendor: UInt16
    public var product: String
    public var interfaces: [USBInterfaceInfo]

    public init(id: UInt64 = 0, vendor: UInt16, product: String = "", interfaces: [USBInterfaceInfo]) {
        self.id = id
        self.vendor = vendor
        self.product = product
        self.interfaces = interfaces
    }
}

/// Що видно на рівні USB, ще без розмови з телефоном.
public enum PhoneLink: Equatable {
    case none
    case tethering
    case chargingOnly
    case files(interfaceID: UInt64, allFiles: Bool)
}

public enum PhoneState: Equatable {
    case disconnected
    case tethering
    case chargingOnly
    case connecting
    case noAccess
    case photosOnly
    case busy
    case failed(String)
    case ready

    public var showsFiles: Bool { self == .ready || self == .photosOnly }
}

private let appleVendor: UInt16 = 0x05AC

private let phoneVendors: Set<UInt16> = [
    0x04E8,  // Samsung
    0x18D1,  // Google
    0x2717,  // Xiaomi
    0x12D1,  // Huawei
    0x339B,  // Honor
    0x22B8,  // Motorola
    0x2A70,  // OnePlus
    0x22D9,  // Oppo, Realme
    0x2D95,  // Vivo
    0x0FCE,  // Sony
    0x1004,  // LG
    0x0421,  // Nokia
    0x2E04,  // HMD
]

public func detectLink(_ devices: [USBDeviceInfo]) -> PhoneLink {
    // iPhone має такий самий клас інтерфейсу, але працює за іншим протоколом.
    let candidates = devices.filter { $0.vendor != appleVendor }
    let fileInterfaces = candidates.flatMap(\.interfaces).filter(\.isFileInterface)
    if let interface = fileInterfaces.first(where: \.isNamedMTP) ?? fileInterfaces.first {
        return .files(interfaceID: interface.id, allFiles: interface.isNamedMTP)
    }
    let phones = candidates.filter { phoneVendors.contains($0.vendor) }
    if phones.contains(where: { $0.interfaces.contains(where: \.isNetwork) }) { return .tethering }
    // Той самий виробник робить SSD, принтери й монітори: у них є інтерфейси інших класів.
    if phones.contains(where: { $0.interfaces.allSatisfy(\.isServiceOnly) }) { return .chargingOnly }
    return .none
}

private extension USBInterfaceInfo {
    var isNamedMTP: Bool { name.localizedCaseInsensitiveContains("MTP") }
    var isFileInterface: Bool { (deviceClass == 0x06 && subclass == 0x01) || isNamedMTP }
    var isNetwork: Bool {
        (deviceClass == 0xE0 && subclass == 0x01) || (deviceClass == 0x02 && [0x06, 0x0D].contains(subclass))
    }
    var isServiceOnly: Bool { [0x02, 0x0A, 0xFF].contains(deviceClass) }
}
