import Foundation
import SpigotKit

/// Reads and writes the installed-cask registry (installed.json).
struct RegistryService: Sendable {
    var cache: CachePaths

    func load() -> [InstalledCaskRecord] {
        InstalledStore.load(cache: cache)
    }
}
