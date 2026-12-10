import Foundation

public func runInstall(
    name: String,
    api: BrewAPI,
    cache: CachePaths,
    reporter: any ProgressReporting,
    cancellation: CancellationFlag? = nil
) async throws -> [ArtifactOutcome] {
    let cask = try await api.fetchCask(name)

    reporter.setMessage("Installing \(cask.name.first ?? cask.token)")

    let urlString = cask.url ?? ""

    // Git downloads (e.g. the Google Fonts casks) are cloned, not fetched
    // as a file: there is no checksum to verify — every Git cask in the
    // tap publishes `no_check` — and, once cloned, the extraction step
    // installs the artifacts straight from the clone.
    if let gitDownload = cask.gitDownload {
        reporter.setMessage("Extracting")
        let outcomes = try extractAndInstallArtifacts(
            caskName: name,
            urlString: urlString,
            artifacts: cask.artifacts,
            cache: cache,
            gitDownload: gitDownload,
            reporter: reporter,
            cancellation: cancellation
        )
        InstalledStore.recordInstalled(token: name, cask: cask, outcomes: outcomes, cache: cache)
        return outcomes
    }

    _ = try await downloadCask(
        caskName: name,
        urlString: urlString,
        sha256: cask.sha256,
        cache: cache,
        reporter: reporter,
        cancellation: cancellation
    )

    reporter.setMessage("Extracting")
    reporter.setProgressText(nil)
    let outcomes = try extractAndInstallArtifacts(
        caskName: name,
        urlString: urlString,
        artifacts: cask.artifacts,
        cache: cache,
        nestedContainers: cask.nestedContainers,
        reporter: reporter,
        cancellation: cancellation
    )
    InstalledStore.recordInstalled(token: name, cask: cask, outcomes: outcomes, cache: cache)
    return outcomes
}


public func runRemove(
    name: String,
    api: BrewAPI,
    cache: CachePaths,
    reporter: any ProgressReporting,
    cancellation: CancellationFlag? = nil
) async throws -> [ArtifactOutcome] {
    let cask = try await api.fetchCask(name)
    reporter.setMessage("Removing \(cask.name.first ?? cask.token)")
    let outcomes = removeDeclaredArtifacts(
        caskName: name,
        artifacts: cask.artifacts,
        cache: cache,
        reporter: reporter,
        cancellation: cancellation
    )
    if cancellation?.isCancelled != true, !outcomes.isEmpty, outcomes.allSatisfy(\.succeeded) {
        InstalledStore.deregister(token: name, cache: cache)
    }
    return outcomes
}

