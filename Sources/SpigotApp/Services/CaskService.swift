import Foundation
import SpigotKit

/// Talks to the Homebrew Cask API through SpigotKit.
struct CaskService: Sendable {
    var api = BrewAPI()

    func searchEntries() async throws -> [CaskSearchEntry] {
        try await api.fetchCaskSearchEntries()
    }

    func cask(token: String) async throws -> Cask {
        try await api.fetchCask(token)
    }

    func filter(entries: [CaskSearchEntry], query: String) throws -> [CaskSearchEntry] {
        let regex = try compileSearchRegex(query)
        return entries.filter { tokenMatches(regex, token: $0.token) }
    }
}
