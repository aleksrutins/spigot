import Foundation
import SpigotKit

/// Prints an error's message to the stream the Bash version used.
public func renderError(_ error: SpigotError) {
    switch error {
    case .invalidCaskName(let name):
        stderrLine("Invalid cask name: \(name)")
    case .caskNotFound(let name):
        stderrLine("Cask '\(name)' not found.")
    case .downloadFailed:
        stdoutLine("\(Format.bold)Download failed.\(Format.reset)")
    case .noChecksum:
        stdoutLine("Checking signature... \(Format.bold)not ok\(Format.reset)")
        stdoutLine("This cask doesn't publish a checksum, so spigot won't install it. Try using Homebrew for this one.")
    case .checksumMismatch:
        stdoutLine("Checking signature... \(Format.bold)not ok\(Format.reset)")
    case .extractionFailed(let fileName):
        stdoutLine(Format.boldText("Failed to extract \(fileName)."))
    case .mountFailed(let fileName):
        stdoutLine(Format.boldText("Failed to mount \(fileName)."))
    case .unsupportedDownload(let fileName):
        stdoutLine(Format.boldText("Sorry! I don't understand downloads named '\(fileName)'. Try using Homebrew for this one."))
    case .failure(let message):
        stderrLine(message)
    case .cancelled:
        stdoutLine("Cancelled.")
    }
}

/// Styles an artifact name for display: app artifacts in green,
/// executables in blue with a trailing `*` (as in `ls -F` output), and
/// everything else uncolored.
func styledArtifactName(
    _ name: String,
    kind: String,
    isExecutable: Bool = false,
    bold: Bool
) -> String {
    let executable = isExecutable || isExecutableArtifactKind(kind)
    let displayName = executable ? name + "*" : name

    var prefix = ""
    if bold {
        prefix += Format.bold
    }
    if kind == "app" {
        prefix += Format.green
    } else if executable {
        prefix += Format.blue
    }
    guard !prefix.isEmpty else { return displayName }
    return prefix + displayName + Format.reset
}

/// One summary line: a green ✓ on install (or green 🗑️ on removal;
/// red ✗ on failure either way) followed by the artifact's name in
/// bold — app artifacts in green, executables in blue with a trailing
/// `*` — e.g. `✓ Herdr.app` on install, `🗑️ herdr-app*` on removal.
public func formatArtifactOutcome(_ outcome: ArtifactOutcome, removing: Bool = false) -> String {
    let symbol: String
    if outcome.succeeded {
        symbol = removing
            ? "\(Format.green)🗑️\(Format.reset)"
            : "\(Format.green)✓\(Format.reset)"
    } else {
        symbol = "\(Format.red)✗\(Format.reset)"
    }
    let name = styledArtifactName(
        outcome.name,
        kind: outcome.kind,
        isExecutable: outcome.isExecutable,
        bold: true
    )
    return "\(symbol) \(name)"
}

func formatInfo(displayName: String, cask: Cask, isInstalled: Bool = false) -> String {
    var header = Format.boldText(displayName)
    if !cask.name.isEmpty {
        header += " - \(cask.name.joined(separator: ", "))"
    }
    if isInstalled {
        header += " \(Format.green)✓ installed\(Format.reset)"
    }

    var lines = [header]

    if let desc = cask.desc, !desc.isEmpty {
        lines += ["", Format.italicText(desc)]
    }

    let entries = artifactFileEntries(in: cask.artifacts)
    if !entries.isEmpty {
        lines += [""] + entries.map {
            "• \(styledArtifactName($0.name, kind: $0.kind, isExecutable: $0.isExecutable, bold: false))"
        }
    }

    return lines.joined(separator: "\n") + "\n"
}

/// Column widths for the search table. Rows are streamed as results
/// arrive, so widths are fixed up front: the token column fits the
/// longest *matched* token (known from the list before any rows),
/// the name column is capped, and the description column takes
/// whatever terminal width remains.

struct SearchTableWidths: Equatable {
    var token: Int
    var name: Int
    var description: Int
}

func searchTableWidths(maxTokenWidth: Int, terminalWidth: Int) -> SearchTableWidths {
    let tokenWidth = max("token".count, maxTokenWidth)
    // Keep at least 11 columns for the description header where possible
    // by shrinking the (capped-at-24) name column on narrow terminals.
    let nameWidth = min(24, max("name".count, terminalWidth - tokenWidth - 4 - "description".count))
    let descriptionWidth = max("description".count, terminalWidth - tokenWidth - nameWidth - 4)
    return SearchTableWidths(token: tokenWidth, name: nameWidth, description: descriptionWidth)
}

private func searchTableRow(
    token: String,
    name: String,
    description: String,
    widths: SearchTableWidths,
    boldToken: Bool = true,
    isInstalled: Bool = false
) -> String {
    // Installed rows carry a green check after the token (the same mark
    // the GUI puts on an installed search row); it counts towards the
    // token column's width.
    let marker = isInstalled ? " \(Format.green)✓\(Format.reset)" : ""
    let markerWidth = isInstalled ? 2 : 0
    let visibleToken = truncatedToWidth(token, width: max(0, widths.token - markerWidth))
    let tokenText = boldToken ? Format.boldText(visibleToken) : visibleToken
    let tokenCell = tokenText + marker + String(
        repeating: " ",
        count: max(0, widths.token - visibleToken.count - markerWidth)
    )
    let nameCell = paddedToWidth(truncatedToWidth(name, width: widths.name), width: widths.name)
    let descriptionCell = truncatedToWidth(description, width: widths.description)
    return "\(tokenCell)  \(nameCell)  \(descriptionCell)"
}

/// The header and separator lines of the search table.
func formatSearchHeader(_ widths: SearchTableWidths) -> String {
    let header = searchTableRow(token: "token", name: "name", description: "description", widths: widths, boldToken: false)
    let separator = [
        String(repeating: "-", count: widths.token),
        String(repeating: "-", count: widths.name),
        String(repeating: "-", count: widths.description),
    ].joined(separator: "  ")
    return header + "\n" + separator + "\n"
}

/// One search result row (with a trailing newline). Installed rows are
/// marked with a green check after the token.
func formatSearchRow(
    token: String,
    name: [String],
    description: String?,
    widths: SearchTableWidths,
    isInstalled: Bool = false
) -> String {
    searchTableRow(
        token: token,
        name: name.joined(separator: ", "),
        description: description ?? "",
        widths: widths,
        isInstalled: isInstalled
    ) + "\n"
}

/// Renders a complete search table (header plus all rows). `runSearch`
/// streams the same header/rows incrementally instead of building this.
/// Tokens in installedTokens get a green check after them.
func formatSearchTable(
    results: [(token: String, cask: Cask)],
    terminalWidth: Int,
    installedTokens: Set<String> = []
) -> String {
    guard !results.isEmpty else { return "" }

    let widths = searchTableWidths(
        maxTokenWidth: results.map {
            $0.token.count + (installedTokens.contains($0.token) ? 2 : 0)
        }.max() ?? 0,
        terminalWidth: terminalWidth
    )
    return formatSearchHeader(widths)
        + results.map {
            formatSearchRow(
                token: $0.token,
                name: $0.cask.name,
                description: $0.cask.desc,
                widths: widths,
                isInstalled: installedTokens.contains($0.token)
            )
        }.joined()
}

/// Column widths for the installed-packages table. Like the search
/// table, widths are fixed up front: the token column fits the longest
/// token, the version column is capped, the name column is capped, and
/// the description column takes whatever terminal width remains.
struct InstalledTableWidths: Equatable {
    var token: Int
    var name: Int
    var version: Int
    var description: Int
}

func installedTableWidths(records: [InstalledCaskRecord], terminalWidth: Int) -> InstalledTableWidths {
    let tokenWidth = max("token".count, records.map { $0.token.count }.max() ?? 0)
    let versionWidth = min(16, max("version".count, records.map { $0.version?.count ?? 0 }.max() ?? 0))
    // Keep at least 11 columns for the description header where possible
    // by shrinking the (capped-at-24) name column on narrow terminals.
    // 6 columns of two-space gaps separate the four columns.
    let nameWidth = min(24, max(4, terminalWidth - tokenWidth - versionWidth - 6 - "description".count))
    let descriptionWidth = max("description".count, terminalWidth - tokenWidth - nameWidth - versionWidth - 6)
    return InstalledTableWidths(token: tokenWidth, name: nameWidth, version: versionWidth, description: descriptionWidth)
}

private func installedTableRow(
    token: String,
    name: String,
    version: String,
    description: String,
    widths: InstalledTableWidths,
    boldToken: Bool = true
) -> String {
    let visibleToken = truncatedToWidth(token, width: widths.token)
    let tokenText = boldToken ? Format.boldText(visibleToken) : visibleToken
    let tokenCell = tokenText + String(repeating: " ", count: max(0, widths.token - visibleToken.count))
    let nameCell = paddedToWidth(truncatedToWidth(name, width: widths.name), width: widths.name)
    let versionCell = paddedToWidth(truncatedToWidth(version, width: widths.version), width: widths.version)
    let descriptionCell = truncatedToWidth(description, width: widths.description)
    return "\(tokenCell)  \(nameCell)  \(versionCell)  \(descriptionCell)"
}

/// Renders the installed-packages table (header plus one row per record).
/// Records are in registry order (sorted by token). Empty input renders
/// as nothing, matching search with no matches.
func formatInstalledTable(records: [InstalledCaskRecord], terminalWidth: Int) -> String {
    guard !records.isEmpty else { return "" }

    let widths = installedTableWidths(records: records, terminalWidth: terminalWidth)
    let header = installedTableRow(token: "token", name: "name", version: "version", description: "description", widths: widths, boldToken: false)
    let separator = [
        String(repeating: "-", count: widths.token),
        String(repeating: "-", count: widths.name),
        String(repeating: "-", count: widths.version),
        String(repeating: "-", count: widths.description),
    ].joined(separator: "  ")
    let rows = records.map { record in
        installedTableRow(
            token: record.token,
            name: record.name.joined(separator: ", "),
            version: record.version ?? "",
            description: record.desc ?? "",
            widths: widths
        ) + "\n"
    }
    return header + "\n" + separator + "\n" + rows.joined()
}

func runInstalled(cache: CachePaths) {
    // The registry alone serves this command: no API fetch, so it works
    // offline and lists exactly what spigot recorded as installed.
    let records = InstalledStore.load(cache: cache)
    stdoutWrite(formatInstalledTable(records: records, terminalWidth: terminalWidth()))
}

func runInfo(name: String, api: BrewAPI, cache: CachePaths) async throws {
    let cask = try await api.fetchCask(name)
    let installedTokens = InstalledStore.installedTokens(cache: cache)
    let isInstalled = installedTokens.contains(cask.token) || installedTokens.contains(name)
    stdoutWrite(formatInfo(displayName: name, cask: cask, isInstalled: isInstalled))
}

func runSearch(query: String, api: BrewAPI, cache: CachePaths) async throws {
    let regex = try compileSearchRegex(query)

    // One list request serves every match: its entries already carry the
    // name and description the table shows, so no per-match fetches (and
    // no waiting on N sequential round-trips) are needed.
    let entries = try await api.fetchCaskSearchEntries()
    let matched = entries.filter { tokenMatches(regex, token: $0.token) }
    guard !matched.isEmpty else { return }

    // Stream the table: print the header as soon as the matched tokens
    // (hence the column widths) are known, then each row as it comes.
    // Installed matches get a green check after their token; the check
    // counts towards the token column width computed here.
    let installedTokens = InstalledStore.installedTokens(cache: cache)
    let widths = searchTableWidths(
        maxTokenWidth: matched.map {
            $0.token.count + (installedTokens.contains($0.token) ? 2 : 0)
        }.max() ?? 0,
        terminalWidth: terminalWidth()
    )
    stdoutWrite(formatSearchHeader(widths))
    for entry in matched {
        stdoutWrite(formatSearchRow(
            token: entry.token,
            name: entry.name,
            description: entry.desc,
            widths: widths,
            isInstalled: installedTokens.contains(entry.token)
        ))
    }
}

/// The help text, with `argv[0]` as the program name in the usage line.
func formatHelp(programName: String) -> String {
    """
    Usage: \(programName) \(Format.boldText("<command>")) \(Format.italicText("[arguments...]"))

    Commands:
    \(Format.boldText("install")) \(Format.italicText("<package>"))    Install a package.
    \(Format.boldText("info")) \(Format.italicText("<package>"))       View info about a package.
    \(Format.boldText("search")) \(Format.italicText("<query>"))       Search for packages by token.
    \(Format.boldText("installed"))            List installed packages.
    \(Format.boldText("remove")) \(Format.italicText("<package>"))     Remove a package.
    \(Format.boldText("clean"))                Delete the cache.
    """ + "\n"
}
