import Foundation
import USBMobileCore

/// Тримає з'єднання з телефоном. Властивості змінюються на головному потоці, `session` живе лише в `queue`.
final class PhoneController {
    private(set) var state = PhoneState.disconnected
    private(set) var deviceName = ""
    private(set) var storages: [MTPStorage] = []
    private(set) var operations: Set<UInt16> = []
    var onStateChange: (() -> Void)?

    private let queue = DispatchQueue(label: "usb-mobile.mtp")
    private let monitor = USBMonitor()
    private var session: MTPSession?
    private var link = PhoneLink.none
    private var generation = 0

    func supports(_ operation: MTPOperation) -> Bool { operations.contains(operation.rawValue) }

    func start() {
        monitor.onChange = { [weak self] in self?.update(detectLink($0)) }
        monitor.start()
    }

    func retry() {
        connect(detectLink(USBMonitor.devices()))
    }

    /// Виконує роботу в черзі телефона, результат повертає на головний потік.
    func perform<T>(
        _ work: @escaping (MTPSession) throws -> T, completion: @escaping (Result<T, Error>) -> Void
    ) {
        let generation = generation
        queue.async {
            let result = Result<T, Error> {
                guard let session = self.session else { throw MTPError.connectionLost }
                return try work(session)
            }
            DispatchQueue.main.async {
                if case .failure(let error as MTPError) = result, error.endsSession { self.fail(error, generation) }
                completion(result)
            }
        }
    }

    /// Те саме для фонового потоку, що чекає на результат.
    func performAndWait<T>(_ work: (MTPSession) throws -> T) throws -> T {
        try queue.sync {
            guard let session else { throw MTPError.connectionLost }
            return try work(session)
        }
    }

    func refreshStorages() {
        perform({ try $0.storages() }) { result in
            guard case .success(let storages) = result, !storages.isEmpty else { return }
            self.storages = storages
            self.onStateChange?()
        }
    }

    /// Копіювання повертає помилки списком, тому обрив зв'язку перевіряється окремо.
    func checkConnection() {
        perform({ try $0.storages() }) { _ in }
    }

    func disconnect(completion: @escaping () -> Void) {
        queue.async {
            self.session?.close()
            self.session = nil
            DispatchQueue.main.async(execute: completion)
        }
    }

    private func update(_ link: PhoneLink) {
        if link != self.link { connect(link) }
    }

    private func connect(_ link: PhoneLink) {
        self.link = link
        generation += 1
        storages = []
        deviceName = ""
        queue.async {
            self.session?.close()
            self.session = nil
        }
        switch link {
        case .none: set(.disconnected)
        case .tethering: set(.tethering)
        case .chargingOnly: set(.chargingOnly)
        case .files(let interfaceID, _):
            set(.connecting)
            open(interfaceID)
        }
    }

    private func open(_ interfaceID: UInt64) {
        let generation = generation
        queue.async {
            let result = Result<(MTPDeviceInfo, [MTPStorage]), Error> {
                let transport = try USBTransport(interfaceID: interfaceID)
                do {
                    let session = try MTPSession(transport: transport)
                    self.session = session
                    return (session.info, try session.storages())
                } catch {
                    self.session = nil
                    transport.close()
                    throw error
                }
            }
            DispatchQueue.main.async {
                guard generation == self.generation else { return }
                switch result {
                case .success(let (info, storages)):
                    self.deviceName = "\(info.manufacturer.capitalized) \(info.model)"
                    self.operations = info.operations
                    self.apply(storages)
                case .failure(let error):
                    self.fail(error, generation)
                }
            }
        }
    }

    private func apply(_ storages: [MTPStorage]) {
        self.storages = storages
        guard storages.isEmpty else {
            if case .files(_, let allFiles) = link { set(allFiles ? .ready : .photosOnly) }
            return
        }
        if state != .noAccess { set(.noAccess) }
        waitForAccess()
    }

    private func waitForAccess() {
        let generation = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard generation == self.generation, self.state == .noAccess else { return }
            self.perform({ try $0.storages() }) { result in
                guard generation == self.generation, self.state == .noAccess else { return }
                self.apply((try? result.get()) ?? [])
            }
        }
    }

    private func fail(_ error: Error, _ generation: Int) {
        guard generation == self.generation else { return }
        set(error as? MTPError == .busy ? .busy : .failed(error.localizedDescription))
    }

    private func set(_ state: PhoneState) {
        self.state = state
        onStateChange?()
    }
}
