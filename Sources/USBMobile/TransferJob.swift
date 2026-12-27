import Foundation
import USBMobileCore

/// Прапорець скасування, прогрес і відповіді на збіги для одного копіювання.
final class TransferJob {
    private let lock = NSLock()
    private var cancelled = false
    private var answerForAll: ConflictAnswer?
    private var lastReport = Date.distantPast
    private let onProgress: (TransferProgress) -> Void

    init(onProgress: @escaping (TransferProgress) -> Void) {
        self.onProgress = onProgress
    }

    func cancel() { lock.withLock { cancelled = true } }

    var isCancelled: Bool { lock.withLock { cancelled } }

    func transfer(_ session: MTPSession) -> FileTransfer {
        FileTransfer(
            session: session, isCancelled: { self.isCancelled }, onProgress: report, onConflict: resolve)
    }

    private func report(_ progress: TransferProgress) {
        guard Date().timeIntervalSince(lastReport) > 0.1 else { return }
        lastReport = Date()
        DispatchQueue.main.async { self.onProgress(progress) }
    }

    private func resolve(_ name: String) -> ConflictAnswer {
        if let answerForAll { return answerForAll }
        let (answer, forAll) = DispatchQueue.main.sync { Dialogs.resolveConflict(name) }
        if forAll { answerForAll = answer }
        return answer
    }
}
