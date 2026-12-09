import Foundation

/// ANSI formatting helpers, matching the `fb`/`fitalic`/`fr` functions in the
/// original Bash script. The escapes are emitted unconditionally, whether or
/// not stdout is a terminal (the Bash version behaved the same way).
enum Format {
    static let bold = "\u{1B}[1m"
    static let italic = "\u{1B}[3m"
    static let green = "\u{1B}[32m"
    static let blue = "\u{1B}[34m"
    static let red = "\u{1B}[31m"
    static let reset = "\u{1B}[0m"

    static func boldText(_ text: String) -> String {
        "\(bold)\(text)\(reset)"
    }

    static func italicText(_ text: String) -> String {
        "\(italic)\(text)\(reset)"
    }
}

/// Writes directly to the standard output file handle so output is flushed
/// (and correctly ordered relative to subprocess output) before any external
/// tool such as `sudo installer` runs, and before the process exits.
func stdoutWrite(_ text: String) {
    try? FileHandle.standardOutput.write(contentsOf: Data(text.utf8))
}

func stderrWrite(_ text: String) {
    try? FileHandle.standardError.write(contentsOf: Data(text.utf8))
}

func stdoutLine(_ text: String = "") {
    stdoutWrite(text + "\n")
}

func stderrLine(_ text: String = "") {
    stderrWrite(text + "\n")
}

/// Output fragment without a trailing newline, mirroring Bash's `printf`.
func stdoutFragment(_ text: String) {
    stdoutWrite(text)
}

/// The pixel-free column width of stdout's terminal, falling back to the
/// `COLUMNS` environment variable and then to 80.
func terminalWidth() -> Int {
    var windowSize = winsize()
    if ioctl(STDOUT_FILENO, TIOCGWINSZ, &windowSize) == 0, windowSize.ws_col > 0 {
        return Int(windowSize.ws_col)
    }
    if let columns = Int(ProcessInfo.processInfo.environment["COLUMNS"] ?? ""), columns > 0 {
        return columns
    }
    return 80
}

/// Truncates a string to at most `width` characters, ending with an
/// ellipsis when it had to be cut.
func truncatedToWidth(_ string: String, width: Int) -> String {
    guard width > 0 else { return "" }
    if string.count <= width { return string }
    if width == 1 { return "…" }
    return String(string.prefix(width - 1)) + "…"
}

/// Pads a string on the right with spaces to at least `width` characters.
func paddedToWidth(_ string: String, width: Int) -> String {
    string + String(repeating: " ", count: max(0, width - string.count))
}
