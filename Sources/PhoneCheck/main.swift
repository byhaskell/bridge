import CryptoKit
import Foundation
import USBMobileCore

// Перевіряє всі дії на справжньому телефоні. Змінює лише власну папку USB-Mobile-Test.

setvbuf(stdout, nil, _IONBF, 0)
let testFolder = "USB-Mobile-Test"

func check(_ condition: Bool, _ name: String) {
    print(condition ? "✔ \(name)" : "✘ \(name)")
    if !condition { failed = true }
}

func digest(_ url: URL) throws -> SHA256.Digest { SHA256.hash(data: try Data(contentsOf: url)) }

var failed = false
guard case .files(let interfaceID, let allFiles) = detectLink(USBMonitor.devices()) else {
    print("Телефон не передає файли: \(detectLink(USBMonitor.devices()))")
    exit(2)
}
let session = try MTPSession(transport: USBTransport(interfaceID: interfaceID))
print("\(session.info.manufacturer) \(session.info.model), режим: \(allFiles ? "передавання файлів" : "зображення")")
guard let storage = try session.storages().first else {
    print("Доступ до файлів не відкрито")
    exit(3)
}
print("\(storage.name): вільно \(storage.free / 1_000_000_000) з \(storage.capacity / 1_000_000_000) ГБ")
let root = try session.list(storage: storage.id, parent: MTPSession.rootFolder)
print("Об'єктів у корені: \(root.count)")
guard CommandLine.arguments.contains("--write") else {
    session.close()
    exit(0)
}
guard allFiles else {
    print("Для перевірки запису виберіть на телефоні «Передавання файлів»")
    session.close()
    exit(5)
}
guard !root.contains(where: { $0.name.lowercased() == testFolder.lowercased() }) else {
    print("Папка \(testFolder) уже є на телефоні, перевірку зупинено")
    exit(4)
}

let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let source = local.appendingPathComponent("Набір")
let result = local.appendingPathComponent("result")
try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: result, withIntermediateDirectories: true)

let sizes = ["порожній.txt": 0, "малий.txt": 10, "межа.bin": 500, "Їжак 🌻.bin": 3_000_000, "великий.bin": 100_000_000]
for (name, size) in sizes {
    var data = Data(count: size)
    data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, size) }
    try data.write(to: source.appendingPathComponent(name))
}

var cancelled = false
var answer = ConflictAnswer.cancel
func transfer(_ onProgress: @escaping (TransferProgress) -> Void = { _ in }) -> FileTransfer {
    FileTransfer(session: session, isCancelled: { cancelled }, onProgress: onProgress, onConflict: { _ in answer })
}

let folder = try session.createFolder(testFolder, storage: storage.id, parent: MTPSession.rootFolder)
func items() throws -> [MTPObject] { try session.list(storage: storage.id, parent: folder) }

func checkEverything() throws {
    var start = Date()
    let uploaded = try transfer().upload([source], storage: storage.id, parent: folder)
    print("  запис: \(Int(103 / Date().timeIntervalSince(start))) МБ/с", uploaded)
    check(uploaded.isEmpty, "запис папки з п'ятьма файлами")

    start = Date()
    let downloaded = try transfer().download(try items(), to: result)
    print("  читання: \(Int(103 / Date().timeIntervalSince(start))) МБ/с", downloaded)
    check(downloaded.isEmpty, "читання тієї самої папки")
    for name in sizes.keys.sorted() {
        let copy = result.appendingPathComponent("Набір").appendingPathComponent(name)
        check(try digest(copy) == digest(source.appendingPathComponent(name)), "контрольна сума: \(name)")
    }

    let file = local.appendingPathComponent("заміна.txt")
    try Data("старий".utf8).write(to: file)
    _ = try transfer().upload([file], storage: storage.id, parent: folder)
    try Data("новий вміст".utf8).write(to: file)
    answer = .replace
    check(try transfer().upload([file], storage: storage.id, parent: folder).isEmpty, "заміна файлу")
    let replaced = try items().filter { $0.name == "заміна.txt" }
    check(replaced.count == 1 && replaced[0].size == 21, "після заміни лишився один новий файл")

    if let object = replaced.first {
        try session.rename(object.handle, to: "перейменовано.txt")
        check(try items().contains { $0.name == "перейменовано.txt" }, "перейменування")
        try session.delete(object.handle)
        check(try !items().contains { $0.name == "перейменовано.txt" }, "видалення")
    }

    let small = try (1...10).map { index in
        let url = local.appendingPathComponent("дрібний-\(index).txt")
        try Data("\(index)".utf8).write(to: url)
        return url
    }
    do {
        _ = try transfer { if $0.fileIndex == 5 { cancelled = true } }.upload(small, storage: storage.id, parent: folder)
        check(false, "скасування між дрібними файлами")
    } catch MTPError.cancelled {
        cancelled = false
        check(try transfer().upload(small, storage: storage.id, parent: folder).isEmpty, "запис після скасування")
    }

    let big = source.appendingPathComponent("великий.bin")
    do {
        _ = try transfer { if $0.doneBytes > 20_000_000 { cancelled = true } }
            .upload([big], storage: storage.id, parent: folder)
        check(false, "скасування запису")
    } catch MTPError.cancelled {
        cancelled = false
        check(try !items().contains { $0.name == "великий.bin" }, "скасування запису не лишає файлу")
    }
}

do {
    try checkEverything()
} catch {
    check(false, "перевірку перервано: \(error.localizedDescription)")
}
do {
    try session.delete(folder)
    let left = try session.list(storage: storage.id, parent: MTPSession.rootFolder)
    check(!left.contains { $0.name == testFolder }, "тестову папку прибрано")
} catch {
    check(false, "прибирання \(testFolder): \(error.localizedDescription)")
}
session.close()
try? FileManager.default.removeItem(at: local)
exit(failed ? 1 : 0)
