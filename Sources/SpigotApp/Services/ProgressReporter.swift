import Foundation
import SpigotKit

/// Progress sink for installs/removals: forwards the library's messages
/// to the model, which maps them onto GUI stages. Bursts of download
/// callbacks are coalesced into at most one pending main-queue delivery,
/// so a fast download can't flood the main actor.
final class GUIReporter: SpigotKit.ProgressReporting, @unchecked Sendable {
    private let lock = NSLock()
    private var message = ""
    private var progressText: String?
    private var flushScheduled = false
    var onUpdate: (@Sendable (_ message: String, _ progressText: String?) -> Void)?

    func setMessage(_ message: String) {
        lock.lock()
        self.message = message
        lock.unlock()
        scheduleFlush()
    }

    func setProgressText(_ progressText: String?) {
        lock.lock()
        self.progressText = progressText
        lock.unlock()
        scheduleFlush()
    }

    private func scheduleFlush() {
        lock.lock()
        if flushScheduled {
            lock.unlock()
            return
        }
        flushScheduled = true
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            lock.lock()
            let message = self.message
            let progress = self.progressText
            flushScheduled = false
            lock.unlock()
            onUpdate?(message, progress)
        }
    }

    func renderNow() {}
    func pause() {}
    func resume() {}
}
