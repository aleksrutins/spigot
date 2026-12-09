import Foundation

/// Failures that correspond to the Bash version's `echo ...; exit 1` paths.
/// The user-facing message and its destination stream are preserved:
/// API errors went to stderr, while download/extraction failures were
/// printed to stdout.
enum SpigotError: Error {
    case invalidCaskName(String)
    case caskNotFound(String)
    case downloadFailed
    /// The cask publishes no checksum (`"sha256": "no_check"`).
    case noChecksum
    case checksumMismatch
    case extractionFailed(String)
    case mountFailed(String)
    case unsupportedDownload(String)
    /// Generic stderr message (list fetching, malformed responses, ...).
    case failure(String)
}

/// Prints an error's message to the stream the Bash version used.
func renderError(_ error: SpigotError) {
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
    }
}

/// Client for the Homebrew formula API (`formulae.brew.sh`), replacing the
/// Bash version's `curl` + `jq` pipeline with Foundation networking and
/// `JSONDecoder`.
struct BrewAPI {
    var session: URLSession = .shared

    private func fetchData(from url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard
            let httpResponse = response as? HTTPURLResponse,
            (200..<300).contains(httpResponse.statusCode)
        else {
            throw SpigotError.caskNotFound("")
        }
        return data
    }

    /// Fetches one cask by token. Any failure to retrieve it — missing cask,
    /// HTTP error, or network error alike — is reported as "not found",
    /// matching the Bash `curl -fs ... || echo "Cask '$name' not found."`.
    func fetchCask(_ name: String) async throws -> Cask {
        guard isValidCaskName(name) else {
            throw SpigotError.invalidCaskName(name)
        }
        guard let url = URL(string: "https://formulae.brew.sh/api/cask/\(name).json") else {
            throw SpigotError.caskNotFound(name)
        }

        let data: Data
        do {
            data = try await fetchData(from: url)
        } catch {
            throw SpigotError.caskNotFound(name)
        }

        do {
            return try JSONDecoder().decode(Cask.self, from: data)
        } catch {
            throw SpigotError.failure("Failed to parse cask information for '\(name)'.")
        }
    }

    /// Fetches lightweight search entries for every cask in the
    /// `homebrew/cask` tap, for `search`. The list response already
    /// contains each cask's name and description, so a single request
    /// serves every match — no per-match follow-up fetches needed.
    func fetchCaskSearchEntries() async throws -> [CaskSearchEntry] {
        guard let url = URL(string: "https://formulae.brew.sh/api/cask.json") else {
            throw SpigotError.failure("Failed to fetch the cask list.")
        }

        let data: Data
        do {
            data = try await fetchData(from: url)
        } catch {
            throw SpigotError.failure("Failed to fetch the cask list.")
        }

        do {
            return try JSONDecoder().decode([CaskSearchEntry].self, from: data)
        } catch {
            throw SpigotError.failure("Failed to parse the cask list.")
        }
    }
}

/// The fields `search` needs from each entry of the cask list response.
/// Everything else in the (large) list objects is ignored.
struct CaskSearchEntry: Decodable {
    var token: String
    var name: [String]
    var desc: String?

    private enum CodingKeys: String, CodingKey {
        case token, name, desc
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        token = try container.decodeIfPresent(String.self, forKey: .token) ?? ""
        name = try container.decodeIfPresent([String].self, forKey: .name) ?? []
        desc = try container.decodeIfPresent(String.self, forKey: .desc)
    }
}

/// Compiles a search query into the regular expression used to match cask
/// tokens (the equivalent of jq's `test($q)` partial match).
func compileSearchRegex(_ query: String) throws -> NSRegularExpression {
    do {
        return try NSRegularExpression(pattern: query)
    } catch {
        throw SpigotError.failure("Invalid search query: \(query)")
    }
}

func tokenMatches(_ regex: NSRegularExpression, token: String) -> Bool {
    let range = NSRange(token.startIndex..<token.endIndex, in: token)
    return regex.firstMatch(in: token, range: range) != nil
}

func tokenMatches(query: String, token: String) throws -> Bool {
    try tokenMatches(compileSearchRegex(query), token: token)
}
