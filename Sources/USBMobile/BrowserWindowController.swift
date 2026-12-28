import AppKit
import UniformTypeIdentifiers
import USBMobileCore

final class BrowserWindowController: NSWindowController {
    private enum Row {
        case storage(MTPStorage)
        case object(MTPObject)
    }

    private struct Location: Equatable {
        var name: String
        var storage: UInt32
        var folder: UInt32
    }

    private let phone: PhoneController
    private var path: [Location] = []
    private var rows: [Row] = []
    private var isLoading = false
    private var job: TransferJob?
    private var activity: NSObjectProtocol?
    private var promiseFailures: [TransferFailure] = []
    private let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    private let header = HeaderView()
    private let backButton = NSButton()
    private let pathLabel = NSTextField(labelWithString: "")
    private let refreshButton = NSButton()
    private let banner = NSTextField(wrappingLabelWithString: "")
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let steps = StepsView()
    private let retryButton = NSButton()
    private let hintView = NSStackView()
    private let navigationBar = NSStackView()
    private let actionBar = NSStackView()
    private let downloadButton = NSButton()
    private let uploadButton = NSButton()
    private let folderButton = NSButton()
    private let renameButton = NSButton()
    private let deleteButton = NSButton()
    private let progressBar = NSStackView()
    private let progressLabel = NSTextField(labelWithString: "")
    private let progressIndicator = ProgressBarView()
    private let cancelButton = NSButton()

    var isTransferring: Bool { job != nil }

    init(phone: PhoneController) {
        self.phone = phone
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Bridge"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 720, height: 520)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildLayout()
        window.addTitlebarAccessoryViewController(LanguageFlags())
        window.center()
        window.setFrameAutosaveName("Browser")
        phone.onStateChange = { [weak self] in self?.phoneChanged() }
        phoneChanged()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) не використовується") }

    // MARK: Вигляд

    private func buildLayout() {
        setUp(backButton, String(localized: "Back"), "chevron.left", #selector(goBack))
        setUp(refreshButton, String(localized: "Refresh"), "arrow.clockwise", #selector(refresh))
        for button in [backButton, refreshButton] {
            button.isBordered = false
            button.contentTintColor = Theme.accent
        }
        pathLabel.font = .systemFont(ofSize: 14, weight: .medium)
        pathLabel.lineBreakMode = .byTruncatingHead
        pathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        [backButton, pathLabel, NSView(), refreshButton].forEach(navigationBar.addArrangedSubview)

        banner.stringValue = String(localized: "The phone transfers only photos, so other files may be missing. To see everything, tap the USB notification on the phone and choose “File transfer” or “File transfer / Android Auto”.")

        buildTable()
        buildHint()

        setUp(downloadButton, String(localized: "Copy to Mac…"), "arrow.down.to.line", #selector(download))
        setUp(uploadButton, String(localized: "Copy to phone…"), "arrow.up.to.line", #selector(upload))
        setUp(folderButton, String(localized: "New folder"), "folder.badge.plus", #selector(createFolder))
        setUp(renameButton, String(localized: "Rename"), "pencil", #selector(renameSelected))
        setUp(deleteButton, String(localized: "Delete"), "trash", #selector(deleteSelected))
        for button in [downloadButton, uploadButton] {
            button.bezelColor = Theme.river
            button.controlSize = .large
        }
        for button in [folderButton, renameButton, deleteButton] {
            button.isBordered = false
            button.controlSize = .large
        }
        actionBar.spacing = 14
        [downloadButton, uploadButton, folderButton, renameButton, NSView(), deleteButton]
            .forEach(actionBar.addArrangedSubview)

        progressLabel.lineBreakMode = .byTruncatingMiddle
        progressLabel.setContentHuggingPriority(.init(1), for: .horizontal)
        progressLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setUp(cancelButton, String(localized: "Cancel"), nil, #selector(cancelTransfer))
        [progressLabel, progressIndicator, cancelButton].forEach(progressBar.addArrangedSubview)

        let root = NSStackView(views: [navigationBar, banner, scroll, hintView, actionBar, progressBar])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 14, left: 24, bottom: 18, right: 24)
        let content = NSView()
        for view in [header, root] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            view.leadingAnchor.constraint(equalTo: content.leadingAnchor).isActive = true
            view.trailingAnchor.constraint(equalTo: content.trailingAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: content.topAnchor),
            root.topAnchor.constraint(equalTo: header.bottomAnchor),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window?.contentView = content
        for view in root.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -48).isActive = true
        }
    }

    private func buildTable() {
        for (id, title, width) in [("name", String(localized: "Name"), 460), ("size", String(localized: "Size"), 110), ("date", String(localized: "Modified"), 150)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title
            column.width = CGFloat(width)
            table.addTableColumn(column)
        }
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.allowsMultipleSelection = true
        table.style = .fullWidth
        table.backgroundColor = .clear
        table.rowHeight = 34
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openClicked)
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
    }

    private func buildHint() {
        setUp(retryButton, String(localized: "Try again"), "arrow.clockwise", #selector(retry))
        hintView.orientation = .vertical
        hintView.alignment = .leading
        hintView.spacing = 28
        hintView.edgeInsets = NSEdgeInsets(top: 20, left: 0, bottom: 20, right: 0)
        hintView.setHuggingPriority(.init(1), for: .vertical)
        [steps, retryButton, NSView()].forEach(hintView.addArrangedSubview)
    }

    private func setUp(_ button: NSButton, _ title: String, _ symbol: String?, _ action: Selector) {
        button.title = title
        button.bezelStyle = .rounded
        button.target = self
        button.action = action
        if let symbol {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            button.imagePosition = .imageLeading
        }
    }

    // MARK: Стан

    private func phoneChanged() {
        let state = phone.state
        let hint = state.hint
        header.bridge.hasPhone = state != .disconnected
        header.bridge.isOpenForFiles = state.showsFiles
        steps.show(reason: hint.reason, steps: hint.steps, color: hint.color)
        retryButton.isHidden = !hint.canRetry

        if !state.showsFiles {
            path = []
            rows = []
            table.reloadData()
        } else if path.isEmpty, rows.isEmpty {
            openRoot()
        }
        updateControls()
    }

    private func updateControls() {
        let showsFiles = phone.state.showsFiles
        let isIdle = showsFiles && !isLoading && job == nil
        let objects = selectedObjects
        [navigationBar, scroll, actionBar].forEach { $0.isHidden = !showsFiles }
        hintView.isHidden = showsFiles
        banner.isHidden = phone.state != .photosOnly
        progressBar.isHidden = job == nil

        backButton.isEnabled = isIdle && path.count > (phone.storages.count > 1 ? 0 : 1)
        refreshButton.isEnabled = isIdle
        downloadButton.isEnabled = isIdle && !objects.isEmpty
        uploadButton.isEnabled = isIdle && !path.isEmpty && phone.supports(.sendObject)
        folderButton.isEnabled = isIdle && !path.isEmpty && phone.supports(.sendObjectInfo)
        renameButton.isEnabled = isIdle && objects.count == 1 && phone.supports(.setObjectPropValue)
        deleteButton.isEnabled = isIdle && !objects.isEmpty && phone.supports(.deleteObject)
        table.isEnabled = isIdle

        let names = path.map(\.name).joined(separator: " › ")
        pathLabel.stringValue = isLoading ? String(localized: "\(names)  (loading…)") : names
        let storage = phone.storages.first { $0.id == path.last?.storage } ?? phone.storages.first
        let space = storage.map { String(localized: "\(Self.size($0.free)) of \(Self.size($0.capacity)) free") }
        let detail = [phone.deviceName, space ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        header.show(title: phone.state.hint.title, detail: detail, color: phone.state.hint.color)
    }

    private static func size(_ bytes: UInt64) -> String {
        Int64(clamping: bytes).formatted(.byteCount(style: .file))
    }

    private var selectedObjects: [MTPObject] {
        table.selectedRowIndexes.compactMap { index in
            if case .object(let object)? = rows.indices.contains(index) ? rows[index] : nil { return object }
            return nil
        }
    }

    // MARK: Перехід між папками

    private func openRoot() {
        if phone.storages.count == 1, let storage = phone.storages.first {
            open([Location(name: storage.name, storage: storage.id, folder: MTPSession.rootFolder)])
        } else {
            open([])
        }
    }

    private func open(_ newPath: [Location]) {
        guard let location = newPath.last else {
            path = []
            rows = phone.storages.map(Row.storage)
            table.reloadData()
            return updateControls()
        }
        isLoading = true
        updateControls()
        phone.perform({ try $0.list(storage: location.storage, parent: location.folder) }) { result in
            self.isLoading = false
            switch result {
            case .success(let objects) where self.phone.state.showsFiles:
                self.path = newPath
                self.rows = objects.sorted(by: Self.foldersFirst).map(Row.object)
                self.table.reloadData()
            case .success: break
            case .failure(let error): self.report(String(localized: "Couldn’t open the folder"), error)
            }
            self.updateControls()
        }
    }

    private static func foldersFirst(_ a: MTPObject, _ b: MTPObject) -> Bool {
        if a.isFolder != b.isFolder { return a.isFolder }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    /// Втрату зв'язку вже показує індикатор, окремий діалог потрібен лише для інших помилок.
    private func report(_ title: String, _ error: Error) {
        if let error = error as? MTPError, error.endsSession { return }
        Dialogs.show(title, error.localizedDescription)
    }

    @objc private func openClicked() {
        guard rows.indices.contains(table.clickedRow) else { return }
        switch rows[table.clickedRow] {
        case .storage(let storage):
            open([Location(name: storage.name, storage: storage.id, folder: MTPSession.rootFolder)])
        case .object(let object) where object.isFolder:
            open(path + [Location(name: object.name, storage: object.storage, folder: object.handle)])
        case .object: break
        }
    }

    @objc func goBack() { if backButton.isEnabled { open(path.dropLast()) } }

    @objc func refresh() { if refreshButton.isEnabled { open(path) } }

    @objc private func retry() { phone.retry() }

    // MARK: Зміни на телефоні

    private func change(_ failure: String, _ work: @escaping (MTPSession) throws -> Void) {
        isLoading = true
        updateControls()
        phone.perform(work) { result in
            self.isLoading = false
            if case .failure(let error) = result { self.report(failure, error) }
            self.reload()
        }
    }

    private func reload() {
        guard phone.state.showsFiles else { return updateControls() }
        open(path)
        phone.refreshStorages()
    }

    /// Поки діалог відкритий, телефон міг перепід'єднатися, а старі номери об'єктів — дістатися іншим файлам.
    private func isStillSelected(_ objects: [MTPObject]) -> Bool { selectedObjects == objects }

    /// Android не перевіряє збіг, що відрізняється лише регістром, і перезаписує наявний файл.
    private func isFree(_ name: String, except object: MTPObject? = nil) -> Bool {
        let isTaken = rows.contains { row in
            guard case .object(let other) = row, other != object else { return false }
            return FileTransfer.key(other.name) == FileTransfer.key(name)
        }
        if isTaken { Dialogs.show(String(localized: "This name is taken"), String(localized: "This folder already has “\(name)”.")) }
        return !isTaken
    }

    @objc func createFolder() {
        guard folderButton.isEnabled, let location = path.last,
            let name = Dialogs.askName(String(localized: "New folder"), initial: "", button: String(localized: "Create")),
            path.last == location, isFree(name)
        else { return }
        change(String(localized: "Couldn’t create the folder")) {
            try $0.createFolder(name, storage: location.storage, parent: location.folder)
        }
    }

    @objc func renameSelected() {
        guard renameButton.isEnabled, let object = selectedObjects.first,
            let name = Dialogs.askName(String(localized: "Rename"), initial: object.name, button: String(localized: "Rename")),
            isStillSelected([object]), isFree(name, except: object)
        else { return }
        change(String(localized: "Couldn’t rename")) { try $0.rename(object.handle, to: name) }
    }

    @objc func deleteSelected() {
        let objects = selectedObjects
        guard deleteButton.isEnabled, Dialogs.confirmDelete(objects), isStillSelected(objects) else { return }
        change(String(localized: "Couldn’t delete")) { session in
            for object in objects { try session.delete(object.handle) }
        }
    }

    // MARK: Копіювання

    @objc func download() {
        let objects = selectedObjects
        guard downloadButton.isEnabled else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Copy Here")
        guard panel.runModal() == .OK, let folder = panel.url, isStillSelected(objects) else { return }
        start(toPhone: false) { try $0.download(objects, to: folder) }
    }

    @objc func upload() {
        guard uploadButton.isEnabled else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Copy to Phone")
        guard panel.runModal() == .OK else { return }
        send(panel.urls)
    }

    private func send(_ urls: [URL]) {
        guard let location = path.last else { return }
        start(toPhone: true) { try $0.upload(urls, storage: location.storage, parent: location.folder) }
    }

    private func start(toPhone: Bool, _ work: @escaping (FileTransfer) throws -> [TransferFailure]) {
        let job = beginJob(toPhone: toPhone)
        phone.perform({ try work(job.transfer($0)) }) { result in
            self.endJob()
            switch result {
            case .success(let failures): Dialogs.show(failures)
            case .failure(MTPError.cancelled): break
            case .failure(let error): self.report(String(localized: "Couldn’t copy"), error)
            }
            self.phone.checkConnection()
            self.reload()
        }
    }

    private func beginJob(toPhone: Bool) -> TransferJob {
        header.bridge.transfer = .init(share: 0, toPhone: toPhone)
        let job = TransferJob { [weak self] in self?.show($0) }
        self.job = job
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled], reason: String(localized: "Copying files"))
        progressLabel.stringValue = String(localized: "Preparing to copy…")
        progressIndicator.share = 0
        cancelButton.isEnabled = true
        updateControls()
        return job
    }

    private func endJob() {
        job = nil
        header.bridge.transfer = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        updateControls()
    }

    private func show(_ progress: TransferProgress) {
        let share = progress.totalBytes == 0 ? 0 : Double(progress.doneBytes) / Double(progress.totalBytes)
        progressIndicator.share = share
        header.bridge.transfer?.share = share
        progressLabel.stringValue =
            String(localized: "\(progress.fileIndex) of \(progress.fileCount): \(progress.name) · \(Int(share * 100))%")
    }

    @objc func cancelTransfer() {
        job?.cancel()
        cancelButton.isEnabled = false
        progressLabel.stringValue = String(localized: "Cancelling…")
    }
}

// MARK: - Список

extension BrowserWindowController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { FileRowView() }

    func tableViewSelectionDidChange(_ notification: Notification) { updateControls() }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let column else { return nil }
        let cell = tableView.makeView(withIdentifier: column.identifier, owner: nil) as? NSTableCellView
            ?? Self.makeCell(column.identifier)
        let (name, size, date, icon) = content(rows[row])
        switch column.identifier.rawValue {
        case "name":
            cell.textField?.stringValue = name
            cell.imageView?.image = icon
            cell.imageView?.contentTintColor = size == "—" ? Theme.accent : .secondaryLabelColor
        case "size": cell.textField?.stringValue = size
        default: cell.textField?.stringValue = date
        }
        return cell
    }

    private func content(_ row: Row) -> (String, String, String, NSImage?) {
        switch row {
        case .storage(let storage):
            return (storage.name, Self.size(storage.capacity), "", Theme.symbol("internaldrive", size: 17))
        case .object(let object):
            let symbol = object.isFolder ? "folder.fill" : Theme.fileSymbol(object.name)
            return (
                object.name, object.isFolder ? "—" : Self.size(object.size),
                object.modified?.formatted(date: .numeric, time: .shortened) ?? "—", Theme.symbol(symbol, size: 17)
            )
        }
    }

    private static func makeCell(_ identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = identifier
        let text = NSTextField(labelWithString: "")
        text.lineBreakMode = .byTruncatingMiddle
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [text])
        if identifier.rawValue == "name" {
            let image = NSImageView()
            image.widthAnchor.constraint(equalToConstant: 26).isActive = true
            image.heightAnchor.constraint(equalToConstant: 24).isActive = true
            stack.insertArrangedSubview(image, at: 0)
            cell.imageView = image
        } else {
            text.textColor = .secondaryLabelColor
            text.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        }
        cell.textField = text
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    // MARK: Перетягування

    func tableView(
        _ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
        proposedDropOperation operation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard uploadButton.isEnabled, info.draggingSource as? NSTableView !== tableView else { return [] }
        tableView.setDropRow(-1, dropOperation: .on)
        return .copy
    }

    func tableView(
        _ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
        dropOperation: NSTableView.DropOperation
    ) -> Bool {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
            !urls.isEmpty
        else { return false }
        DispatchQueue.main.async { self.send(urls) }
        return true
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard case .object(let object) = rows[row] else { return nil }
        let type = object.isFolder ? UTType.folder : UTType.data
        let provider = NSFilePromiseProvider(fileType: type.identifier, delegate: self)
        provider.userInfo = object
        return provider
    }
}

extension BrowserWindowController: NSFilePromiseProviderDelegate {
    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue { promiseQueue }

    func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        (try? FileTransfer.localName((provider.userInfo as? MTPObject)?.name ?? "")) ?? String(localized: "Untitled")
    }

    func filePromiseProvider(
        _ provider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (Error?) -> Void
    ) {
        guard let object = provider.userInfo as? MTPObject else { return completionHandler(MTPError.unsupported) }
        let job = DispatchQueue.main.sync { self.job ?? self.beginJob(toPhone: false) }
        var failures: [TransferFailure] = []
        var failure: Error?
        do {
            if job.isCancelled { throw MTPError.cancelled }
            let files = FileManager.default
            let temporary = try files.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
            defer { try? files.removeItem(at: temporary) }
            failures = try phone.performAndWait { try job.transfer($0).download([object], to: temporary) }
            let result = temporary.appendingPathComponent(try FileTransfer.localName(object.name))
            if files.fileExists(atPath: result.path) {
                try files.moveItem(at: result, to: url)
            } else {
                failure = CocoaError(.fileWriteUnknown)
            }
        } catch {
            failure = error
            if error as? MTPError != .cancelled {
                failures.append(TransferFailure(name: object.name, reason: error.localizedDescription))
            }
        }
        completionHandler(failure)
        let isLast = promiseQueue.operationCount <= 1
        DispatchQueue.main.async {
            self.promiseFailures += failures
            guard isLast else { return }
            let failures = self.promiseFailures
            self.promiseFailures = []
            self.endJob()
            self.phone.checkConnection()
            Dialogs.show(failures)
        }
    }
}
