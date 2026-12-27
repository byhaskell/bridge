import Foundation
import Testing
@testable import USBMobileCore

@Suite final class FileTransferTests {
    let phone = FakePhone()
    let folder: URL
    var cancelled = false
    var answer = ConflictAnswer.cancel
    var conflicts: [String] = []
    var progress: [TransferProgress] = []

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func transfer(_ session: MTPSession, onProgress: ((TransferProgress) -> Void)? = nil) -> FileTransfer {
        FileTransfer(
            session: session, isCancelled: { self.cancelled },
            onProgress: { self.progress.append($0); onProgress?($0) },
            onConflict: { self.conflicts.append($0); return self.answer })
    }

    private func local(_ path: String) -> URL { folder.appendingPathComponent(path) }

    private func write(_ path: String, _ data: Data) throws -> URL {
        let url = local(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    private func localNames(_ path: String = "") throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: local(path).path).sorted()
    }

    @Test func downloadsTree() throws {
        let camera = phone.add("Camera", folder: true)
        phone.add("a.jpg", in: camera, data: bytes(3_000_000))
        phone.add("Порожня", in: camera, folder: true)
        let session = try MTPSession(transport: phone)
        let failures = try transfer(session).download([try session.object(camera)], to: folder)
        #expect(failures.isEmpty)
        #expect(try Data(contentsOf: local("Camera/a.jpg")) == bytes(3_000_000))
        #expect(try localNames("Camera") == ["a.jpg", "Порожня"])
        let last = try #require(progress.last)
        #expect(last.doneBytes == 3_000_000 && last.totalBytes == 3_000_000 && last.fileCount == 1)
    }

    @Test func uploadsTree() throws {
        _ = try write("Docs/one.txt", bytes(10))
        _ = try write("Docs/sub/two.bin", bytes(2_000_000))
        _ = try write("Docs/.DS_Store", bytes(5))
        let failures = try transfer(MTPSession(transport: phone)).upload(
            [local("Docs")], storage: FakePhone.storage, parent: MTPSession.rootFolder)
        #expect(failures.isEmpty)
        #expect(Set(phone.nodes.values.map(\.name)) == ["Docs", "one.txt", "sub", "two.bin"])
        #expect(phone.nodes.values.first { $0.name == "two.bin" }?.data == bytes(2_000_000))
    }

    @Test func downloadNeverLeavesChosenFolder() throws {
        let inner = local("inner")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        let handles = [phone.add("../evil.txt", data: bytes(3)), phone.add("..", folder: true)]
        phone.add("x.txt", in: handles[1], data: bytes(3))
        let session = try MTPSession(transport: phone)
        let failures = try transfer(session).download(try handles.map(session.object), to: inner)
        #expect(failures.map(\.name) == [".."])
        #expect(try localNames() == ["inner"])
        #expect(try localNames("inner") == [".._evil.txt"])
    }

    @Test func downloadConflict() throws {
        let url = try write("a.txt", Data("old".utf8))
        let handle = phone.add("a.txt", data: Data("new".utf8))
        let session = try MTPSession(transport: phone)
        answer = .skip
        _ = try transfer(session).download([try session.object(handle)], to: folder)
        #expect(try Data(contentsOf: url) == Data("old".utf8))
        answer = .replace
        _ = try transfer(session).download([try session.object(handle)], to: folder)
        #expect(try Data(contentsOf: url) == Data("new".utf8))
        #expect(conflicts == ["a.txt", "a.txt"])
        #expect(try localNames() == ["a.txt"])
    }

    @Test func uploadConflictMatchesCaseAndUnicodeForm() throws {
        phone.add("ЇЖАЙ.txt", data: Data("old".utf8))
        let url = try write("їжай.txt".decomposedStringWithCanonicalMapping, Data("new".utf8))
        let session = try MTPSession(transport: phone)
        answer = .skip
        _ = try transfer(session).upload([url], storage: FakePhone.storage, parent: MTPSession.rootFolder)
        #expect(phone.nodes.values.map(\.data) == [Data("old".utf8)])
        answer = .replace
        let failures = try transfer(session).upload([url], storage: FakePhone.storage, parent: MTPSession.rootFolder)
        #expect(failures.isEmpty)
        #expect(phone.names() == ["їжай.txt".precomposedStringWithCanonicalMapping])
        #expect(phone.nodes.values.map(\.data) == [Data("new".utf8)])
    }

    @Test func replaceKeepsOldFileWhenUploadFails() throws {
        phone.add("a.txt", data: Data("old".utf8))
        let url = try write("a.txt", Data("new".utf8))
        phone.refusals[0x100C] = 0x200C
        answer = .replace
        let failures = try transfer(MTPSession(transport: phone)).upload(
            [url], storage: FakePhone.storage, parent: MTPSession.rootFolder)
        #expect(failures.map(\.reason) == ["The phone doesn’t have enough space."])
        #expect(phone.nodes.values.map(\.data) == [Data("old".utf8)])
    }

    @Test func replaceReportsTemporaryNameWhenRenameFails() throws {
        phone.add("a.txt", data: Data("old".utf8))
        let url = try write("a.txt", Data("new".utf8))
        phone.refusals[0x9804] = 0x200F
        answer = .replace
        let failures = try transfer(MTPSession(transport: phone)).upload(
            [url], storage: FakePhone.storage, parent: MTPSession.rootFolder)
        let left = try #require(phone.nodes.values.first)
        #expect(left.data == Data("new".utf8))
        #expect(failures.first?.reason.contains(left.name) == true)
    }

    @Test func folderAndFileWithSameName() throws {
        phone.add("Docs", folder: true)
        let url = try write("Docs", bytes(3))
        let failures = try transfer(MTPSession(transport: phone)).upload(
            [url], storage: FakePhone.storage, parent: MTPSession.rootFolder)
        #expect(failures.count == 1)
        #expect(phone.names() == ["Docs"])
    }

    @Test(arguments: [true, false])
    func cancelledDownloadLeavesNothing(partialReads: Bool) throws {
        if !partialReads { phone.operations.removeAll { $0 == 0x95C1 } }
        let handle = phone.add("big.bin", data: bytes(5_000_000))
        let session = try MTPSession(transport: phone)
        let transfer = transfer(session) { if $0.doneBytes > 0 { self.cancelled = true } }
        let object = try session.object(handle)
        #expect(throws: MTPError.cancelled) { try transfer.download([object], to: self.folder) }
        #expect(try localNames().isEmpty)
        #expect(try session.storages().count == 1)
    }

    @Test func cancelledUploadLeavesNothing() throws {
        let url = try write("big.bin", bytes(5_000_000))
        let session = try MTPSession(transport: phone)
        let transfer = transfer(session) { if $0.doneBytes > 0 { self.cancelled = true } }
        #expect(throws: MTPError.cancelled) {
            try transfer.upload([url], storage: FakePhone.storage, parent: MTPSession.rootFolder)
        }
        #expect(phone.cancelCount == 1)
        #expect(phone.nodes.isEmpty)
        #expect(try session.storages().count == 1)
    }

    @Test func cancelBetweenSmallFilesKeepsPhoneUsable() throws {
        let urls = try (1...5).map { try write("\($0).txt", bytes(100)) }
        let session = try MTPSession(transport: phone)
        let transfer = transfer(session) { if $0.fileIndex == 3 { self.cancelled = true } }
        #expect(throws: MTPError.cancelled) {
            try transfer.upload(urls, storage: FakePhone.storage, parent: MTPSession.rootFolder)
        }
        #expect(!phone.isWedged)
        #expect(phone.names() == ["1.txt", "2.txt"])
    }

    @Test func sameNamesWithinOneUploadAskBeforeReplacing() throws {
        let urls = [try write("A/IMG.JPG", bytes(1)), try write("B/img.jpg", bytes(2))]
        answer = .skip
        _ = try transfer(MTPSession(transport: phone)).upload(
            urls, storage: FakePhone.storage, parent: MTPSession.rootFolder)
        #expect(conflicts == ["img.jpg"])
        #expect(phone.nodes.values.map(\.data) == [bytes(1)])
    }

    @Test func unpluggedCableListsEveryMissingFile() throws {
        let handles = ["1", "2", "3"].map { phone.add($0, data: bytes(3_000_000)) }
        let session = try MTPSession(transport: phone)
        let objects = try handles.map(session.object)
        phone.unplugAfterReads = 5
        let failures = try transfer(session).download(objects, to: folder)
        #expect(failures.map(\.name) == ["1", "2", "3"])
        #expect(Set(failures.map(\.reason)) == ["The connection to the phone was lost."])
        #expect(try localNames().isEmpty)
    }

    @Test func oneRefusedFileDoesNotStopOthers() throws {
        let handles = ["1", "2"].map { phone.add($0, data: bytes(100)) }
        let session = try MTPSession(transport: phone)
        var objects = try handles.map(session.object)
        objects[0].size = 200
        let failures = try transfer(session).download(objects, to: folder)
        #expect(failures.map(\.name) == ["1"])
        #expect(try localNames() == ["2"])
    }
}
