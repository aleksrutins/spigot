import Foundation

/// Renders the `info` output for a cask:
///
///     <name>
///     ----
///     Names: Mozilla Firefox
///     Description: Web browser
///     Apps:
///     - Firefox.app
func formatInfo(displayName: String, cask: Cask) -> String {
    var output = ""
    output += "\(displayName)\n"
    output += "----\n"
    output += "\(Format.bold)Names:\(Format.reset) \(cask.name.joined(separator: ", "))\n"
    output += "\(Format.bold)Description:\(Format.reset) \(cask.desc ?? "")\n"
    output += "\(Format.bold)Apps:\(Format.reset)\n"
    for app in appNames(in: cask.artifacts) {
        output += "\(Format.bold)-\(Format.reset) \(app)\n"
    }
    return output
}

func runInfo(name: String, api: BrewAPI) async throws {
    let cask = try await api.fetchCask(name)
    stdoutWrite(formatInfo(displayName: name, cask: cask))
}

func runInstall(
    name: String,
    api: BrewAPI,
    cache: CachePaths
) async throws {
    let cask = try await api.fetchCask(name)

    stdoutLine("Installing \(cask.name.first ?? cask.token)")

    let urlString = cask.url ?? ""

    // Git downloads (e.g. the Google Fonts casks) are cloned, not fetched
    // as a file: there is no checksum to verify — every Git cask in the
    // tap publishes `no_check` — and, once cloned, the extraction step
    // installs the artifacts straight from the clone.
    if let gitDownload = cask.gitDownload {
        stdoutLine("Downloading \(urlString)")
        stdoutLine("Extracting")
        try extractAndInstallArtifacts(
            caskName: name,
            urlString: urlString,
            artifacts: cask.artifacts,
            cache: cache,
            gitDownload: gitDownload
        )
        return
    }

    _ = try await downloadCask(
        caskName: name,
        urlString: urlString,
        sha256: cask.sha256,
        cache: cache
    )

    stdoutLine("Extracting")
    try extractAndInstallArtifacts(
        caskName: name,
        urlString: urlString,
        artifacts: cask.artifacts,
        cache: cache
    )
}

func runSearch(query: String, api: BrewAPI) async throws {
    let regex = try compileSearchRegex(query)
    let tokens = try await api.fetchCaskTokens()

    for token in tokens where tokenMatches(regex, token: token) {
        // As in the Bash version, a failure to fetch one match is reported
        // but doesn't stop the remaining matches from being shown.
        do {
            let cask = try await api.fetchCask(token)
            stdoutWrite(formatInfo(displayName: token, cask: cask))
        } catch let error as SpigotError {
            renderError(error)
        } catch {
            stderrLine("\(error)")
        }
        stdoutLine("--------")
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
    """ + "\n"
}
