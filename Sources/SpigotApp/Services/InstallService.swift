import Foundation
import SpigotKit

/// Runs installs/removals off the main actor. The kit's work blocks on
/// subprocesses (waitUntilExit), hashing and file copies, so it must
/// never run on the main actor.
enum InstallService {
    static func install(
        token: String,
        api: BrewAPI,
        cache: CachePaths,
        reporter: any SpigotKit.ProgressReporting,
        cancellation: CancellationFlag
    ) async throws -> [ArtifactOutcome] {
        try await runInstall(
            name: token,
            api: api,
            cache: cache,
            reporter: reporter,
            cancellation: cancellation
        )
    }

    static func remove(
        token: String,
        api: BrewAPI,
        cache: CachePaths,
        reporter: any SpigotKit.ProgressReporting,
        cancellation: CancellationFlag
    ) async throws -> [ArtifactOutcome] {
        try await Task.detached(priority: .utility) {
            try await runRemove(
                name: token,
                api: api,
                cache: cache,
                reporter: reporter,
                cancellation: cancellation
            )
        }.value
    }
}
