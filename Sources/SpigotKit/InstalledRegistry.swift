import Foundation

/// One artifact installed for a cask, as recorded at install time.
public struct InstalledArtifactRecord: Codable, Equatable, Sendable {
    public var kind: String
    public var name: String
    public var isExecutable: Bool

    public init(kind: String, name: String, isExecutable: Bool = false) {
        self.kind = kind
        self.name = name
        self.isExecutable = isExecutable
    }
}

/// A cask recorded as installed: the registry entry the GUI's Installed
/// list is built from. Written by `runInstall` (and removed by
/// `runRemove`) for both the CLI and the GUI, so tracking stays in sync
/// whichever frontend performed the install.
public struct InstalledCaskRecord: Codable, Equatable, Sendable {
    public var token: String
    public var name: [String]
    public var desc: String?
    public var version: String?
    public var installedAt: Date
    public var artifacts: [InstalledArtifactRecord]

    public init(
        token: String,
        name: [String],
        desc: String? = nil,
        version: String? = nil,
        installedAt: Date,
        artifacts: [InstalledArtifactRecord]
    ) {
        self.token = token
        self.name = name
        self.desc = desc
        self.version = version
        self.installedAt = installedAt
        self.artifacts = artifacts
    }

    /// The friendly name shown first in listings (falling back to the token).
    public var friendlyName: String { name.first ?? token }
}

/// Persistence for the installed-cask registry at
/// `~/.local/share/spigot/installed.json` (inside the Spigot prefix, so
/// `spigot clean` — which only deletes `~/.cache/spigot` — keeps it).
public enum InstalledStore {
    public static func registryURL(cache: CachePaths) -> URL {
        URL(fileURLWithPath: joinPath(cache.spigotPrefix, "installed.json"))
    }

    /// All recorded casks, sorted by token. A missing or unreadable
    /// registry reads as empty (e.g. installs made before tracking).
    public static func load(cache: CachePaths) -> [InstalledCaskRecord] {
        guard let data = try? Data(contentsOf: registryURL(cache: cache)) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([InstalledCaskRecord].self, from: data)) ?? []
    }

    /// Writes the registry atomically, creating the prefix if needed.
    /// Failures are swallowed: tracking must never fail an install.
    public static func save(_ records: [InstalledCaskRecord], cache: CachePaths) {
        ensureDirectory(cache.spigotPrefix)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(records) else { return }
        try? data.write(to: registryURL(cache: cache), options: [.atomic])
    }

    /// Records (or replaces) a cask's entry from its successful install
    /// outcomes. No-ops when nothing succeeded.
    public static func recordInstalled(
        token: String,
        cask: Cask,
        outcomes: [ArtifactOutcome],
        cache: CachePaths,
        date: Date = Date()
    ) {
        let succeeded = outcomes.filter(\.succeeded)
        guard !succeeded.isEmpty else { return }
        var records = load(cache: cache).filter { $0.token != token }
        records.append(InstalledCaskRecord(
            token: token,
            name: cask.name,
            desc: cask.desc,
            version: cask.version,
            installedAt: date,
            artifacts: succeeded.map {
                InstalledArtifactRecord(kind: $0.kind, name: $0.name, isExecutable: $0.isExecutable)
            }
        ))
        records.sort { $0.token < $1.token }
        save(records, cache: cache)
    }

    /// The tokens of all recorded casks, for membership checks such as
    /// marking installed rows in search/info output. Load the set
    /// once and test against it, rather than calling isInstalled per row.
    public static func installedTokens(cache: CachePaths) -> Set<String> {
        Set(load(cache: cache).map { $0.token })
    }

    /// Whether a cask is recorded as installed.
    public static func isInstalled(token: String, cache: CachePaths) -> Bool {
        load(cache: cache).contains { $0.token == token }
    }

    /// Removes a cask's entry (after a successful removal).
    public static func deregister(token: String, cache: CachePaths) {
        var records = load(cache: cache)
        records.removeAll { $0.token == token }
        save(records, cache: cache)
    }
}
