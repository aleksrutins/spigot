import Foundation
import SpigotKit

/// Maps kit errors and progress messages to GUI-facing strings.
enum ErrorFormatting {
    static func message(for error: SpigotError) -> String {
        switch error {
        case .invalidCaskName(let name): "Invalid cask name: \(name)"
        case .caskNotFound(let name): "Cask '\(name)' not found."
        case .downloadFailed: "Download failed."
        case .noChecksum: "This cask doesn't publish a checksum, so spigot won't install it."
        case .checksumMismatch: "Checksum mismatch — the download doesn't match the published SHA-256."
        case .extractionFailed(let file): "Failed to extract \(file)."
        case .mountFailed(let file): "Failed to mount \(file)."
        case .unsupportedDownload(let file): "Sorry! I don't understand downloads named '\(file)'."
        case .cancelled: "Cancelled."
        case .failure(let message): message
        }
    }

    /// Splits a library progress message into a stage label for task
    /// cards: the raw download URL / ASCII bar is noise in the GUI.
    static func taskStageText(from message: String) -> String {
        if message.hasPrefix("Downloading") { return "Downloading" }
        if message.contains("Checking signature") { return "Checking signature" }
        return message
    }
}
