import Foundation
import Testing
@testable import SpigotKit

private func tempCache() -> CachePaths {
    let home = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-registry-tests-\(UUID().uuidString)").path
    return CachePaths(home: home)
}

@Test func installedStoreRoundTripsAndReplaces() {
    let cache = tempCache()
    defer { try? FileManager.default.removeItem(atPath: cache.home) }
    #expect(InstalledStore.load(cache: cache).isEmpty)

    let cask = Cask(token: "firefox", name: ["Firefox"], desc: "Web browser", version: "143.0.1")
    InstalledStore.recordInstalled(
        token: "firefox", cask: cask,
        outcomes: [
            ArtifactOutcome(kind: "app", name: "Firefox.app", succeeded: true),
            ArtifactOutcome(kind: "binary", name: "broken", succeeded: false),
        ],
        cache: cache,
        date: Date(timeIntervalSince1970: 1_700_000_000)
    )
    var loaded = InstalledStore.load(cache: cache)
    #expect(loaded.count == 1)
    #expect(loaded.first?.friendlyName == "Firefox")
    #expect(loaded.first?.version == "143.0.1")
    #expect(loaded.first?.artifacts.count == 1) // failed outcome filtered out
    #expect(loaded.first?.artifacts.first?.name == "Firefox.app")

    // Re-recording the same token replaces rather than duplicates.
    InstalledStore.recordInstalled(
        token: "firefox", cask: cask,
        outcomes: [ArtifactOutcome(kind: "app", name: "Firefox.app", succeeded: true)],
        cache: cache,
        date: Date(timeIntervalSince1970: 1_700_100_000)
    )
    loaded = InstalledStore.load(cache: cache)
    #expect(loaded.count == 1)
    #expect(loaded.first?.installedAt == Date(timeIntervalSince1970: 1_700_100_000))
}

@Test func installedStoreDeregistersAndIgnoresEmptyOutcomes() {
    let cache = tempCache()
    defer { try? FileManager.default.removeItem(atPath: cache.home) }
    let cask = Cask(token: "stats", name: ["Stats"])

    // Nothing succeeded -> nothing recorded.
    InstalledStore.recordInstalled(
        token: "stats", cask: cask,
        outcomes: [ArtifactOutcome(kind: "app", name: "Stats.app", succeeded: false)],
        cache: cache
    )
    #expect(InstalledStore.load(cache: cache).isEmpty)

    InstalledStore.recordInstalled(
        token: "stats", cask: cask,
        outcomes: [ArtifactOutcome(kind: "app", name: "Stats.app", succeeded: true)],
        cache: cache
    )
    #expect(InstalledStore.load(cache: cache).count == 1)

    InstalledStore.deregister(token: "stats", cache: cache)
    #expect(InstalledStore.load(cache: cache).isEmpty)
}

@Test func installedStoreTokenMembership() {
    let cache = tempCache()
    defer { try? FileManager.default.removeItem(atPath: cache.home) }
    #expect(InstalledStore.installedTokens(cache: cache).isEmpty)
    #expect(!InstalledStore.isInstalled(token: "firefox", cache: cache))

    let firefox = Cask(token: "firefox", name: ["Firefox"])
    InstalledStore.recordInstalled(
        token: "firefox", cask: firefox,
        outcomes: [ArtifactOutcome(kind: "app", name: "Firefox.app", succeeded: true)],
        cache: cache
    )
    #expect(InstalledStore.installedTokens(cache: cache) == ["firefox"])
    #expect(InstalledStore.isInstalled(token: "firefox", cache: cache))
    #expect(!InstalledStore.isInstalled(token: "stats", cache: cache))

    InstalledStore.deregister(token: "firefox", cache: cache)
    #expect(InstalledStore.installedTokens(cache: cache).isEmpty)
    #expect(!InstalledStore.isInstalled(token: "firefox", cache: cache))
}
