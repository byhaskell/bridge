import Foundation
import IOKit
import IOUSBHost

public final class USBTransport: MTPTransport {
    public let maxPacketSize: Int

    private static let writeTimeout: TimeInterval = 60

    private let interface: IOUSBHostInterface
    private let input: IOUSBHostPipe
    private let output: IOUSBHostPipe
    private let number: UInt16

    public init(interfaceID: UInt64) throws {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(interfaceID))
        guard service != 0 else { throw MTPError.connectionLost }
        defer { IOObjectRelease(service) }
        do {
            interface = try IOUSBHostInterface(
                __ioService: service, options: [], queue: nil, interestHandler: nil)
        } catch {
            throw Self.translate(error)
        }

        var bulkInput: IOUSBHostPipe?
        var bulkOutput: IOUSBHostPipe?
        var packetSize = 512
        let descriptor = interface.interfaceDescriptor
        number = UInt16(descriptor.pointee.bInterfaceNumber)
        do {
            var current: UnsafePointer<IOUSBDescriptorHeader>?
            while let endpoint = IOUSBGetNextEndpointDescriptor(interface.configurationDescriptor, descriptor, current) {
                current = UnsafeRawPointer(endpoint).assumingMemoryBound(to: IOUSBDescriptorHeader.self)
                guard endpoint.pointee.bmAttributes & 3 == 2 else { continue }
                let address = endpoint.pointee.bEndpointAddress
                let pipe = try interface.copyPipe(withAddress: Int(address))
                if address & 0x80 != 0 {
                    bulkInput = pipe
                } else {
                    bulkOutput = pipe
                    packetSize = Int(endpoint.pointee.wMaxPacketSize & 0x7FF)
                }
            }
        } catch {
            interface.destroy()
            throw Self.translate(error)
        }
        guard let bulkInput, let bulkOutput else {
            interface.destroy()
            throw MTPError.unsupported
        }
        input = bulkInput
        output = bulkOutput
        maxPacketSize = packetSize
    }

    public func write(_ data: Data) throws {
        var sent = 0
        do {
            try output.__sendIORequest(
                with: NSMutableData(data: data), bytesTransferred: &sent, completionTimeout: Self.writeTimeout)
        } catch {
            throw recover(output, error)
        }
        guard sent == data.count else { throw MTPError.connectionLost }
    }

    public func read(limit: Int, timeout: TimeInterval) throws -> Data {
        let buffer = NSMutableData(length: limit)!
        var received = 0
        do {
            try input.__sendIORequest(with: buffer, bytesTransferred: &received, completionTimeout: timeout)
        } catch {
            throw recover(input, error)
        }
        return Data(bytes: buffer.bytes, count: received)
    }

    public func cancelTransaction(_ transaction: UInt32) throws {
        var writer = MTPWriter()
        writer.put(UInt16(0x4001))
        writer.put(transaction)
        let request = IOUSBDeviceRequest(
            bmRequestType: 0x21, bRequest: 0x64, wValue: 0, wIndex: number, wLength: UInt16(writer.data.count))
        try interface.__send(
            request, data: NSMutableData(data: writer.data), bytesTransferred: nil, completionTimeout: 5)
    }

    public func close() {
        interface.destroy()
    }

    private func recover(_ pipe: IOUSBHostPipe, _ error: Error) -> MTPError {
        if Self.code(error) == Self.pipeStalled { try? pipe.clearStall() }
        return Self.translate(error)
    }

    private static let pipeStalled: UInt32 = 0xE000_5000

    private static func code(_ error: Error) -> UInt32 {
        UInt32(truncatingIfNeeded: (error as NSError).code)
    }

    private static func translate(_ error: Error) -> MTPError {
        switch IOReturn(bitPattern: code(error)) {
        case kIOReturnExclusiveAccess, kIOReturnBusy: return .busy
        case kIOReturnNoDevice, kIOReturnNotResponding, kIOReturnAborted, kIOReturnOffline, kIOReturnNotAttached,
            kIOReturnNotOpen:
            return .connectionLost
        case kIOReturnTimeout, IOReturn(bitPattern: 0xE000_4051): return .usb(String(localized: "the phone doesn’t respond"))
        default: return .usb(String(localized: "code 0x\(String(code(error), radix: 16))"))
        }
    }
}
