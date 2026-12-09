import Foundation

/// ANSI formatting helpers, matching the `fb`/`fitalic`/`fr` functions in the
/// original Bash script. The escapes are emitted unconditionally, whether or
/// not stdout is a terminal (the Bash version behaved the same way).
enum Format {
    static let bold = "\u{1B}[1m"
    static let italic = "\u{1B}[3m"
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
