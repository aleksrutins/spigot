import Foundation

/// Renders the `info` output for a cask:
///
///     sourcetree - Atlassian SourceTree
///
///     Graphical client for Git version control
///
///     • Sourcetree.app
///     • stree
///
/// with the token in bold, the description in italics, and one bullet per
/// installed artifact file name (apps in green, executables in blue with a
/// trailing `*`, as in `ls -F` output).
func formatInfo(displayName: String, cask: Cask) -> String {
    var header = Format.boldText(displayName)
    if !cask.name.isEmpty {
        header += " - \(cask.name.joined(separator: ", "))"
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
    boldToken: Bool = true
) -> String {
    let visibleToken = truncatedToWidth(token, width: widths.token)
    let tokenText = boldToken ? Format.boldText(visibleToken) : visibleToken
    let tokenCell = tokenText + String(repeating: " ", count: widths.token - visibleToken.count)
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

/// One search result row (with a trailing newline).
func formatSearchRow(
    token: String,
    name: [String],
    description: String?,
    widths: SearchTableWidths
) -> String {
    searchTableRow(
        token: token,
        name: name.joined(separator: ", "),
        description: description ?? "",
        widths: widths
    ) + "\n"
}

/// Renders a complete search table (header plus all rows). `runSearch`
/// streams the same header/rows incrementally instead of building this.
func formatSearchTable(
    results: [(token: String, cask: Cask)],
    terminalWidth: Int
) -> String {
    guard !results.isEmpty else { return "" }

    let widths = searchTableWidths(
        maxTokenWidth: results.map { $0.token.count }.max() ?? 0,
        terminalWidth: terminalWidth
    )
    return formatSearchHeader(widths)
        + results.map {
            formatSearchRow(token: $0.token, name: $0.cask.name, description: $0.cask.desc, widths: widths)
        }.joined()
}

func runInfo(name: String, api: BrewAPI) async throws {
    let cask = try await api.fetchCask(name)
    stdoutWrite(formatInfo(displayName: name, cask: cask))
}

func runInstall(
    name: String,
    api: BrewAPI,
    cache: CachePaths,
    spinner: Spinner
) async throws -> [ArtifactOutcome] {
    let cask = try await api.fetchCask(name)

    spinner.setMessage("Installing \(cask.name.first ?? cask.token)")

    let urlString = cask.url ?? ""

    // Git downloads (e.g. the Google Fonts casks) are cloned, not fetched
    // as a file: there is no checksum to verify — every Git cask in the
    // tap publishes `no_check` — and, once cloned, the extraction step
    // installs the artifacts straight from the clone.
    if let gitDownload = cask.gitDownload {
        spinner.setMessage("Extracting")
        return try extractAndInstallArtifacts(
            caskName: name,
            urlString: urlString,
            artifacts: cask.artifacts,
            cache: cache,
            gitDownload: gitDownload,
            spinner: spinner
        )
    }

    _ = try await downloadCask(
        caskName: name,
        urlString: urlString,
        sha256: cask.sha256,
        cache: cache,
        spinner: spinner
    )

    spinner.setMessage("Extracting")
    spinner.setProgressText(nil)
    return try extractAndInstallArtifacts(
        caskName: name,
        urlString: urlString,
        artifacts: cask.artifacts,
        cache: cache,
        spinner: spinner
    )
}

func runRemove(
    name: String,
    api: BrewAPI,
    cache: CachePaths,
    spinner: Spinner
) async throws -> [ArtifactOutcome] {
    let cask = try await api.fetchCask(name)
    spinner.setMessage("Removing \(cask.name.first ?? cask.token)")
    return removeDeclaredArtifacts(
        caskName: name,
        artifacts: cask.artifacts,
        cache: cache,
        spinner: spinner
    )
}

func runSearch(query: String, api: BrewAPI) async throws {
    let regex = try compileSearchRegex(query)

    // One list request serves every match: its entries already carry the
    // name and description the table shows, so no per-match fetches (and
    // no waiting on N sequential round-trips) are needed.
    let entries = try await api.fetchCaskSearchEntries()
    let matched = entries.filter { tokenMatches(regex, token: $0.token) }
    guard !matched.isEmpty else { return }

    // Stream the table: print the header as soon as the matched tokens
    // (hence the column widths) are known, then each row as it comes.
    let widths = searchTableWidths(
        maxTokenWidth: matched.map { $0.token.count }.max() ?? 0,
        terminalWidth: terminalWidth()
    )
    stdoutWrite(formatSearchHeader(widths))
    for entry in matched {
        stdoutWrite(formatSearchRow(
            token: entry.token,
            name: entry.name,
            description: entry.desc,
            widths: widths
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
    \(Format.boldText("remove")) \(Format.italicText("<package>"))     Remove a package.
    \(Format.boldText("clean"))                Delete the cache.
    """ + "\n"
}
