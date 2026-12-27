import Foundation

public enum MTPOperation: UInt16 {
    case getDeviceInfo = 0x1001
    case openSession = 0x1002
    case closeSession = 0x1003
    case getStorageIDs = 0x1004
    case getStorageInfo = 0x1005
    case getObjectHandles = 0x1007
    case getObjectInfo = 0x1008
    case getObject = 0x1009
    case deleteObject = 0x100B
    case sendObjectInfo = 0x100C
    case sendObject = 0x100D
    case getObjectPropValue = 0x9803
    case setObjectPropValue = 0x9804
    case getPartialObject64 = 0x95C1
}

enum MTPContainerType: UInt16 {
    case command = 1
    case data = 2
    case response = 3
}

enum MTPResponse {
    static let ok: UInt16 = 0x2001
    static let sessionAlreadyOpen: UInt16 = 0x201E
    static let invalidHandle: UInt16 = 0x2009
    static let storeFull: UInt16 = 0x200C
}

enum MTPProperty {
    static let objectSize: UInt32 = 0xDC04
    static let objectFileName: UInt32 = 0xDC07
}

enum MTPFormat {
    static let undefined: UInt16 = 0x3000
    static let folder: UInt16 = 0x3001
}

struct MTPHeader {
    static let size = 12
    /// Довжина, що означає «більше за 4 ГБ, читати до короткого пакета».
    static let unknownLength = UInt32.max

    var length: UInt32
    var type: UInt16
    var code: UInt16
    var transaction: UInt32

    var encoded: Data {
        var writer = MTPWriter()
        writer.put(length)
        writer.put(type)
        writer.put(code)
        writer.put(transaction)
        return writer.data
    }

    init(length: UInt32, type: MTPContainerType, code: UInt16, transaction: UInt32) {
        self.length = length
        self.type = type.rawValue
        self.code = code
        self.transaction = transaction
    }

    init(_ data: Data) throws {
        var reader = MTPReader(data)
        length = try reader.get()
        type = try reader.get()
        code = try reader.get()
        transaction = try reader.get()
    }
}

struct MTPWriter {
    private(set) var data = Data()

    mutating func put<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    mutating func put(_ string: String) {
        guard !string.isEmpty else { return put(UInt8(0)) }
        let units = Array(string.utf16)
        put(UInt8(units.count + 1))
        units.forEach { put($0) }
        put(UInt16(0))
    }
}

struct MTPReader {
    private let bytes: [UInt8]
    private var offset = 0

    init(_ data: Data) {
        bytes = [UInt8](data)
    }

    mutating func get<T: FixedWidthInteger>() throws -> T {
        let size = MemoryLayout<T>.size
        guard offset + size <= bytes.count else { throw MTPError.malformedReply }
        defer { offset += size }
        return bytes[offset..<offset + size].withUnsafeBytes { T(littleEndian: $0.loadUnaligned(as: T.self)) }
    }

    mutating func skip(_ count: Int) throws {
        guard offset + count <= bytes.count else { throw MTPError.malformedReply }
        offset += count
    }

    mutating func string() throws -> String {
        let count: UInt8 = try get()
        var units: [UInt16] = []
        for _ in 0..<count { units.append(try get()) }
        return String(decoding: units.prefix { $0 != 0 }, as: UTF16.self)
    }

    mutating func array<T: FixedWidthInteger>() throws -> [T] {
        let count: UInt32 = try get()
        guard Int(count) * MemoryLayout<T>.size <= bytes.count - offset else { throw MTPError.malformedReply }
        return try (0..<count).map { _ in try get() }
    }
}

public struct MTPDeviceInfo: Equatable {
    public var manufacturer: String
    public var model: String
    public var operations: Set<UInt16>

    init(_ data: Data) throws {
        var reader = MTPReader(data)
        try reader.skip(8)
        _ = try reader.string()
        try reader.skip(2)
        let operations: [UInt16] = try reader.array()
        self.operations = Set(operations)
        for _ in 0..<4 { let _: [UInt16] = try reader.array() }
        manufacturer = try reader.string()
        model = try reader.string()
    }
}

public struct MTPStorage: Equatable {
    public var id: UInt32
    public var name: String
    public var capacity: UInt64
    public var free: UInt64

    init(id: UInt32, _ data: Data) throws {
        self.id = id
        var reader = MTPReader(data)
        try reader.skip(6)
        capacity = try reader.get()
        free = try reader.get()
        try reader.skip(4)
        name = try reader.string()
    }
}

public struct MTPObject: Equatable {
    public var handle: UInt32
    public var storage: UInt32
    public var name: String
    public var size: UInt64
    public var isFolder: Bool
    public var modified: Date?

    init(handle: UInt32, _ data: Data) throws {
        self.handle = handle
        var reader = MTPReader(data)
        storage = try reader.get()
        let format: UInt16 = try reader.get()
        isFolder = format == MTPFormat.folder
        try reader.skip(2)
        let size: UInt32 = try reader.get()
        self.size = UInt64(size)
        try reader.skip(2 + 4 * 7)
        try reader.skip(2 + 4 + 4)
        name = try reader.string()
        _ = try reader.string()
        modified = MTPDate.parse(try reader.string())
    }
}

enum MTPDate {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd'T'HHmmss"
        return formatter
    }()

    static func parse(_ text: String) -> Date? {
        formatter.date(from: String(text.prefix(15)))
    }

    static func format(_ date: Date) -> String {
        formatter.string(from: date)
    }
}
