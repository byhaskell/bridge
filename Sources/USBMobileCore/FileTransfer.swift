import Foundation

public enum ConflictAnswer {
    case replace
    case skip
    case cancel
}

public struct TransferFailure: Equatable {
    public var name: String
    public var reason: String

    public init(name: String, reason: String) {
        self.name = name
        self.reason = reason
    }
}

public struct TransferProgress: Equatable {
    public var fileIndex = 0
    public var fileCount = 0
    public var name = ""
    public var doneBytes: UInt64 = 0
    public var totalBytes: UInt64 = 0
}

/// Одне копіювання файлів і папок. Кидає лише `MTPError.cancelled`, решту помилок збирає у список.
public final class FileTransfer {
    private static let partSuffix = ".usbmobile-part"

    private let session: MTPSession
    private let isCancelled: () -> Bool
    private let onProgress: (TransferProgress) -> Void
    private let onConflict: (String) -> ConflictAnswer

    private var progress = TransferProgress()
    private var failures: [TransferFailure] = []
    private var fatal: MTPError?

    public init(
        session: MTPSession, isCancelled: @escaping () -> Bool,
        onProgress: @escaping (TransferProgress) -> Void, onConflict: @escaping (String) -> ConflictAnswer
    ) {
        self.session = session
        self.isCancelled = isCancelled
        self.onProgress = onProgress
        self.onConflict = onConflict
    }

    // MARK: З телефона

    private struct RemoteItem {
        var object: MTPObject
        var children: [RemoteItem]
    }

    public func download(_ objects: [MTPObject], to folder: URL) throws -> [TransferFailure] {
        var items: [RemoteItem] = []
        for object in objects {
            try attempt(object.name) { items.append(try self.scan(object)) }
        }
        for item in items { try download(item, to: folder) }
        return failures
    }

    private func scan(_ object: MTPObject) throws -> RemoteItem {
        try checkCancelled()
        guard object.isFolder else {
            progress.fileCount += 1
            progress.totalBytes += object.size
            return RemoteItem(object: object, children: [])
        }
        let children = try session.list(storage: object.storage, parent: object.handle)
        return RemoteItem(object: object, children: try children.map(scan))
    }

    private func download(_ item: RemoteItem, to folder: URL) throws {
        let object = item.object
        guard object.isFolder else {
            return try transferFile(object.name, size: object.size) { try self.downloadFile(object, to: folder) }
        }
        try attempt(object.name) {
            let target = folder.appendingPathComponent(try Self.localName(object.name), isDirectory: true)
            guard Self.isDirectory(target) != false else { throw MTPError.typeConflict(object.name) }
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            for child in item.children { try self.download(child, to: target) }
        }
    }

    private func downloadFile(_ object: MTPObject, to folder: URL) throws {
        let files = FileManager.default
        let target = folder.appendingPathComponent(try Self.localName(object.name), isDirectory: false)
        let existing = Self.isDirectory(target)
        guard existing != true else { throw MTPError.typeConflict(object.name) }
        if existing != nil, try !shouldReplace(object.name) { return }

        let part = folder.appendingPathComponent("." + UUID().uuidString + Self.partSuffix)
        guard files.createFile(atPath: part.path, contents: nil) else {
            throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: folder.path])
        }
        defer { try? files.removeItem(at: part) }

        let file = try FileHandle(forWritingTo: part)
        defer { try? file.close() }
        var written: UInt64 = 0
        try session.download(object) { chunk in
            try self.checkCancelled()
            try file.write(contentsOf: chunk)
            written += UInt64(chunk.count)
            self.advance(chunk.count)
        }
        try file.close()
        guard written == object.size else { throw MTPError.sizeMismatch }
        if let modified = object.modified {
            try? files.setAttributes([.modificationDate: modified], ofItemAtPath: part.path)
        }
        if existing != nil {
            _ = try files.replaceItemAt(target, withItemAt: part)
        } else {
            try files.moveItem(at: part, to: target)
        }
    }

    // MARK: На телефон

    private struct LocalItem {
        var url: URL
        var size: UInt64
        var modified: Date?
        var isFolder: Bool
        var children: [LocalItem]

        var name: String { url.lastPathComponent.precomposedStringWithCanonicalMapping }
    }

    public func upload(_ urls: [URL], storage: UInt32, parent: UInt32) throws -> [TransferFailure] {
        var items: [LocalItem] = []
        for url in urls {
            try attempt(url.lastPathComponent) { items.append(try self.scan(url)) }
        }
        try upload(items, storage: storage, parent: parent)
        return failures
    }

    private func scan(_ url: URL) throws -> LocalItem {
        try checkCancelled()
        let url = url.resolvingSymlinksInPath()
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
        guard values.isDirectory == true else {
            let size = UInt64(values.fileSize ?? 0)
            progress.fileCount += 1
            progress.totalBytes += size
            return LocalItem(
                url: url, size: size, modified: values.contentModificationDate, isFolder: false, children: [])
        }
        let children = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent != ".DS_Store" && !Self.isSymlink($0) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return LocalItem(url: url, size: 0, modified: nil, isFolder: true, children: try children.map(scan))
    }

    private func upload(_ items: [LocalItem], storage: UInt32, parent: UInt32) throws {
        guard !items.isEmpty else { return }
        var existing: [String: MTPObject] = [:]
        try attempt(items[0].name) {
            for object in try self.session.list(storage: storage, parent: parent) {
                existing[Self.key(object.name)] = object
            }
        }
        for item in items {
            let match = existing[Self.key(item.name)]
            if item.isFolder {
                try attempt(item.name) {
                    guard match?.isFolder != false else { throw MTPError.typeConflict(item.name) }
                    let folder = try match ?? self.session.object(
                        self.session.createFolder(item.name, storage: storage, parent: parent))
                    existing[Self.key(item.name)] = folder
                    try self.upload(item.children, storage: storage, parent: folder.handle)
                }
            } else {
                try transferFile(item.name, size: item.size) {
                    let file = try self.uploadFile(item, replacing: match, storage: storage, parent: parent)
                    existing[Self.key(item.name)] = file
                }
            }
        }
    }

    private func uploadFile(_ item: LocalItem, replacing old: MTPObject?, storage: UInt32, parent: UInt32) throws
        -> MTPObject
    {
        guard let old else {
            return try send(item, as: item.name, storage: storage, parent: parent)
        }
        guard !old.isFolder else { throw MTPError.typeConflict(item.name) }
        guard try shouldReplace(item.name) else { return old }
        guard session.supports(.setObjectPropValue) else { throw MTPError.unsupported }
        let temporaryName = UUID().uuidString + Self.partSuffix
        let new = try send(item, as: temporaryName, storage: storage, parent: parent)
        do {
            try session.delete(old.handle)
        } catch let error as MTPError {
            // Лише відмова означає, що старий файл точно лишився.
            if case .refused = error { try? session.delete(new.handle) }
            throw error
        }
        do {
            try session.rename(new.handle, to: item.name)
        } catch {
            throw MTPError.leftUnderTemporaryName(temporaryName)
        }
        return new
    }

    private func send(_ item: LocalItem, as name: String, storage: UInt32, parent: UInt32) throws -> MTPObject {
        let file = try FileHandle(forReadingFrom: item.url)
        defer { try? file.close() }
        let handle = try session.upload(
            name: name, size: item.size, modified: item.modified, storage: storage, parent: parent
        ) { count in
            try self.checkCancelled()
            guard let chunk = try file.read(upToCount: count), chunk.count == count else {
                throw MTPError.sizeMismatch
            }
            self.advance(count)
            return chunk
        }
        let object = try session.object(handle)
        guard object.size == item.size else {
            try? session.delete(handle)
            throw MTPError.sizeMismatch
        }
        return object
    }

    // MARK: Спільне

    private func transferFile(_ name: String, size: UInt64, _ body: () throws -> Void) throws {
        progress.fileIndex += 1
        progress.name = name
        let end = progress.doneBytes + size
        onProgress(progress)
        try attempt(name, body)
        progress.doneBytes = end
        onProgress(progress)
    }

    private func attempt(_ name: String, _ body: () throws -> Void) throws {
        do {
            if let fatal { throw fatal }
            try checkCancelled()
            try body()
        } catch MTPError.cancelled {
            throw MTPError.cancelled
        } catch {
            if let error = error as? MTPError, error.endsSession { fatal = error }
            failures.append(TransferFailure(name: name, reason: error.localizedDescription))
        }
    }

    private func checkCancelled() throws {
        if isCancelled() { throw MTPError.cancelled }
    }

    private func advance(_ count: Int) {
        progress.doneBytes += UInt64(count)
        onProgress(progress)
    }

    private func shouldReplace(_ name: String) throws -> Bool {
        switch onConflict(name) {
        case .replace: return true
        case .skip: return false
        case .cancel: throw MTPError.cancelled
        }
    }

    /// Назва приходить з телефона, тому не повинна вивести за межі вибраної папки.
    public static func localName(_ name: String) throws -> String {
        let safe = name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\0", with: "")
        guard !["", ".", ".."].contains(safe) else { throw MTPError.unsafeName(name) }
        return safe
    }

    /// Сховище Android не розрізняє регістр, а macOS може віддати назву в розкладеній формі.
    public static func key(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    private static func isDirectory(_ url: URL) -> Bool? {
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) else { return nil }
        return directory.boolValue
    }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }
}
