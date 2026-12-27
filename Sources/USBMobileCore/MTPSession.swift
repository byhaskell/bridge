import Foundation

public protocol MTPTransport: AnyObject {
    var maxPacketSize: Int { get }
    func write(_ data: Data) throws
    /// Одне читання з USB, до короткого пакета або `limit` байтів. Порожній результат означає нульовий пакет.
    func read(limit: Int, timeout: TimeInterval) throws -> Data
    func cancelTransaction(_ transaction: UInt32) throws
    func close()
}

public final class MTPSession {
    public static let rootFolder: UInt32 = 0xFFFF_FFFF

    static let chunkSize = 1 << 20

    private static func replyTimeout(_ code: UInt16) -> TimeInterval {
        switch MTPOperation(rawValue: code) {
        case .getDeviceInfo, .closeSession: return 5
        // Папку з тисячами файлів телефон видаляє довго й відповідає лише наприкінці.
        case .deleteObject: return 3600
        default: return 60
        }
    }

    private let transport: MTPTransport
    private var transaction: UInt32 = 0
    public private(set) var info: MTPDeviceInfo

    public init(transport: MTPTransport) throws {
        self.transport = transport
        do {
            info = try Self.readInfo(transport)
        } catch {
            // Після аварійного завершення іншої програми в каналі лишаються чужі дані.
            Self.drain(transport)
            info = try Self.readInfo(transport)
        }
        do {
            try run(.openSession, [1])
        } catch MTPError.refused(MTPResponse.sessionAlreadyOpen) {}
    }

    public func close() {
        _ = try? run(.closeSession)
        transport.close()
    }

    public func supports(_ operation: MTPOperation) -> Bool {
        info.operations.contains(operation.rawValue)
    }

    // MARK: Перегляд

    public func storages() throws -> [MTPStorage] {
        var reader = MTPReader(try fetch(.getStorageIDs))
        let ids: [UInt32] = try reader.array()
        return try ids.map { try MTPStorage(id: $0, try fetch(.getStorageInfo, [$0])) }
    }

    public func list(storage: UInt32, parent: UInt32) throws -> [MTPObject] {
        var reader = MTPReader(try fetch(.getObjectHandles, [storage, 0, parent]))
        let handles: [UInt32] = try reader.array()
        return try handles.compactMap { handle in
            do {
                return try object(handle)
            } catch MTPError.refused(MTPResponse.invalidHandle) {
                return nil
            }
        }
    }

    func object(_ handle: UInt32) throws -> MTPObject {
        var object = try MTPObject(handle: handle, try fetch(.getObjectInfo, [handle]))
        if object.size == UInt64(UInt32.max), supports(.getObjectPropValue) {
            var reader = MTPReader(try fetch(.getObjectPropValue, [handle, MTPProperty.objectSize]))
            object.size = try reader.get()
        }
        return object
    }

    // MARK: Зміни

    @discardableResult
    public func createFolder(_ name: String, storage: UInt32, parent: UInt32) throws -> UInt32 {
        try sendInfo(name: name, size: 0, format: MTPFormat.folder, modified: nil, storage: storage, parent: parent)
    }

    public func rename(_ handle: UInt32, to name: String) throws {
        try Self.checkLength(name)
        var writer = MTPWriter()
        writer.put(name)
        let header = begin(.setObjectPropValue)
        try sendCommand(header, [handle, MTPProperty.objectFileName])
        let payload = writer.data
        try sendData(header, size: UInt64(payload.count)) { offset, _ in offset == 0 ? payload : Data() }
        try finish(header)
    }

    public func delete(_ handle: UInt32) throws {
        try run(.deleteObject, [handle, 0])
    }

    // MARK: Вміст файлів

    /// `sink` може кинути помилку, щоб зупинити передавання; сесія після цього придатна до роботи.
    public func download(_ object: MTPObject, sink: (Data) throws -> Void) throws {
        if supports(.getPartialObject64) {
            var offset: UInt64 = 0
            while offset < object.size {
                let count = UInt32(min(UInt64(Self.chunkSize), object.size - offset))
                let parameters = [object.handle, UInt32(truncatingIfNeeded: offset), UInt32(offset >> 32), count]
                let chunk = try fetch(.getPartialObject64, parameters)
                guard !chunk.isEmpty else { throw MTPError.sizeMismatch }
                try sink(chunk)
                offset += UInt64(chunk.count)
            }
        } else {
            let header = begin(.getObject)
            try sendCommand(header, [object.handle])
            try receive(header, sink: sink)
        }
    }

    /// `source` повертає рівно стільки байтів, скільки просять; помилка в ньому зупиняє передавання.
    @discardableResult
    public func upload(
        name: String, size: UInt64, modified: Date?, storage: UInt32, parent: UInt32,
        source: (Int) throws -> Data
    ) throws -> UInt32 {
        if size >= UInt64(UInt32.max) { try checkSpace(size, storage: storage) }
        // Android не відновлюється після скасування до першого блоку, тому він читається заздалегідь.
        let firstCount = Int(min(UInt64(Self.chunkSize - MTPHeader.size), size))
        let first = firstCount > 0 ? try source(firstCount) : Data()
        let handle = try sendInfo(
            name: name, size: size, format: MTPFormat.undefined, modified: modified, storage: storage, parent: parent)
        do {
            let header = begin(.sendObject)
            try sendCommand(header, [])
            try sendData(header, size: size) { offset, count in offset == 0 ? first : try source(count) }
            try finish(header)
        } catch {
            try? delete(handle)
            throw error
        }
        return handle
    }

    private static func checkLength(_ name: String) throws {
        guard name.utf16.count < 255 else { throw MTPError.unsafeName(name) }
    }

    /// Розмір від 4 ГБ не вміщається в опис файлу, тому телефон сам не перевірить місце.
    private func checkSpace(_ size: UInt64, storage: UInt32) throws {
        let free = try MTPStorage(id: storage, try fetch(.getStorageInfo, [storage])).free
        guard size <= free else { throw MTPError.refused(MTPResponse.storeFull) }
    }

    private func sendInfo(
        name: String, size: UInt64, format: UInt16, modified: Date?, storage: UInt32, parent: UInt32
    ) throws -> UInt32 {
        try Self.checkLength(name)
        var writer = MTPWriter()
        writer.put(storage)
        writer.put(format)
        writer.put(UInt16(0))
        writer.put(UInt32(clamping: size))
        writer.put(UInt16(0))
        for _ in 0..<6 { writer.put(UInt32(0)) }
        writer.put(parent)
        writer.put(UInt16(format == MTPFormat.folder ? 1 : 0))
        writer.put(UInt32(0))
        writer.put(UInt32(0))
        writer.put(name)
        writer.put("")
        writer.put(modified.map(MTPDate.format) ?? "")
        writer.put("")

        let header = begin(.sendObjectInfo)
        try sendCommand(header, [storage, parent])
        let payload = writer.data
        try sendData(header, size: UInt64(payload.count)) { offset, _ in offset == 0 ? payload : Data() }
        let reply = try finish(header)
        guard reply.count >= 3 else { throw MTPError.malformedReply }
        return reply[2]
    }

    // MARK: Обмін пакетами

    private func begin(_ operation: MTPOperation) -> MTPHeader {
        transaction += 1
        return MTPHeader(length: 0, type: .command, code: operation.rawValue, transaction: transaction)
    }

    @discardableResult
    private func run(_ operation: MTPOperation, _ parameters: [UInt32] = []) throws -> [UInt32] {
        let header = begin(operation)
        try sendCommand(header, parameters)
        return try finish(header)
    }

    private func fetch(_ operation: MTPOperation, _ parameters: [UInt32] = []) throws -> Data {
        let header = begin(operation)
        try sendCommand(header, parameters)
        var result = Data()
        try receive(header) { result.append($0) }
        return result
    }

    private func sendCommand(_ header: MTPHeader, _ parameters: [UInt32]) throws {
        try Self.sendCommand(transport, header, parameters)
    }

    private static func sendCommand(_ transport: MTPTransport, _ header: MTPHeader, _ parameters: [UInt32]) throws {
        var command = header
        command.length = UInt32(MTPHeader.size + parameters.count * 4)
        var writer = MTPWriter()
        parameters.forEach { writer.put($0) }
        try transport.write(command.encoded + writer.data)
    }

    private func sendData(_ header: MTPHeader, size: UInt64, source: (UInt64, Int) throws -> Data) throws {
        let total = size + UInt64(MTPHeader.size)
        let data = MTPHeader(
            length: UInt32(clamping: total), type: .data, code: header.code, transaction: header.transaction)
        var buffer = data.encoded
        var sent: UInt64 = 0
        repeat {
            let count = Int(min(UInt64(Self.chunkSize - buffer.count), size - sent))
            if count > 0 {
                do {
                    buffer.append(try source(sent, count))
                } catch {
                    Self.reset(transport, transaction: header.transaction)
                    throw error
                }
            }
            try transport.write(buffer)
            sent += UInt64(count)
            buffer = Data()
        } while sent < size
        if total % UInt64(transport.maxPacketSize) == 0 { try transport.write(Data()) }
    }

    private func receive(_ header: MTPHeader, sink: (Data) throws -> Void) throws {
        try Self.receive(transport, header, sink: sink)
    }

    private static func receive(
        _ transport: MTPTransport, _ header: MTPHeader, sink: (Data) throws -> Void
    ) throws {
        let first = try readPacket(transport, header)
        let incoming = try MTPHeader(first)
        guard incoming.code == header.code, incoming.type == MTPContainerType.data.rawValue else {
            _ = try parseReply(first)
            return
        }
        func deliver(_ data: Data) throws {
            do {
                try sink(data)
            } catch {
                reset(transport, transaction: header.transaction)
                throw error
            }
        }
        try deliver(first.dropFirst(MTPHeader.size))
        if incoming.length == MTPHeader.unknownLength {
            var lastCount = first.count
            while lastCount > 0, lastCount % transport.maxPacketSize == 0 {
                let packet = try transport.read(limit: chunkSize, timeout: replyTimeout(header.code))
                lastCount = packet.count
                if !packet.isEmpty { try deliver(packet) }
            }
        } else {
            var left = Int(incoming.length) - first.count
            while left > 0 {
                // Без цієї межі відповідь може приклеїтися до даних, довжина яких кратна пакету.
                let whole = (left + transport.maxPacketSize - 1) / transport.maxPacketSize * transport.maxPacketSize
                let packet = try transport.read(limit: min(whole, chunkSize), timeout: replyTimeout(header.code))
                left -= packet.count
                if !packet.isEmpty { try deliver(packet) }
            }
        }
        _ = try parseReply(try readPacket(transport, header))
    }

    @discardableResult
    private func finish(_ header: MTPHeader) throws -> [UInt32] {
        try Self.parseReply(try Self.readPacket(transport, header))
    }

    private static func readPacket(_ transport: MTPTransport, _ header: MTPHeader) throws -> Data {
        while true {
            let packet = try transport.read(limit: transport.maxPacketSize, timeout: replyTimeout(header.code))
            // Нульовий пакет завершує попередні дані, відповідь іде після нього.
            if packet.isEmpty { continue }
            let incoming = try MTPHeader(packet)
            // Запізніла відповідь на скасовану операцію.
            if incoming.type == MTPContainerType.response.rawValue,
                incoming.transaction != 0, incoming.transaction < header.transaction { continue }
            return packet
        }
    }

    private static func parseReply(_ packet: Data) throws -> [UInt32] {
        let header = try MTPHeader(packet)
        guard header.type == MTPContainerType.response.rawValue else { throw MTPError.malformedReply }
        guard header.code == MTPResponse.ok else { throw MTPError.refused(header.code) }
        var reader = MTPReader(packet.dropFirst(MTPHeader.size))
        return try (0..<(packet.count - MTPHeader.size) / 4).map { _ in try reader.get() }
    }

    private static func readInfo(_ transport: MTPTransport) throws -> MTPDeviceInfo {
        let header = MTPHeader(
            length: 0, type: .command, code: MTPOperation.getDeviceInfo.rawValue, transaction: 0)
        try sendCommand(transport, header, [])
        var data = Data()
        try receive(transport, header) { data.append($0) }
        return try MTPDeviceInfo(data)
    }

    /// Зупиняє незавершений обмін і вичитує залишки, щоб наступна команда почалася з чистого каналу.
    private static func reset(_ transport: MTPTransport, transaction: UInt32) {
        try? transport.cancelTransaction(transaction)
        drain(transport)
    }

    private static func drain(_ transport: MTPTransport) {
        while (try? transport.read(limit: chunkSize, timeout: 1)) != nil {}
    }
}
