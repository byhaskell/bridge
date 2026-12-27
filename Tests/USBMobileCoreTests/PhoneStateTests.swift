import Testing
@testable import USBMobileCore

private let samsung: UInt16 = 0x04E8

@Suite struct PhoneStateTests {
    @Test func noDevices() {
        #expect(detectLink([]) == .none)
    }

    @Test func samsungFileTransfer() {
        let phone = USBDeviceInfo(vendor: samsung, interfaces: [
            .init(id: 7, class: 0x06, subclass: 0x01, name: "MTP"),
            .init(class: 0x02, subclass: 0x02, name: "CDC Abstract Control Model (ACM)"),
            .init(class: 0x0A, subclass: 0x00, name: "CDC ACM Data"),
        ])
        #expect(detectLink([phone]) == .files(interfaceID: 7, allFiles: true))
    }

    @Test func samsungTethering() {
        let phone = USBDeviceInfo(vendor: samsung, interfaces: [
            .init(class: 0xE0, subclass: 0x01, name: "RNDIS Communications Control"),
            .init(class: 0x0A, subclass: 0x00, name: "RNDIS Ethernet Data"),
        ])
        #expect(detectLink([phone]) == .tethering)
    }

    @Test func samsungImageTransfer() {
        let phone = USBDeviceInfo(vendor: samsung, interfaces: [.init(id: 9, class: 0x06, subclass: 0x01)])
        #expect(detectLink([phone]) == .files(interfaceID: 9, allFiles: false))
    }

    @Test(arguments: [UInt8(0x06), 0x0D])
    func modernTethering(subclass: UInt8) {
        let phone = USBDeviceInfo(vendor: 0x18D1, interfaces: [.init(class: 0x02, subclass: subclass)])
        #expect(detectLink([phone]) == .tethering)
    }

    @Test func vendorSpecificMTP() {
        let phone = USBDeviceInfo(vendor: 0x1234, interfaces: [.init(id: 3, class: 0xFF, subclass: 0xFF, name: "MTP")])
        #expect(detectLink([phone]) == .files(interfaceID: 3, allFiles: true))
    }

    @Test func chargingOnly() {
        #expect(detectLink([USBDeviceInfo(vendor: samsung, interfaces: [])]) == .chargingOnly)
        let withDebugging = USBDeviceInfo(vendor: 0x2717, interfaces: [.init(class: 0xFF, subclass: 0x42)])
        #expect(detectLink([withDebugging]) == .chargingOnly)
    }

    @Test func ignoresOtherDevices() {
        let iPhone = USBDeviceInfo(vendor: 0x05AC, interfaces: [.init(class: 0x06, subclass: 0x01, name: "PTP")])
        let samsungSSD = USBDeviceInfo(vendor: samsung, interfaces: [.init(class: 0x08, subclass: 0x06)])
        let ethernet = USBDeviceInfo(vendor: 0x0BDA, interfaces: [.init(class: 0x02, subclass: 0x06)])
        let mouse = USBDeviceInfo(vendor: 0x046D, interfaces: [.init(class: 0x03, subclass: 0x01)])
        #expect(detectLink([iPhone, samsungSSD, ethernet, mouse]) == .none)
    }
}
