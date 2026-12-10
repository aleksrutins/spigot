import Foundation
import SpigotKit

/// Renders one spinner line — a rotating frame, a progress message and,
/// during downloads, a `[###---] 42%` bar — on standard error while an
/// install is in progress, then erases it so the final summary (printed on
/// standard output by the caller) replaces it.
///
/// The spinner only animates when stderr is a terminal; when output is
/// piped or redirected it stays silent and callers still update their
/// messages, so piped runs produce just the final summary. It can be
/// paused around subprocesses that need the terminal for themselves
/// (`sudo` password prompts, `git clone` progress).
public final class Spinner: @unchecked Sendable {
    static let frames = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]

    private let lock = NSLock()
    private var message: String
    private var progressText: String?
    private var frameIndex = 0
    private var thread: Thread?
    private var finished: DispatchSemaphore?

    /// Whether this spinner animates (stderr is a terminal).
    public let isEnabled: Bool


    public init(message: String = "") {
        self.message = message
        self.isEnabled = isatty(STDERR_FILENO) == 1
    }

    /// Starts the animation thread (no-op when disabled or already running).
    public func start() {
        guard isEnabled else { return }

        lock.lock()
        guard thread == nil else {
            lock.unlock()
            return
        }
        let finished = DispatchSemaphore(value: 0)
        self.finished = finished
        let newThread = Thread { [weak self] in
            guard let self else {
                finished.signal()
                return
            }
            while self.isRunning {
                self.render()
                Thread.sleep(forTimeInterval: 0.08)
            }
            finished.signal()
        }
        thread = newThread
        lock.unlock()

        newThread.start()
    }

    /// Stops the spinner and erases its line.
    public func stop() {
        stopThread(clearLine: true)
    }

    /// Stops the spinner (erasing its line) so a subprocess can use the
    /// terminal; `resume()` restarts it with the current message.
    public func pause() {
        stopThread(clearLine: true)
    }

    public func resume() {
        start()
    }

    private var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return thread != nil
    }

    private func stopThread(clearLine: Bool) {
        lock.lock()
        let thread = self.thread
        let finished = self.finished
        self.thread = nil
        self.finished = nil
        lock.unlock()

        guard thread != nil, let finished else { return }
        finished.wait()
        if clearLine {
            stderrWrite("\r\u{1B}[K")
        }
    }

    public func setMessage(_ message: String) {
        lock.lock()
        self.message = message
        lock.unlock()
    }

    public func setProgressText(_ progressText: String?) {
        lock.lock()
        self.progressText = progressText
        lock.unlock()
    }

    /// Renders the current frame immediately, for state changes that are
    /// worth showing even if the next animation tick would miss them
    /// (e.g. the download bar reaching 100%).
    public func renderNow() {
        guard isEnabled, isRunning else { return }
        render()
    }

    private var terminalWidth: Int {
        Int(ProcessInfo.processInfo.environment["COLUMNS"] ?? "") ?? 80
    }

    private func render() {
        lock.lock()
        let frame = Spinner.frames[frameIndex % Spinner.frames.count]
        frameIndex += 1
        let message = self.message
        let progressText = self.progressText
        lock.unlock()

        let line = spinnerLine(
            frame: frame,
            message: message,
            progressText: progressText,
            terminalWidth: terminalWidth
        )
        stderrWrite("\r\u{1B}[K\(line)")
    }
}

/// Builds one spinner line, truncating the message (with an ellipsis) so
/// the frame and the progress bar always fit within `terminalWidth`:
/// `⠋ Downloading https://… [####------] 42%`.
func spinnerLine(
    frame: String,
    message: String,
    progressText: String?,
    terminalWidth: Int
) -> String {
    let suffix = progressText.map { " \($0)" } ?? ""
    let budget = max(10, terminalWidth - frame.count - suffix.count - 2)
    var truncated = message
    if truncated.count > budget {
        truncated = String(truncated.prefix(max(0, budget - 1))) + "…"
    }
    return "\(frame) \(truncated)\(suffix)"
}

extension Spinner: SpigotKit.ProgressReporting {}
