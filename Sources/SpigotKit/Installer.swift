import CoreText
import CryptoKit
import Darwin
import Foundation

/// Paths of the cache directories under `~/.cache/spigot/`, mirroring the
/// Bash version's `$HOME/.cache/spigot/...` layout. `HOME` is taken from the
/// environment, as Bash used `$HOME` directly.
public struct CachePaths: Sendable {
    public var home: String

    public static func fromEnvironment() -> CachePaths {
        let home = ProcessInfo.processInfo.environment["HOME"]
            ?? FileManager.default.homeDirectoryForCurrentUser.path
        return CachePaths(home: home)
    }

    /// The cache root, `~/.cache/spigot` — what `spigot clean` deletes.
    public var cacheDirectory: String {
        "\(home)/.cache/spigot"
    }

    /// The Spigot prefix under `~/.local/share/spigot`, used in place of
    /// Homebrew's prefix: `$HOMEBREW_PREFIX/bin/herdr-app` in an artifact
    /// target installs to `~/.local/share/spigot/bin/herdr-app`.
    public var spigotPrefix: String {
        "\(home)/.local/share/spigot"
    }

    func downloadDirectory(for caskName: String) -> String {
        joinPath(joinPath(cacheDirectory, "dl"), caskName)
    }

    func extractDirectory(for caskName: String) -> String {
        joinPath(joinPath(cacheDirectory, "extract"), caskName)
    }

    func mountDirectory(for caskName: String) -> String {
        joinPath(joinPath(cacheDirectory, "mnt"), caskName)
    }

    /// The path a download is saved to, creating the download directory
    /// first — the equivalent of the Bash `download_file_out` helper.
    func downloadFilePath(for caskName: String, urlString: String) -> String {
        let directory = downloadDirectory(for: caskName)
        ensureDirectory(directory)
        return joinPath(directory, downloadFileName(fromURL: urlString))
    }
}

/// A cooperative cancellation flag for long-running installs/removals,
/// used by the GUI's Cancel button. Checked between download progress
/// callbacks and between artifacts; a running subprocess is not killed.
public final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    public init() {}

    public func cancel() {
        lock.lock()
        flag = true
        lock.unlock()
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }
}

/// Absolute paths of the privileged system tools installation still
/// shells out to. Copying/extraction are in-process (copyfile/libarchive);
/// what remains here needs admin rights or a private framework.
public enum SystemTool {
    public static let hdiutil = "/usr/bin/hdiutil"
    public static let installer = "/usr/sbin/installer"
    public static let sudo = "/usr/bin/sudo"
    public static let git = "/usr/bin/git"
    public static let pkgutil = "/usr/sbin/pkgutil"
    public static let osascript = "/usr/bin/osascript"
}

@discardableResult
func removePathIfExists(_ path: String) -> Bool {
    try? FileManager.default.removeItem(atPath: path)
    return !FileManager.default.fileExists(atPath: path)
}

@discardableResult
func ensureDirectory(_ path: String) -> Bool {
    try? FileManager.default.createDirectory(
        atPath: path,
        withIntermediateDirectories: true
    )
    return FileManager.default.fileExists(atPath: path)
}

enum ProcessStdin {
    case inherit
    case nullDevice
    /// Bytes written to the process's stdin before it starts (used to answer
    /// any `hdiutil` license-agreement prompt, like Bash's `yes |`).
    case data(Data)
}

/// Runs a system tool synchronously and returns its exit status (1 if the
/// process could not be started or did not exit normally).
@discardableResult
func runProcess(
    _ executable: String,
    arguments: [String],
    stdin: ProcessStdin = .inherit,
    stdoutToNull: Bool = false,
    stderrToNull: Bool = false
) -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments

    var stdinPipe: Pipe?
    switch stdin {
    case .inherit:
        break
    case .nullDevice:
        process.standardInput = FileHandle.nullDevice
    case .data(let data):
        // Buffer the input before starting the process so writing it can
        // never block or race with the process exiting. The data used here
        // (repeated "y" answers) is far smaller than a pipe buffer.
        let pipe = Pipe()
        stdinPipe = pipe
        process.standardInput = pipe
        try? pipe.fileHandleForWriting.write(contentsOf: data)
        try? pipe.fileHandleForWriting.close()
    }

    if stdoutToNull {
        process.standardOutput = FileHandle.nullDevice
    }
    if stderrToNull {
        process.standardError = FileHandle.nullDevice
    }

    do {
        try process.run()
    } catch {
        return 1
    }
    _ = stdinPipe
    process.waitUntilExit()
    return process.terminationReason == .exit ? process.terminationStatus : 1
}

/// Runs a tool while capturing everything it writes to stdout (stderr is
/// inherited, so errors remain visible). Output may be arbitrarily large:
/// it is drained on a background queue while the process runs, so a full
/// pipe buffer can never deadlock the pair.
func runProcessCapturingStdout(
    _ executable: String,
    arguments: [String]
) -> (status: Int32, stdout: Data) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments

    let pipe = Pipe()
    process.standardOutput = pipe

    do {
        try process.run()
    } catch {
        return (1, Data())
    }

    // Close our copy of the write end so the reader sees EOF when the
    // process exits.
    try? pipe.fileHandleForWriting.close()

    final class DataBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Data()

        func set(_ data: Data) {
            lock.lock()
            value = data
            lock.unlock()
        }

        func get() -> Data {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    let box = DataBox()
    let drained = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
        box.set((try? pipe.fileHandleForReading.readToEnd()) ?? Data())
        drained.signal()
    }

    process.waitUntilExit()
    drained.wait()

    let status = process.terminationReason == .exit ? process.terminationStatus : 1
    return (status, box.get())
}

/// The arguments for running a command through sudo without ever letting
/// sudo prompt: authentication happens separately (see
/// ensureSudoCredentials), so -n makes an expired credential cache fail
/// fast instead of hanging on a prompt nobody can answer.
func sudoNonInteractiveArguments(_ executable: String, _ arguments: [String]) -> [String] {
    ["-n", executable] + arguments
}

/// A password collected by spigot itself, handed to sudo on stdin for one
/// validation run. The empty prompt keeps sudo from printing a second
/// Password line next to the one spigot already showed.
func sudoStdinValidationArguments() -> [String] {
    ["-S", "-p", "", "-v"]
}

/// Where a sudo password came from — or why there is none. cancelled
/// (EOF/empty at a prompt that did appear) is kept distinct from
/// unavailable (no way to ask) so a terminal user who bailed out is not
/// then surprised by a graphical dialog.
enum PasswordPromptResult: Equatable {
    case password(Data)
    case cancelled
    case unavailable
}

/// Drops one trailing newline (and a CR before it) from password input
/// read off a tty or printed by the dialog helper. Nothing else is
/// trimmed: passwords may contain spaces, including trailing ones.
func strippedPasswordData(_ raw: Data) -> Data {
    var bytes = [UInt8](raw)
    if bytes.last == 0x0A {
        bytes.removeLast()
        if bytes.last == 0x0D {
            bytes.removeLast()
        }
    }
    return Data(bytes)
}

/// Terminal state to restore if the process is interrupted at the
/// password prompt, so Ctrl-C there cannot leave echo disabled.
nonisolated(unsafe) private var passwordPromptTerminal: (fd: Int32, original: termios)?

private func restorePasswordPromptTerminalOnSignal(_ signalNumber: Int32) {
    if let terminal = passwordPromptTerminal {
        var original = terminal.original
        _ = tcsetattr(terminal.fd, TCSANOW, &original)
    }
    _exit(128 + signalNumber)
}

/// Reads a password from the controlling terminal (/dev/tty), in this
/// process. Reading it here — instead of letting a sudo child read its
/// tty — is the point: Process puts each child in its own process group,
/// background relative to the terminal, so a sudo child's read from
/// /dev/tty is stopped by SIGTTIN before a keystroke can reach it and
/// the install hangs at an unanswerable prompt. Spigot itself is in the
/// shell's foreground group, so it can read normally. Opening /dev/tty
/// directly also works when stdin/stdout were redirected.
func readPasswordFromControllingTerminal() -> PasswordPromptResult {
    let fd = open("/dev/tty", O_RDWR)
    guard fd >= 0 else { return .unavailable }
    defer { close(fd) }

    var original = termios()
    guard tcgetattr(fd, &original) == 0 else { return .unavailable }

    let prompt = "spigot needs administrator privileges to continue.\nPassword: "
    _ = prompt.withCString { write(fd, $0, strlen($0)) }

    passwordPromptTerminal = (fd, original)
    let previousInterrupt = signal(SIGINT, restorePasswordPromptTerminalOnSignal)
    let previousTerminate = signal(SIGTERM, restorePasswordPromptTerminalOnSignal)
    defer {
        passwordPromptTerminal = nil
        _ = signal(SIGINT, previousInterrupt)
        _ = signal(SIGTERM, previousTerminate)
    }

    var noEcho = original
    noEcho.c_lflag &= ~UInt(ECHO) & ~UInt(ECHONL)
    guard tcsetattr(fd, TCSANOW, &noEcho) == 0 else { return .unavailable }

    // Canonical mode stays on, so line editing (backspace etc.) is the
    // terminal's; echo is the only thing disabled, as with sudo itself.
    var raw = Data()
    while true {
        var byte: UInt8 = 0
        let count = read(fd, &byte, 1)
        if count == 0 {
            break // EOF (Ctrl-D)
        }
        if count < 0 {
            if errno == EINTR { continue }
            break
        }
        if byte == 0x0A {
            raw.append(byte)
            break
        }
        if raw.count < 4096 {
            raw.append(byte)
        }
    }

    var restored = original
    _ = tcsetattr(fd, TCSANOW, &restored)
    _ = "\n".withCString { write(fd, $0, strlen($0)) }

    let password = strippedPasswordData(raw)
    return raw.isEmpty ? .cancelled : .password(password)
}

/// Asks for the password graphically: an osascript hidden-answer dialog
/// in the user's GUI session. This is the fallback for processes with no
/// controlling terminal — the GUI app launched from Finder above all —
/// where a terminal prompt cannot be shown at all. It needs no text
/// interpolation (the message is fixed), so script quoting cannot be
/// broken by a password or a path. Cancel/error yields unavailable;
/// an empty answer yields cancelled.
func readPasswordFromGraphicalDialog() -> PasswordPromptResult {
    let script = """
        set theResponse to display dialog "Spigot needs your password to continue with administrator privileges." default answer "" with hidden answer buttons {"Cancel", "OK"} default button "OK" cancel button "Cancel"
        return text returned of theResponse
        """
    let result = runProcessCapturingStdout(SystemTool.osascript, arguments: ["-e", script])
    guard result.status == 0 else { return .unavailable }
    let password = strippedPasswordData(result.stdout)
    return password.isEmpty ? .cancelled : .password(password)
}

/// Collects a sudo password: from /dev/tty when this process has a
/// controlling terminal, otherwise from a graphical dialog. A terminal
/// that answered with EOF (cancelled) does not fall through to the
/// dialog — the user was asked and declined there already.
func obtainSudoPassword() -> PasswordPromptResult {
    let terminalResult = readPasswordFromControllingTerminal()
    switch terminalResult {
    case .password, .cancelled:
        return terminalResult
    case .unavailable:
        return readPasswordFromGraphicalDialog()
    }
}

/// True when sudo's credential cache already covers us, so no prompt of
/// any kind is needed. -n guarantees this check itself never prompts.
func sudoCredentialsValid() -> Bool {
    runProcess(
        SystemTool.sudo,
        arguments: ["-n", "true"],
        stdin: .nullDevice,
        stdoutToNull: true,
        stderrToNull: true
    ) == 0
}

/// Validates (and caches, per sudo's timestamp rules) a collected
/// password by feeding it to sudo -v on stdin.
func validateSudoPassword(_ password: Data) -> Bool {
    var input = password
    input.append(0x0A)
    return runProcess(
        SystemTool.sudo,
        arguments: sudoStdinValidationArguments(),
        stdin: .data(input)
    ) == 0
}

/// Makes sure sudo will run commands without prompting, prompting the
/// user — terminal or graphical dialog — only when the credential cache
/// does not already cover us. An explicitly configured SUDO_ASKPASS
/// helper is honoured first, via sudo's own -A support. Returns false
/// (without ever waiting on an unanswerable prompt) when no password
/// could be collected or sudo rejected it.
func ensureSudoCredentials() -> Bool {
    if sudoCredentialsValid() {
        return true
    }
    if ProcessInfo.processInfo.environment["SUDO_ASKPASS"]?.isEmpty == false {
        return runProcess(SystemTool.sudo, arguments: ["-A", "-v"], stdin: .nullDevice) == 0
    }
    switch obtainSudoPassword() {
    case .password(let password):
        return validateSudoPassword(password)
    case .cancelled, .unavailable:
        return false
    }
}

/// Runs a command through sudo, authenticating first with
/// ensureSudoCredentials() and then invoking sudo with -n, so the
/// command itself owns its stdin/stdout exactly as the caller specified
/// (a pkg installer on /dev/null, a script on its canned input, ...)
/// while sudo never waits for a password. The reporter is paused for
/// the whole operation so a terminal prompt — or a graphical dialog —
/// is not fought by the CLI spinner. Returns 1 without running anything
/// when authentication fails or is unavailable.
@discardableResult
func runPrivileged(
    _ executable: String,
    arguments: [String],
    stdin: ProcessStdin = .inherit,
    stdoutToNull: Bool = false,
    stderrToNull: Bool = false,
    reporter: (any ProgressReporting)? = nil
) -> Int32 {
    reporter?.pause()
    defer { reporter?.resume() }
    guard ensureSudoCredentials() else { return 1 }
    return runProcess(
        SystemTool.sudo,
        arguments: sudoNonInteractiveArguments(executable, arguments),
        stdin: stdin,
        stdoutToNull: stdoutToNull,
        stderrToNull: stderrToNull
    )
}

/// Streaming SHA-256 hex digest of a file (the equivalent of
/// `shasum -a 256`), computed with CryptoKit.
func sha256Hex(ofFileAt url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }

    var hasher = SHA256()
    while true {
        let chunk = try handle.read(upToCount: 1 << 20)
        guard let chunk, !chunk.isEmpty else { break }
        hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}

/// Renders one download-progress update: `[####------] 42%` when the size
/// is known, or a byte count when it isn't (chunked responses, redirects).
/// Shown at the end of the spinner line while a download is in flight.
func downloadProgressBar(totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) -> String {
    if totalBytesExpectedToWrite > 0 {
        let percent = min(100, max(0, Int(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) * 100)))
        let width = 20
        let filled = percent * width / 100
        let bar = String(repeating: "#", count: filled) + String(repeating: "-", count: width - filled)
        return "[\(bar)] \(percent)%"
    }
    let formatted: String
    if totalBytesWritten < 1024 {
        formatted = "\(totalBytesWritten) B"
    } else if totalBytesWritten < 1024 * 1024 {
        formatted = "\(totalBytesWritten / 1024) KB"
    } else {
        formatted = String(format: "%.1f MB", Double(totalBytesWritten) / 1_048_576)
    }
    return formatted
}

/// Downloads `url` to `destination`, reporting each progress change through
/// `onProgress`. Follows redirects (the default for download tasks) and
/// throws on any transport error; HTTP status is left for the caller to check.
func downloadWithProgress(
    from url: URL,
    to destination: URL,
    onProgress: ((String) -> Void)? = nil,
    cancellation: CancellationFlag? = nil
) async throws -> URLResponse {
    let delegate = DownloadProgressDelegate(destination: destination)
    delegate.onProgress = onProgress
    delegate.cancellation = cancellation
    let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)

    // The delegate retains the session and the task for the whole
    // download (see DownloadProgressDelegate). With only weak/local
    // references the session could be deallocated mid-download, silently
    // dropping didCompleteWithError and leaving the continuation
    // (and the caller) suspended forever.
    delegate.retainSession(session)
    return try await withCheckedThrowingContinuation { continuation in
        delegate.setContinuation(continuation)
        let task = session.downloadTask(with: url)
        delegate.retainTask(task)
        task.resume()
    }
}

/// `URLSessionDownloadDelegate` backing `downloadWithProgress`. URLSession
/// calls these methods on its own serial delegate queue, while the
/// continuation is installed from the caller's context, so shared state is
/// guarded by a lock.
final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URLResponse, Error>?
    private var moveError: Error?
    private var lastProgressText: String?
    private var progressFinished = false

    /// Called (on the URLSession delegate queue) whenever the rendered
    /// progress text changes.
    var onProgress: ((String) -> Void)?
    var cancellation: CancellationFlag?

    // Strong references, set before the task starts and cleared when it
    // completes. The session's delegate is retained by the session, so
    // the delegate retaining the session is a deliberate cycle that is
    // broken in didCompleteWithError via finishTasksAndInvalidate.
    private var retainedSession: URLSession?
    private var retainedTask: URLSessionDownloadTask?

    func retainSession(_ session: URLSession) {
        lock.lock()
        retainedSession = session
        lock.unlock()
    }

    func retainTask(_ task: URLSessionDownloadTask) {
        lock.lock()
        retainedTask = task
        lock.unlock()
    }

    private func releaseRetentions() {
        lock.lock()
        retainedTask = nil
        retainedSession = nil
        lock.unlock()
    }

    /// The live download task, for cancellation. Reads under the lock so
    /// it is safe to call from the delegate queue while retaining.
    private var task: URLSessionDownloadTask? {
        lock.lock()
        defer { lock.unlock() }
        return retainedTask
    }

    init(destination: URL) {
        self.destination = destination
    }

    func setContinuation(_ continuation: CheckedContinuation<URLResponse, Error>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        if cancellation?.isCancelled == true { task?.cancel() }
        let text = downloadProgressBar(
            totalBytesWritten: totalBytesWritten,
            totalBytesExpectedToWrite: totalBytesExpectedToWrite
        )
        lock.lock()
        let shouldReport = text != lastProgressText && !progressFinished
        if shouldReport {
            lastProgressText = text
        }
        lock.unlock()
        if shouldReport {
            onProgress?(text)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // The temporary file is only valid inside this callback, so move it
        // to its destination now.
        do {
            removePathIfExists(destination.path)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            lock.lock()
            moveError = error
            lock.unlock()
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        let moveError = self.moveError
        progressFinished = true
        lock.unlock()

        session.finishTasksAndInvalidate()
        releaseRetentions()

        guard let continuation else { return }
        if let moveError {
            continuation.resume(throwing: moveError)
        } else if let error {
            continuation.resume(throwing: error)
        } else if let response = task.response {
            continuation.resume(returning: response)
        } else {
            continuation.resume(throwing: URLError(.badServerResponse))
        }
    }
}

/// Downloads a cask file into the cache and verifies its checksum,
/// reporting progress through `reporter` when one is supplied.
/// Returns the path of the downloaded file.
public func downloadCask(
    caskName: String,
    urlString: String,
    sha256: String?,
    cache: CachePaths,
    reporter: (any ProgressReporting)? = nil,
    cancellation: CancellationFlag? = nil
) async throws -> String {
    let downloadOut = cache.downloadFilePath(for: caskName, urlString: urlString)

    reporter?.setMessage("Downloading \(urlString)")
    reporter?.setProgressText(nil)
    guard let url = URL(string: urlString) else {
        throw SpigotError.downloadFailed
    }

    do {
        let response = try await downloadWithProgress(
            from: url,
            to: URL(fileURLWithPath: downloadOut),
            onProgress: { reporter?.setProgressText($0) },
            cancellation: cancellation
        )
        guard
            let httpResponse = response as? HTTPURLResponse,
            (200..<300).contains(httpResponse.statusCode)
        else {
            removePathIfExists(downloadOut)
            throw SpigotError.downloadFailed
        }
    } catch let error as SpigotError {
        throw error
    } catch {
        removePathIfExists(downloadOut)
        if cancellation?.isCancelled == true { throw SpigotError.cancelled }
        throw SpigotError.downloadFailed
    }

    reporter?.setMessage("Checking signature...")
    // The download is complete; show the finished bar while the checksum
    // is verified (and render it now so the 100% frame isn't missed).
    reporter?.setProgressText("[####################] 100%")
    reporter?.renderNow()

    // As in the Bash version, the download happens before the checksum is
    // even consulted, so a `no_check` cask is downloaded and then refused.
    if sha256 == "no_check" {
        throw SpigotError.noChecksum
    }

    let expected = (sha256 ?? "").lowercased()
    let actual = try? sha256Hex(ofFileAt: URL(fileURLWithPath: downloadOut))
    guard !expected.isEmpty, actual == expected else {
        throw SpigotError.checksumMismatch
    }
    return downloadOut
}

/// Copies a file or bundle (app, font, plugin, ...) into place with
/// `ditto`, which preserves symlinks, extended attributes, resource forks
/// and permissions. A plain `cp -r` can flatten framework symlinks or merge
/// into an old copy, either of which can break code signing ("app is
/// damaged"). The new copy is staged first so a failed copy can't leave
/// you with nothing installed.
///
/// The staged copy (`<name>.spigot-new`) lives in `stagingDirectory`
/// inside the cache, *not* next to the destination: a staged `.app`
/// sitting in `/Applications` gets registered by LaunchServices, and
/// that ghost registration (`X.app.spigot-new`) lingers in its database
/// — showing up as a phantom app — long after the stage is renamed into
/// place. The stage is also always cleaned up on failure, and a
/// destination that can't be removed as the current user (root-owned
/// installs) is retried with `sudo rm`.
func installByCopying(
    source: String,
    destination: String,
    stagingDirectory: String,
    reporter: (any ProgressReporting)? = nil
) -> Int32 {
    let parent = (destination as NSString).deletingLastPathComponent
    if !parent.isEmpty {
        ensureDirectory(parent)
    }
    ensureDirectory(stagingDirectory)

    let stage = joinPath(stagingDirectory, pathBaseName(destination) + ".spigot-new")

    removePathIfExists(stage)
    guard copyPathRecursively(from: source, to: stage) else {
        removePathIfExists(stage)
        return 1
    }
    removePathIfExists(destination)
    if FileManager.default.fileExists(atPath: destination) {
        let rmStatus = runPrivileged("rm", arguments: ["-rf", "--", destination], reporter: reporter)
        guard rmStatus == 0, !FileManager.default.fileExists(atPath: destination) else {
            removePathIfExists(stage)
            return 1
        }
    }
    do {
        try FileManager.default.moveItem(atPath: stage, toPath: destination)
        return 0
    } catch {
        removePathIfExists(stage)
        return 1
    }
}

func installApp(
    source: String,
    destination: String,
    stagingDirectory: String,
    reporter: (any ProgressReporting)? = nil
) -> Int32 {
    installByCopying(source: source, destination: destination, stagingDirectory: stagingDirectory, reporter: reporter)
}

/// Removes an existing file or symlink at `path` (never a directory)
/// so a link or wrapper can be put in its place. Returns false when a
/// directory is in the way.
func removeExistingNonDirectory(_ path: String) -> Bool {
    if (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil {
        removePathIfExists(path)
        return true
    }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
        return true
    }
    if isDirectory.boolValue {
        return false
    }
    removePathIfExists(path)
    return true
}

/// Installs a symlink at `destination` pointing to `source`, as Homebrew
/// does for `binary`/`manpage`/completion artifacts that live inside an
/// installed app. A source under `/Applications` may not exist yet when
/// the link is created (the `app` artifact may come later in the list),
/// so a dangling link into the app directory is tolerated; a missing
/// source anywhere else is a failure.
func installByLinking(source: String, destination: String) -> Int32 {
    if !FileManager.default.fileExists(atPath: source),
       !source.hasPrefix("/Applications/") {
        return 1
    }

    let parent = (destination as NSString).deletingLastPathComponent
    if !parent.isEmpty {
        ensureDirectory(parent)
    }
    guard removeExistingNonDirectory(destination) else {
        return 1
    }
    do {
        try FileManager.default.createSymbolicLink(atPath: destination, withDestinationPath: source)
        return 0
    } catch {
        return 1
    }
}

/// Writes a `command_wrapper` shell script to its destination, executable.
func installCommandWrapper(_ plan: CommandWrapperPlan) -> Int32 {
    let destination = plan.destinationPath
    let parent = (destination as NSString).deletingLastPathComponent
    if !parent.isEmpty {
        ensureDirectory(parent)
    }
    guard removeExistingNonDirectory(destination) else {
        return 1
    }
    do {
        try Data(plan.script.utf8).write(to: URL(fileURLWithPath: destination))
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: destination
        )
        return 0
    } catch {
        return 1
    }
}

/// Registers a font file with fontd at user scope so it becomes available
/// (e.g. in Font Book and app font menus) without needing a rescan or a
/// relaunch. Best effort: failure (already registered, no GUI session,
/// invalid file) is ignored by callers — the file is still installed in
/// `~/Library/Fonts`, which fontd rescans eventually.
@discardableResult
func registerFont(at path: String) -> Bool {
    var error: Unmanaged<CFError>?
    let registered = CTFontManagerRegisterFontsForURL(
        URL(fileURLWithPath: path) as CFURL,
        .user,
        &error
    )
    return registered
}

/// Unregisters a font file from fontd at user scope (the counterpart of
/// `registerFont`, used by `remove`). Best effort; result ignored.
@discardableResult
func unregisterFont(at path: String) -> Bool {
    var error: Unmanaged<CFError>?
    return CTFontManagerUnregisterFontsForURL(
        URL(fileURLWithPath: path) as CFURL,
        .user,
        &error
    )
}

/// Runs a cask's `installer` script artifact, via sudo when it asks for it.
func runInstallerScript(
    _ plan: InstallerScriptPlan,
    reporter: (any ProgressReporting)? = nil
) -> Int32 {
    let stdin: ProcessStdin = plan.inputData.map { ProcessStdin.data($0) } ?? .inherit
    if plan.useSudo {
        // Authentication is settled before sudo runs (and never reads
        // the script's stdin), so the canned input reaches the script.
        return runPrivileged(
            plan.executablePath,
            arguments: plan.arguments,
            stdin: stdin,
            stderrToNull: plan.suppressStderr,
            reporter: reporter
        )
    }
    return runProcess(
        plan.executablePath,
        arguments: plan.arguments,
        stdin: stdin,
        stderrToNull: plan.suppressStderr
    )
}

/// Runs each generated-completion command and writes its output to the
/// completion destination for its shell. Returns one exit status per
/// command, in the same order.
func installCompletions(_ commands: [CompletionCommand]) -> [Int32] {
    commands.map { command -> Int32 in
        let result = runProcessCapturingStdout(command.executablePath, arguments: command.arguments)
        guard result.status == 0, !result.stdout.isEmpty else {
            return 1
        }

        let destination = command.destinationPath
        let parent = (destination as NSString).deletingLastPathComponent
        if !parent.isEmpty {
            ensureDirectory(parent)
        }
        guard removeExistingNonDirectory(destination) else {
            return 1
        }
        do {
            try result.stdout.write(to: URL(fileURLWithPath: destination))
            return 0
        } catch {
            return 1
        }
    }
}

/// Clones a Git download into `destination` (replacing anything there).
/// When only part of the repo is needed, the clone is partial and sparse
/// (`--filter=blob:none --sparse`, then `sparse-checkout set`), so e.g.
/// one family out of `google/fonts` downloads in seconds instead of
/// pulling the whole repository. Servers that reject partial-clone
/// filters fall back to a plain shallow clone. Clone progress/errors are
/// inherited on stderr.
func cloneFromGit(
    _ info: GitDownloadInfo,
    to destination: String,
    sparseDirectories: [String]
) -> Int32 {
    func cloneArguments(sparse: Bool) -> [String] {
        var arguments = ["clone", "--depth", "1"]
        if let branch = info.branch {
            arguments += ["--branch", branch]
        }
        if sparse {
            arguments += ["--filter=blob:none", "--sparse"]
        }
        arguments += [info.url, destination]
        return arguments
    }

    removePathIfExists(destination)

    let sparse = !sparseDirectories.isEmpty
    var status = runProcess(SystemTool.git, arguments: cloneArguments(sparse: sparse))

    if status == 0, sparse {
        status = runProcess(
            SystemTool.git,
            arguments: ["-C", destination, "sparse-checkout", "set"] + sparseDirectories
        )
    }

    if status != 0, sparse {
        removePathIfExists(destination)
        status = runProcess(SystemTool.git, arguments: cloneArguments(sparse: false))
    }

    if status == 0, let revision = info.revision {
        status = runProcess(SystemTool.git, arguments: ["-C", destination, "checkout", revision])
        if status != 0 {
            _ = runProcess(
                SystemTool.git,
                arguments: ["-C", destination, "fetch", "--depth", "1", "origin", revision]
            )
            status = runProcess(SystemTool.git, arguments: ["-C", destination, "checkout", "FETCH_HEAD"])
        }
    }

    return status
}

/// The result of installing one artifact, reported in the summary list
/// printed once installation completes.
public struct ArtifactOutcome: Equatable, Sendable {
    public var kind: String
    public var name: String
    public var succeeded: Bool
    /// Whether the installed artifact is an executable (displayed blue
    /// with a trailing `*`, as in `ls -F` output). Binary and
    /// command-wrapper outcomes are always executables; this flag covers
    /// script installers, whose manual counterparts are not.
    public var isExecutable: Bool = false

    public init(kind: String, name: String, succeeded: Bool, isExecutable: Bool = false) {
        self.kind = kind
        self.name = name
        self.succeeded = succeeded
        self.isExecutable = isExecutable
    }
}



/// Extracts (or for .pkg, locates) a downloaded cask and installs each of its
/// artifacts, reporting progress through `reporter`. Returns one outcome per
/// installed (or attempted) artifact for the caller to summarize; throws
/// immediately on extraction/mount/unsupported-download failures.
public func extractAndInstallArtifacts(
    caskName: String,
    urlString: String,
    artifacts: [JSONValue],
    cache: CachePaths,
    gitDownload: GitDownloadInfo? = nil,
    nestedContainers: [String] = [],
    reporter: (any ProgressReporting)? = nil,
    cancellation: CancellationFlag? = nil
) throws -> [ArtifactOutcome] {
    let fileName = downloadFileName(fromURL: urlString)

    var extractOut: String = ""
    var mounted = false
    // Detach a mounted DMG no matter how artifact installation ends.
    defer {
        if mounted {
            runProcess(SystemTool.hdiutil, arguments: ["detach", extractOut, "-quiet"])
        }
    }

    if let gitDownload {
        // Clone (sparsely when only part of the repo is staged) instead of
        // extracting a downloaded file. With an `only_path`, artifact
        // sources are relative to that subdirectory of the clone.
        let cloneDirectory = cache.extractDirectory(for: caskName)
        let sparseDirectories = gitSparseCheckoutDirectories(
            in: artifacts,
            onlyPath: gitDownload.onlyPath
        )
        // `git clone` draws its own progress on stderr; pause the spinner
        // so the two don't garble each other.
        reporter?.pause()
        let cloneStatus = cloneFromGit(gitDownload, to: cloneDirectory, sparseDirectories: sparseDirectories)
        reporter?.resume()
        guard cloneStatus == 0 else {
            throw SpigotError.extractionFailed(fileName)
        }
        extractOut = gitDownload.onlyPath.map { joinPath(cloneDirectory, $0) } ?? cloneDirectory
    } else {
        let downloadOut = cache.downloadFilePath(for: caskName, urlString: urlString)
        guard let format = downloadFormat(fileName: fileName, fileURL: URL(fileURLWithPath: downloadOut)) else {
            throw SpigotError.unsupportedDownload(fileName)
        }

        switch format {
        case .zip, .tarGzip, .tarXz:
            extractOut = cache.extractDirectory(for: caskName)
            removePathIfExists(extractOut)
            ensureDirectory(extractOut)
            // In-process via libarchive (zip seeks natively; tar.gz/tar.xz
            // via the gzip/xz filters); hardened against path/link escapes.
            guard ArchiveExtractor.extract(archivePath: downloadOut, to: extractOut) else {
                throw SpigotError.extractionFailed(fileName)
            }
        case .dmg:
            extractOut = cache.mountDirectory(for: caskName)
            ensureDirectory(extractOut)
            // Mount at a path we choose (volume names often differ from the file
            // name). The piped "y" answers handle any license agreement prompt,
            // like Bash's `yes | hdiutil attach ...`.
            let answers = Data(String(repeating: "y\n", count: 1000).utf8)
            let status = runProcess(
                SystemTool.hdiutil,
                arguments: ["attach", "-nobrowse", "-readonly", "-mountpoint", extractOut, downloadOut],
                stdin: .data(answers),
                stdoutToNull: true,
                stderrToNull: true
            )
            guard status == 0 else {
                throw SpigotError.mountFailed(fileName)
            }
            mounted = true
        case .pkg:
            // The download itself is the installer.
            extractOut = (downloadOut as NSString).deletingLastPathComponent
        }

        // A declared nested container (Steam's zip wraps a
        // `SteamMacBootstrapper.tar.gz` holding Steam.app) means the
        // artifacts live in a container inside the download: extract or
        // mount it and install from there instead.
        for nestedName in nestedContainers {
            let nestedBaseName = pathBaseName(nestedName)
            let nestedPath = joinPath(extractOut, nestedName)
            guard FileManager.default.fileExists(atPath: nestedPath),
                  let nestedFormat = downloadFormat(fileName: nestedBaseName, fileURL: URL(fileURLWithPath: nestedPath))
            else {
                throw SpigotError.extractionFailed(nestedBaseName)
            }
            switch nestedFormat {
            case .zip, .tarGzip, .tarXz:
                // A mounted DMG is read-only, so a nested archive inside
                // one is extracted to the (writable) extraction directory
                // and the DMG detached; otherwise extract in place.
                let destination = mounted ? cache.extractDirectory(for: caskName) : extractOut
                let previousMount = mounted ? extractOut : nil
                if mounted {
                    removePathIfExists(destination)
                    ensureDirectory(destination)
                }
                guard ArchiveExtractor.extract(archivePath: nestedPath, to: destination) else {
                    throw SpigotError.extractionFailed(nestedBaseName)
                }
                if let previousMount {
                    runProcess(SystemTool.hdiutil, arguments: ["detach", previousMount, "-quiet"])
                    mounted = false
                }
                extractOut = destination
            case .dmg:
                if mounted {
                    runProcess(SystemTool.hdiutil, arguments: ["detach", extractOut, "-quiet"])
                    mounted = false
                }
                let mountPoint = cache.mountDirectory(for: caskName)
                ensureDirectory(mountPoint)
                let answers = Data(String(repeating: "y\n", count: 1000).utf8)
                let status = runProcess(
                    SystemTool.hdiutil,
                    arguments: ["attach", "-nobrowse", "-readonly", "-mountpoint", mountPoint, nestedPath],
                    stdin: .data(answers),
                    stdoutToNull: true,
                    stderrToNull: true
                )
                guard status == 0 else {
                    throw SpigotError.mountFailed(nestedBaseName)
                }
                extractOut = mountPoint
                mounted = true
            case .pkg:
                // An installer package nested in the download: the pkg
                // artifact locates it under `extractOut` as-is.
                break
            }
        }
    }

    let artifactPaths = ArtifactPaths(
        extractDirectory: extractOut,
        caskName: caskName,
        home: cache.home,
        spigotPrefix: cache.spigotPrefix
    )

    var outcomes: [ArtifactOutcome] = []

    for artifact in artifacts {
        if cancellation?.isCancelled == true { throw SpigotError.cancelled }
        let kind = artifactKind(artifact)
        if isSilentArtifactKind(kind) {
            continue
        }

        switch kind {
        case "pkg":
            let packageFile = pkgFile(from: artifact) ?? ""
            reporter?.setMessage("Installing pkg \(packageFile)")
            // runPrivileged authenticates first (terminal prompt in the
            // CLI, graphical dialog in the GUI) and then runs installer
            // via sudo -n, so installer's /dev/null stdin is fine.
            let status = runPrivileged(
                SystemTool.installer,
                arguments: ["-pkg", joinPath(extractOut, packageFile), "-target", "/"],
                stdin: .nullDevice,
                stdoutToNull: true,
                reporter: reporter
            )
            outcomes.append(ArtifactOutcome(
                kind: kind,
                name: pathBaseName(packageFile),
                succeeded: status == 0
            ))
        case "app":
            guard let plan = appInstallPlan(from: artifact) else {
                outcomes.append(ArtifactOutcome(kind: kind, name: appNames(in: [artifact]).first ?? artifact.jsonString(), succeeded: false))
                break
            }
            reporter?.setMessage("Installing app \(plan.destinationName)")
            let status = installApp(
                source: joinPath(extractOut, plan.source),
                destination: joinPath("/Applications", plan.destinationName),
                stagingDirectory: joinPath(cache.cacheDirectory, "staging"),
                reporter: reporter
            )
            outcomes.append(ArtifactOutcome(kind: kind, name: plan.destinationName, succeeded: status == 0))
        case "binary", "manpage", "bash_completion", "zsh_completion", "fish_completion",
             "font", "suite", "qlplugin", "prefpane", "screen_saver", "service",
             "dictionary", "keyboard_layout", "input_method", "colorpicker",
             "audio_unit_plugin", "vst_plugin", "vst3_plugin", "app_image", "artifact":
            guard let plan = genericArtifactPlan(from: artifact, paths: artifactPaths) else {
                outcomes.append(ArtifactOutcome(kind: kind, name: artifact.jsonString(), succeeded: false))
                break
            }
            let artifactName = pathBaseName(plan.destinationPath)
            reporter?.setMessage("Installing \(kind) \(artifactName)")
            let status = plan.action == .link
                ? installByLinking(source: plan.sourcePath, destination: plan.destinationPath)
                : installByCopying(
                    source: plan.sourcePath,
                    destination: plan.destinationPath,
                    stagingDirectory: joinPath(cache.cacheDirectory, "staging"),
                    reporter: reporter
                )
            if kind == "font", status == 0 {
                // Copying a font into ~/Library/Fonts is not always enough
                // for fontd/Font Book to pick it up, so register it
                // explicitly, as Font Book does when it installs a font.
                registerFont(at: plan.destinationPath)
            }
            outcomes.append(ArtifactOutcome(kind: kind, name: artifactName, succeeded: status == 0, isExecutable: kind == "binary"))
        case "command_wrapper":
            guard let plan = commandWrapperPlan(from: artifact, paths: artifactPaths) else {
                outcomes.append(ArtifactOutcome(kind: kind, name: artifact.jsonString(), succeeded: false))
                break
            }
            reporter?.setMessage("Installing command_wrapper \(plan.name)")
            let status = installCommandWrapper(plan)
            outcomes.append(ArtifactOutcome(kind: kind, name: plan.name, succeeded: status == 0, isExecutable: true))
        case "installer":
            if let plan = installerScriptPlan(from: artifact, paths: artifactPaths) {
                let installerName = pathBaseName(plan.executablePath)
                reporter?.setMessage("Installing installer \(installerName)")
                // Installer scripts may prompt or print substantial output
                // of their own; give them the terminal.
                reporter?.pause()
                let status = runInstallerScript(plan, reporter: reporter)
                reporter?.resume()
                outcomes.append(ArtifactOutcome(kind: kind, name: installerName, succeeded: status == 0, isExecutable: true))
            } else {
                // Manual installers can't be driven automatically.
                let manualName = artifact.asObject?["installer"]?.asArray?.first?.asObject?["manual"]?.asString
                outcomes.append(ArtifactOutcome(kind: kind, name: manualName ?? artifact.jsonString(), succeeded: false))
            }
        case "generate_completions_from_executable":
            if let commands = generateCompletionsPlan(from: artifact, paths: artifactPaths) {
                let sourceDisplay = artifact.asObject?[kind]?.asArray?.first?.asString ?? kind
                reporter?.setMessage("Generating completions for \(sourceDisplay)")
                let statuses = installCompletions(commands)
                for (command, status) in zip(commands, statuses) {
                    outcomes.append(ArtifactOutcome(
                        kind: kind,
                        name: pathBaseName(command.destinationPath),
                        succeeded: status == 0
                    ))
                }
            } else {
                outcomes.append(ArtifactOutcome(kind: kind, name: artifact.jsonString(), succeeded: false))
            }
        default:
            outcomes.append(ArtifactOutcome(kind: kind, name: artifact.jsonString(), succeeded: false))
        }
    }

    return outcomes
}

/// Removes whatever is installed at `path` (a file, bundle or symlink;
/// symlinks are unlinked, never followed). Missing paths count as
/// success, so removal is idempotent. Root-owned installs that the
/// current user cannot delete are retried with `sudo rm -rf`.
func removeInstalledPath(_ path: String, home: String, reporter: (any ProgressReporting)? = nil) -> Int32 {
    let protectedPaths: Set<String> = ["/", "/Applications", "/Library", home]
    guard path.hasPrefix("/"), !protectedPaths.contains(path) else { return 1 }
    guard pathExistsForRemoval(path) else { return 0 }

    do {
        try FileManager.default.removeItem(atPath: path)
        return 0
    } catch {
        return runPrivileged("rm", arguments: ["-rf", "--", path], reporter: reporter)
    }
}

func pathExistsForRemoval(_ path: String) -> Bool {
    FileManager.default.fileExists(atPath: path)
        || (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil
}

/// Expands a path pattern (which may contain `*`/`?`/`[` glob components,
/// as uninstall `delete`/`trash` paths often do) against the filesystem,
/// after variable expansion. Non-glob paths return themselves.
func expandGlobPath(_ rawPath: String, paths: ArtifactPaths) -> [String] {
    let expanded = paths.expandPath(rawPath)
    guard expanded.contains("*") || expanded.contains("?") || expanded.contains("[") else {
        return [expanded]
    }

    var bases = ["/"]
    for component in expanded.split(separator: "/", omittingEmptySubsequences: true).map(String.init) {
        if component.contains("*") || component.contains("?") || component.contains("[") {
            var next: [String] = []
            for base in bases {
                guard let entries = try? FileManager.default.contentsOfDirectory(atPath: base) else { continue }
                for entry in entries.sorted() where fnmatch(component, entry, 0) == 0 {
                    next.append(joinPath(base, entry))
                }
            }
            bases = next
        } else {
            bases = bases.map { joinPath($0, component) }
        }
        if bases.isEmpty { break }
    }
    return bases
}

/// Removes a cask's installed artifacts in reverse declaration order
/// (so e.g. binaries linking into an app go away before the app), then
/// the file-removal directives of its `uninstall` stanza (`pkgutil`
/// receipts not already forgotten via a `pkg` artifact, `delete` paths
/// removed, `trash` paths moved to the Trash). `zap` preferences and
/// process directives (`quit`, `launchctl`, ...) are left alone.
/// Returns one outcome per artifact/directive attempted, for the
/// caller's summary list.
public func removeDeclaredArtifacts(
    caskName: String,
    artifacts: [JSONValue],
    cache: CachePaths,
    reporter: (any ProgressReporting)? = nil,
    cancellation: CancellationFlag? = nil
) -> [ArtifactOutcome] {
    let paths = ArtifactPaths(
        extractDirectory: cache.extractDirectory(for: caskName),
        caskName: caskName,
        home: cache.home,
        spigotPrefix: cache.spigotPrefix
    )
    let pkgutilIDs = uninstallPkgutilIDs(in: artifacts)
    var forgottenIDs = Set<String>()
    var outcomes: [ArtifactOutcome] = []

    func forgetPkgutilIDs(_ ids: [String]) -> [Bool] {
        var results: [Bool] = []
        for id in ids {
            forgottenIDs.insert(id)
            results.append(
                runPrivileged(SystemTool.pkgutil, arguments: ["--forget", id], stdoutToNull: true, reporter: reporter) == 0
            )
        }
        return results
    }

    for artifact in artifacts.reversed() {
        if cancellation?.isCancelled == true { break }
        let kind = artifactKind(artifact)
        if isSilentArtifactKind(kind) {
            continue
        }

        switch kind {
        case "pkg":
            let packageFile = pkgFile(from: artifact) ?? ""
            let name = pathBaseName(packageFile)
            reporter?.setMessage("Removing pkg \(name)")
            // A pkg's payload is removed by forgetting its receipts; the
            // identifiers come from the cask's uninstall stanza.
            let results = forgetPkgutilIDs(pkgutilIDs)
            outcomes.append(ArtifactOutcome(
                kind: kind,
                name: name,
                succeeded: !results.isEmpty && results.allSatisfy { $0 }
            ))
        case "app":
            guard let plan = appInstallPlan(from: artifact) else {
                outcomes.append(ArtifactOutcome(kind: kind, name: appNames(in: [artifact]).first ?? artifact.jsonString(), succeeded: false))
                break
            }
            reporter?.setMessage("Removing app \(plan.destinationName)")
            let status = removeInstalledPath(
                joinPath("/Applications", plan.destinationName),
                home: cache.home,
                reporter: reporter
            )
            outcomes.append(ArtifactOutcome(kind: kind, name: plan.destinationName, succeeded: status == 0))
        case "binary", "manpage", "bash_completion", "zsh_completion", "fish_completion",
             "font", "suite", "qlplugin", "prefpane", "screen_saver", "service",
             "dictionary", "keyboard_layout", "input_method", "colorpicker",
             "audio_unit_plugin", "vst_plugin", "vst3_plugin", "app_image", "artifact":
            guard let plan = genericArtifactPlan(from: artifact, paths: paths) else {
                outcomes.append(ArtifactOutcome(kind: kind, name: artifact.jsonString(), succeeded: false))
                break
            }
            let name = pathBaseName(plan.destinationPath)
            reporter?.setMessage("Removing \(kind) \(name)")
            if kind == "font" {
                unregisterFont(at: plan.destinationPath)
            }
            let status = removeInstalledPath(plan.destinationPath, home: cache.home, reporter: reporter)
            outcomes.append(ArtifactOutcome(kind: kind, name: name, succeeded: status == 0, isExecutable: kind == "binary"))
        case "command_wrapper":
            guard let plan = commandWrapperPlan(from: artifact, paths: paths) else {
                outcomes.append(ArtifactOutcome(kind: kind, name: artifact.jsonString(), succeeded: false))
                break
            }
            reporter?.setMessage("Removing command_wrapper \(plan.name)")
            let status = removeInstalledPath(plan.destinationPath, home: cache.home, reporter: reporter)
            outcomes.append(ArtifactOutcome(kind: kind, name: plan.name, succeeded: status == 0, isExecutable: true))
        case "installer":
            // What an installer script/manual install put on disk is not
            // declared by the artifact itself; any files it installed are
            // covered by the uninstall stanza's delete/trash lists below.
            let scriptPlan = installerScriptPlan(from: artifact, paths: paths)
            let manualName = artifact.asObject?["installer"]?.asArray?.first?.asObject?["manual"]?.asString
            let name = manualName.map(pathBaseName)
                ?? scriptPlan.map { pathBaseName($0.executablePath) }
                ?? artifact.jsonString()
            outcomes.append(ArtifactOutcome(kind: kind, name: name, succeeded: false, isExecutable: scriptPlan != nil))
        case "generate_completions_from_executable":
            guard let commands = generateCompletionsPlan(from: artifact, paths: paths) else {
                outcomes.append(ArtifactOutcome(kind: kind, name: artifact.jsonString(), succeeded: false))
                break
            }
            for command in commands {
                let name = pathBaseName(command.destinationPath)
                reporter?.setMessage("Removing \(kind) \(name)")
                let status = removeInstalledPath(command.destinationPath, home: cache.home, reporter: reporter)
                outcomes.append(ArtifactOutcome(kind: kind, name: name, succeeded: status == 0))
            }
        default:
            if let target = artifact.asObject?["target"]?.asString {
                let destination = paths.expandPath(target)
                let name = pathBaseName(destination)
                reporter?.setMessage("Removing \(kind) \(name)")
                let status = removeInstalledPath(destination, home: cache.home, reporter: reporter)
                outcomes.append(ArtifactOutcome(kind: kind, name: name, succeeded: status == 0))
            } else {
                outcomes.append(ArtifactOutcome(kind: kind, name: artifact.jsonString(), succeeded: false))
            }
        }
    }

    // Package receipts the `pkg` handling above didn't already forget.
    let remainingIDs = pkgutilIDs.filter { !forgottenIDs.contains($0) }
    if !remainingIDs.isEmpty {
        reporter?.setMessage("Forgetting pkgutil receipts")
        for (id, succeeded) in zip(remainingIDs, forgetPkgutilIDs(remainingIDs)) {
            outcomes.append(ArtifactOutcome(kind: "uninstall", name: id, succeeded: succeeded))
        }
    }

    for rawPath in uninstallDirectiveStrings(in: artifacts, key: "delete") {
        for path in expandGlobPath(rawPath, paths: paths) where pathExistsForRemoval(path) {
            let name = pathBaseName(path)
            reporter?.setMessage("Removing uninstall \(name)")
            let status = removeInstalledPath(path, home: cache.home, reporter: reporter)
            outcomes.append(ArtifactOutcome(kind: "uninstall", name: name, succeeded: status == 0))
        }
    }

    for rawPath in uninstallDirectiveStrings(in: artifacts, key: "trash") {
        for path in expandGlobPath(rawPath, paths: paths) where pathExistsForRemoval(path) {
            let name = pathBaseName(path)
            reporter?.setMessage("Removing uninstall \(name)")
            let status: Int32
            do {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                status = 0
            } catch {
                status = removeInstalledPath(path, home: cache.home, reporter: reporter)
            }
            outcomes.append(ArtifactOutcome(kind: "uninstall", name: name, succeeded: status == 0))
        }
    }

    return outcomes
}

/// Deletes the whole cache directory (`~/.cache/spigot`). Installed
/// artifacts and the Spigot prefix are not cache and are left alone.
/// Returns whether the cache is gone afterwards.
@discardableResult
public func runClean(cache: CachePaths, reporter: (any ProgressReporting)? = nil) -> Bool {
    reporter?.setMessage("Deleting cache...")
    return removePathIfExists(cache.cacheDirectory)
}
