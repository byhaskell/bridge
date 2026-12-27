import Foundation
import Testing
@testable import USBMobileCore

func bytes(_ count: Int) -> Data { Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31) }) }

@Suite struct MTPSessionTests {
    let phone = FakePhone()

    @Test func readsDeviceAndStorage() throws {
        let session = try MTPSession(transport: phone)
        #expect(session.info.model == "SM-A077F")
        #expect(session.supports(.sendObject))
        let storage = try #require(try session.storages().first)
        #expect(storage.name == "Внутрішнє сховище")
        #expect(storage.capacity == 113_700_000_000)
        #expect(storage.free == 91_900_000_000)
    }

    @Test func reportsNoStorageWhileAccessIsClosed() throws {
        phone.storageAvailable = false
        #expect(try MTPSession(transport: phone).storages().isEmpty)
    }

    @Test func recoversFromStaleData() throws {
        phone.leaveStaleData(bytes(700))
        #expect(try MTPSession(transport: phone).info.model == "SM-A077F")
        #expect(phone.cancelCount == 0)
    }

    @Test func reusesSessionLeftOpen() throws {
        phone.refusals[0x1002] = 0x201E
        #expect(try MTPSession(transport: phone).storages().count == 1)
    }

    @Test func listsNamesAndDates() throws {
        phone.add("Фото 🌻 її.jpg", data: bytes(10))
        phone.add("DCIM", folder: true)
        let items = try MTPSession(transport: phone).list(storage: FakePhone.storage, parent: MTPSession.rootFolder)
        #expect(items.map(\.name) == ["Фото 🌻 її.jpg", "DCIM"])
        #expect(items.map(\.isFolder) == [false, true])
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour], from: try #require(items[0].modified))
        #expect(parts.year == 2026 && parts.month == 12 && parts.day == 20 && parts.hour == 10)
    }

    @Test func readsSizeOver4GB() throws {
        let handle = phone.add("movie.mp4")
        phone.nodes[handle]?.reportedSize = 6_000_000_000
        #expect(try MTPSession(transport: phone).object(handle).size == 6_000_000_000)
    }

    @Test(arguments: [0, 1, 499, 500, 501, 1012, 1_048_564, 1_048_576, 2_500_000], [true, false])
    func roundTripsContent(size: Int, partialReads: Bool) throws {
        if !partialReads { phone.operations.removeAll { $0 == 0x95C1 } }
        let session = try MTPSession(transport: phone)
        let content = bytes(size)
        var offset = 0
        let handle = try session.upload(
            name: "a.bin", size: UInt64(size), modified: nil, storage: FakePhone.storage, parent: MTPSession.rootFolder
        ) { count in
            defer { offset += count }
            return content.subdata(in: offset..<offset + count)
        }
        #expect(phone.nodes[handle]?.data == content)
        var result = Data()
        try session.download(try session.object(handle)) { result.append($0) }
        #expect(result == content)
        #expect(try session.storages().count == 1)
    }

    @Test func createsRenamesDeletes() throws {
        let session = try MTPSession(transport: phone)
        let folder = try session.createFolder("Нова", storage: FakePhone.storage, parent: MTPSession.rootFolder)
        phone.add("x", in: folder)
        try session.rename(folder, to: "Інша")
        #expect(phone.names() == ["Інша"])
        try session.delete(folder)
        #expect(phone.nodes.isEmpty)
    }

    @Test func skipsLateReplyAfterCancel() throws {
        let session = try MTPSession(transport: phone)
        phone.leaveLateReply(transaction: 1)
        #expect(try session.storages().count == 1)
    }

    @Test func listHidesOnlyVanishedObjects() throws {
        phone.add("a")
        let session = try MTPSession(transport: phone)
        phone.refusals[0x1008] = 0x2009
        #expect(try session.list(storage: FakePhone.storage, parent: MTPSession.rootFolder).isEmpty)
        phone.refusals[0x1008] = 0x200F
        #expect(throws: MTPError.refused(0x200F)) {
            try session.list(storage: FakePhone.storage, parent: MTPSession.rootFolder)
        }
    }

    @Test func rejectsTooLongName() throws {
        let session = try MTPSession(transport: phone)
        let name = String(repeating: "я", count: 300)
        #expect(throws: MTPError.unsafeName(name)) { try session.rename(1, to: name) }
    }

    @Test func rejectsHugeFileWithoutSpace() throws {
        let session = try MTPSession(transport: phone)
        #expect(throws: MTPError.refused(0x200C)) {
            try session.upload(
                name: "x", size: 100_000_000_000, modified: nil, storage: FakePhone.storage,
                parent: MTPSession.rootFolder) { Data(count: $0) }
        }
        #expect(phone.nodes.isEmpty)
    }

    @Test func surfacesRefusal() throws {
        phone.refusals[0x100B] = 0x200D
        let session = try MTPSession(transport: phone)
        #expect(throws: MTPError.refused(0x200D)) { try session.delete(1) }
    }

    @Test func rejectsTruncatedReply() {
        #expect(throws: MTPError.malformedReply) { try MTPDeviceInfo(bytes(20)) }
    }
}
