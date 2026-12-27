import Foundation
@testable import USBMobileCore

/// Телефон у пам'яті, що відповідає байтами MTP, як справжній.
final class FakePhone: MTPTransport {
    struct Node {
        var name: String
        var parent: UInt32
        var isFolder: Bool
        var data = Data()
        var reportedSize: UInt64?
    }

    static let storage: UInt32 = 0x10001
    static let allOperations: [UInt16] = [
        0x1001, 0x1002, 0x1003, 0x1004, 0x1005, 0x1007, 0x1008, 0x1009, 0x100B, 0x100C, 0x100D, 0x9803, 0x9804, 0x95C1,
    ]

    let maxPacketSize = 512
    var nodes: [UInt32: Node] = [:]
    var operations = FakePhone.allOperations
    var storageAvailable = true
    var refusals: [UInt16: UInt16] = [:]
    var unplugAfterReads: Int?
    var unplugAfterWrites: Int?
    private(set) var cancelCount = 0
    private(set) var isWedged = false
    private(set) var isClosed = false

    private var nextHandle: UInt32 = 1
    private var outgoing: [Data] = []
    private var pending: (code: UInt16, transaction: UInt32, parameters: [UInt32])?
    private var incoming = Data()
    private var expected: Int?
    private var uploadTarget: UInt32?

    @discardableResult
    func add(_ name: String, in parent: UInt32 = 0, folder: Bool = false, data: Data = Data()) -> UInt32 {
        defer { nextHandle += 1 }
        nodes[nextHandle] = Node(name: name, parent: parent, isFolder: folder, data: data)
        return nextHandle
    }

    func names(in parent: UInt32 = 0) -> [String] {
        nodes.values.filter { $0.parent == parent }.map(\.name).sorted()
    }

    /// Запізніла відповідь, яку телефон надсилає вже після скасування.
    func leaveLateReply(transaction: UInt32) { reply(0x201F, MTPHeader(length: 0, type: .command, code: 0, transaction: transaction)) }

    func leaveStaleData(_ data: Data) { outgoing.append(data) }

    // MARK: MTPTransport

    func write(_ data: Data) throws {
        if let left = unplugAfterWrites {
            if left == 0 { throw MTPError.connectionLost }
            unplugAfterWrites = left - 1
        }
        guard pending != nil else { return try command(data) }
        incoming.append(data)
        if expected == nil {
            let length = try MTPHeader(incoming).length
            expected = length == .max ? Int.max : Int(length)
        }
        guard let expected else { return }
        let finished = expected % maxPacketSize == 0 ? data.isEmpty : incoming.count == expected
        if finished { receiveData() }
    }

    func read(limit: Int, timeout: TimeInterval) throws -> Data {
        if let left = unplugAfterReads {
            if left == 0 { throw MTPError.connectionLost }
            unplugAfterReads = left - 1
        }
        guard let first = outgoing.first else { throw MTPError.usb("timeout") }
        if first.count <= limit {
            outgoing.removeFirst()
        } else {
            outgoing[0] = Data(first.dropFirst(limit))
        }
        let result = Data(first.prefix(limit))
        if first.count == limit, limit % maxPacketSize == 0 { outgoing.insert(Data(), at: 0) }
        return result
    }

    func cancelTransaction(_ transaction: UInt32) throws {
        cancelCount += 1
        // Android губить наступну команду, якщо скасувати до першого блоку даних.
        let wasWaitingForData = pending != nil && incoming.isEmpty
        outgoing = []
        pending = nil
        incoming = Data()
        expected = nil
        if wasWaitingForData { isWedged = true }
    }

    func close() { isClosed = true }

    // MARK: Відповіді

    private func command(_ data: Data) throws {
        let header = try MTPHeader(data)
        var reader = MTPReader(data.dropFirst(12))
        let p: [UInt32] = try (0..<(data.count - 12) / 4).map { _ in try reader.get() }
        if let code = refusals[header.code] { return reply(code, header) }

        switch header.code {
        case 0x1001:
            var w = MTPWriter()
            w.put(UInt16(100)); w.put(UInt32(6)); w.put(UInt16(100)); w.put("android.com: 1.0;"); w.put(UInt16(0))
            w.put(UInt32(operations.count)); operations.forEach { w.put($0) }
            for _ in 0..<4 { w.put(UInt32(0)) }
            w.put("samsung"); w.put("SM-A077F"); w.put("1"); w.put("2")
            send(w.data, header)
        case 0x1004:
            var w = MTPWriter()
            w.put(UInt32(storageAvailable ? 1 : 0))
            if storageAvailable { w.put(Self.storage) }
            send(w.data, header)
        case 0x1005:
            var w = MTPWriter()
            w.put(UInt16(3)); w.put(UInt16(2)); w.put(UInt16(0))
            w.put(UInt64(113_700_000_000)); w.put(UInt64(91_900_000_000)); w.put(UInt32(0))
            w.put("Внутрішнє сховище"); w.put("")
            send(w.data, header)
        case 0x1007:
            let parent = p[2] == MTPSession.rootFolder ? 0 : p[2]
            let handles = nodes.filter { $0.value.parent == parent }.keys.sorted()
            var w = MTPWriter()
            w.put(UInt32(handles.count)); handles.forEach { w.put($0) }
            send(w.data, header)
        case 0x1008:
            guard let node = nodes[p[0]] else { return reply(0x2009, header) }
            var w = MTPWriter()
            w.put(Self.storage); w.put(UInt16(node.isFolder ? 0x3001 : 0x3000)); w.put(UInt16(0))
            w.put(UInt32(clamping: node.reportedSize ?? UInt64(node.data.count)))
            w.put(UInt16(0)); for _ in 0..<6 { w.put(UInt32(0)) }
            w.put(node.parent); w.put(UInt16(0)); w.put(UInt32(0)); w.put(UInt32(0))
            w.put(node.name); w.put(""); w.put("20261220T101500"); w.put("")
            send(w.data, header)
        case 0x9803:
            guard let node = nodes[p[0]] else { return reply(0x2009, header) }
            var w = MTPWriter()
            w.put(node.reportedSize ?? UInt64(node.data.count))
            send(w.data, header)
        case 0x1009:
            send(nodes[p[0]]!.data, header)
        case 0x95C1:
            let offset = Int(UInt64(p[1]) | UInt64(p[2]) << 32)
            send(Data(nodes[p[0]]!.data.dropFirst(offset).prefix(Int(p[3]))), header)
        case 0x100B:
            guard nodes[p[0]] != nil else { return reply(0x2009, header) }
            remove(p[0])
            reply(0x2001, header)
        case 0x100C, 0x100D, 0x9804:
            pending = (header.code, header.transaction, p)
        default:
            reply(0x2001, header)
        }
    }

    private func receiveData() {
        guard let (code, transaction, p) = pending else { return }
        let payload = Data(incoming.dropFirst(12))
        pending = nil
        incoming = Data()
        expected = nil
        let header = MTPHeader(length: 0, type: .command, code: code, transaction: transaction)
        var reader = MTPReader(payload)
        switch code {
        case 0x100C:
            try! reader.skip(4)
            let format: UInt16 = try! reader.get()
            try! reader.skip(46)
            let name = try! reader.string()
            let parent = p[1] == MTPSession.rootFolder ? 0 : p[1]
            guard !nodes.values.contains(where: { $0.parent == parent && $0.name.lowercased() == name.lowercased() })
            else { return reply(0x2002, header) }
            let handle = add(name, in: parent, folder: format == 0x3001)
            uploadTarget = handle
            reply(0x2001, header, [p[0], p[1], handle])
        case 0x100D:
            nodes[uploadTarget!]?.data = payload
            reply(0x2001, header)
        default:
            nodes[p[0]]?.name = try! reader.string()
            reply(0x2001, header)
        }
    }

    private func remove(_ handle: UInt32) {
        nodes.filter { $0.value.parent == handle }.keys.forEach(remove)
        nodes[handle] = nil
    }

    private func send(_ payload: Data, _ header: MTPHeader) {
        let length = UInt32(payload.count + 12)
        outgoing.append(
            MTPHeader(length: length, type: .data, code: header.code, transaction: header.transaction).encoded + payload)
        reply(0x2001, header)
    }

    private func reply(_ code: UInt16, _ header: MTPHeader, _ parameters: [UInt32] = []) {
        var w = MTPWriter()
        parameters.forEach { w.put($0) }
        let length = UInt32(12 + parameters.count * 4)
        outgoing.append(
            MTPHeader(length: length, type: .response, code: code, transaction: header.transaction).encoded + w.data)
    }
}
