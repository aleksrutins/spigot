import Foundation

/// A dynamically-typed JSON value. Cask `artifacts` are heterogeneous objects
/// (`{"app": [...]}`, `{"pkg": [...]}`, `{"zap": [...]}`, ...), so they are
/// decoded generically instead of with a fixed schema — the same information
/// the Bash version extracted with `jq`.
public enum JSONValue: Decodable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value"
            )
        }
    }

    public var asString: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var asBool: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    public var asArray: [JSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    public var asObject: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    /// Compact JSON representation (the equivalent of `jq -c` output for a
    /// single artifact), used when reporting unknown artifacts. Object keys
    /// are emitted in sorted order.
    public func jsonString() -> String {
        switch self {
        case .null:
            return "null"
        case .bool(let value):
            return value ? "true" : "false"
        case .number(let value):
            if value == value.rounded(), abs(value) < 9_007_199_254_740_992 {
                return String(Int64(value))
            }
            return "\(value)"
        case .string(let value):
            return JSONValue.escapedString(value)
        case .array(let values):
            return "[" + values.map { $0.jsonString() }.joined(separator: ",") + "]"
        case .object(let values):
            let members = values.keys.sorted().map { key in
                "\(JSONValue.escapedString(key)):\(values[key]?.jsonString() ?? "null")"
            }
            return "{" + members.joined(separator: ",") + "}"
        }
    }

    private static func escapedString(_ string: String) -> String {
        var result = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default:
                if scalar.value < 0x20 {
                    result += String(format: "\\u%04x", scalar.value)
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        result += "\""
        return result
    }
}

/// The fields of a Homebrew Cask this tool needs, from
/// `https://formulae.brew.sh/api/cask/<token>.json`.
public struct Cask: Decodable, Sendable {
    public var token: String
    public var name: [String]
    public var desc: String?
    public var url: String?
    public var sha256: String?
    public var version: String?
    public var homepage: String?
    /// Download options from the API's `url_specs` object (`branch`,
    /// `only_path`, `revision`, ... for Git downloads).
    public var urlSpecs: [String: JSONValue]
    public var artifacts: [JSONValue]
    /// The API's `container` object, when present (e.g. Steam's
    /// `{"type": "zip", "nested": "SteamMacBootstrapper.tar.gz"}`).
    public var container: JSONValue?

    public init(
        token: String = "",
        name: [String] = [],
        desc: String? = nil,
        url: String? = nil,
        sha256: String? = nil,
        urlSpecs: [String: JSONValue] = [:],
        artifacts: [JSONValue] = [],
        version: String? = nil,
        homepage: String? = nil,
        container: JSONValue? = nil
    ) {
        self.token = token
        self.name = name
        self.desc = desc
        self.url = url
        self.sha256 = sha256
        self.version = version
        self.homepage = homepage
        self.urlSpecs = urlSpecs
        self.artifacts = artifacts
        self.container = container
    }

    private enum CodingKeys: String, CodingKey {
        case token, name, desc, url, sha256, artifacts, version, homepage, container
        case urlSpecs = "url_specs"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        token = try container.decodeIfPresent(String.self, forKey: .token) ?? ""
        name = try container.decodeIfPresent([String].self, forKey: .name) ?? []
        desc = try container.decodeIfPresent(String.self, forKey: .desc)
        url = try container.decodeIfPresent(String.self, forKey: .url)
        sha256 = try container.decodeIfPresent(String.self, forKey: .sha256)
        version = try container.decodeIfPresent(String.self, forKey: .version)
        homepage = try container.decodeIfPresent(String.self, forKey: .homepage)
        urlSpecs = try container.decodeIfPresent([String: JSONValue].self, forKey: .urlSpecs) ?? [:]
        artifacts = try container.decodeIfPresent([JSONValue].self, forKey: .artifacts) ?? []
        self.container = try container.decodeIfPresent(JSONValue.self, forKey: .container)
    }

    /// Container file names nested inside the download, from the API's
    /// `container` object (`nested` may be a single name or a list): the
    /// artifacts live inside them, so they must be extracted/mounted after
    /// the outer download. Empty for ordinary (unnested) containers.
    var nestedContainers: [String] {
        guard let nested = container?.asObject?["nested"] else { return [] }
        if let single = nested.asString {
            return single.isEmpty ? [] : [single]
        }
        return (nested.asArray ?? []).compactMap(\.asString).filter { !$0.isEmpty }
    }

    /// Non-nil when this cask is downloaded from a Git repository rather
    /// than as a file.
    var gitDownload: GitDownloadInfo? {
        gitDownloadInfo(url: url, urlSpecs: urlSpecs)
    }
}

/// A Git-based download: the repository URL plus the `url_specs` options
/// that apply to it. All Git casks in the current homebrew/cask tap are
/// Google Fonts (`https://github.com/google/fonts.git` with a `branch`
/// and an `only_path` naming the font's directory in the repo, e.g.
/// `ofl/literata` for `font-literata`) and publish `sha256: "no_check"`.
public struct GitDownloadInfo: Equatable, Sendable {
    public var url: String
    public var branch: String?
    public var revision: String?
    /// Subdirectory of the repo that acts as the staged download root:
    /// artifact sources are relative to it.
    public var onlyPath: String?
}

/// Detects a Git download: either the URL path ends in `.git`, or the
/// download options say `using: "git"`.
func gitDownloadInfo(url: String?, urlSpecs: [String: JSONValue]) -> GitDownloadInfo? {
    guard let url, !url.isEmpty else { return nil }

    var pathOnly = url.components(separatedBy: "?").first ?? url
    pathOnly = pathOnly.components(separatedBy: "#").first ?? pathOnly

    guard urlSpecs["using"]?.asString == "git" || pathOnly.hasSuffix(".git") else {
        return nil
    }

    let onlyPath = urlSpecs["only_path"]?.asString
    return GitDownloadInfo(
        url: url,
        branch: urlSpecs["branch"]?.asString ?? urlSpecs["tag"]?.asString,
        revision: urlSpecs["revision"]?.asString,
        onlyPath: (onlyPath?.isEmpty ?? true) ? nil : onlyPath
    )
}

/// The directories to materialize from a Git clone when only part of the
/// repo is needed. With an `only_path`, that's exactly that directory.
/// Otherwise it's the union of the directories containing the artifacts'
/// plain relative sources; a source at the repo root (or no plain
/// sources at all) means no sparse checkout — clone everything.
func gitSparseCheckoutDirectories(in artifacts: [JSONValue], onlyPath: String?) -> [String] {
    if let onlyPath, !onlyPath.isEmpty {
        return [onlyPath]
    }

    var directories = Set<String>()
    for artifact in artifacts {
        let kind = artifactKind(artifact)
        guard let first = artifact.asObject?[kind]?.asArray?.first?.asString else { continue }
        guard !first.hasPrefix("$"), !first.hasPrefix("/"), !first.hasPrefix("~") else { continue }

        var directory = (first as NSString).deletingLastPathComponent
        if directory.isEmpty {
            return []
        }
        if directory.hasPrefix("./") {
            directory = String(directory.dropFirst(2))
        }
        directories.insert(directory)
    }
    return directories.sorted()
}

/// Cask tokens are lowercase alphanumerics plus a few separators; anything
/// else is rejected so it can't alter the API or download URLs we build.
/// (Equivalent to the Bash regex `^[A-Za-z0-9@._+-]+$`.)
func isValidCaskName(_ name: String) -> Bool {
    guard !name.isEmpty else { return false }
    return name.allSatisfy { character in
        guard let value = character.asciiValue else { return false }
        return (value >= 65 && value <= 90)      // A-Z
            || (value >= 97 && value <= 122)     // a-z
            || (value >= 48 && value <= 57)      // 0-9
            || value == 64                        // @
            || value == 46                        // .
            || value == 95                        // _
            || value == 43                        // +
            || value == 45                        // -
    }
}

func pathBaseName(_ path: String) -> String {
    (path as NSString).lastPathComponent
}

func joinPath(_ base: String, _ component: String) -> String {
    (base as NSString).appendingPathComponent(component)
}

/// Artifact kinds that are intentionally ignored. This is the Bash silent
/// list (`zap`, `uninstall`, `preflight`, `postflight`,
/// `uninstall_preflight`, `uninstall_postflight`) plus the `*_steps`
/// spellings the current Homebrew API emits for the preflight/postflight
/// steps — those are the same kind of hook, so they are ignored the same way
/// instead of being reported as unknown artifacts.
let silentArtifactKinds: Set<String> = [
    "zap",
    "uninstall",
    "preflight",
    "postflight",
    "uninstall_preflight",
    "uninstall_postflight",
    "preflight_steps",
    "postflight_steps",
    "uninstall_preflight_steps",
    "uninstall_postflight_steps",
    // `generated_script` only materializes a script for the cask's
    // postflight steps to run; since those steps are not executed, there
    // is nothing to install for this artifact either.
    "generated_script",
]

func isSilentArtifactKind(_ kind: String) -> Bool {
    silentArtifactKinds.contains(kind)
}

/// The kind of an artifact is the first of its keys in sorted order,
/// matching the Bash `jq -r 'if type == "object" then keys[0] ...'` logic
/// (jq sorts object keys), except that the companion `target` key is
/// ignored: `target` sorts before kinds such as `zsh_completion`, and would
/// otherwise mask them. Non-objects (and objects with only a `target` key)
/// are "unknown".
func artifactKind(_ artifact: JSONValue) -> String {
    guard let object = artifact.asObject else {
        return "unknown"
    }
    return object.keys.filter { $0 != "target" }.sorted().first ?? "unknown"
}

/// One entry in `info`'s artifact list: an installed file name, the kind
/// of artifact it came from, and whether it is an executable (displayed
/// blue with a trailing `*`, as in `ls -F` output).
public struct ArtifactFileEntry: Equatable, Sendable {
    public var name: String
    public var kind: String
    public var isExecutable: Bool = false
}

/// Artifact kinds whose installed form is an executable.
public func isExecutableArtifactKind(_ kind: String) -> Bool {
    kind == "binary" || kind == "command_wrapper"
}



/// The installed file names of every installable artifact, in artifact
/// order and de-duplicated — the list shown by `info`. Filenames are the
/// names artifacts are installed *as* (an app's destination name, a
/// binary's target name in the prefix `bin`, a package's file name, a
/// font's file name, ...), not their staged source paths. Silent kinds
/// (`zap`, `uninstall`, pre/postflight steps, ...) are skipped.
public func artifactFileEntries(in artifacts: [JSONValue]) -> [ArtifactFileEntry] {
    var entries: [ArtifactFileEntry] = []
    var seen = Set<String>()

    func appendEntry(_ name: String?, kind: String, isExecutable: Bool = false) {
        guard let name, !name.isEmpty, !seen.contains(name) else { return }
        seen.insert(name)
        entries.append(ArtifactFileEntry(name: name, kind: kind, isExecutable: isExecutable))
    }

    for artifact in artifacts {
        let kind = artifactKind(artifact)
        if isSilentArtifactKind(kind) {
            continue
        }
        let object = artifact.asObject
        let array = object?[kind]?.asArray
        let sourceRaw = array?.first?.asString

        switch kind {
        case "app":
            appendEntry(appInstallPlan(from: artifact)?.destinationName, kind: kind)
        case "pkg":
            appendEntry(pkgFile(from: artifact).map(pathBaseName), kind: kind)
        case "command_wrapper":
            appendEntry(sourceRaw, kind: kind, isExecutable: true)
        case "installer":
            if let manual = array?.first?.asObject?["manual"]?.asString {
                appendEntry(pathBaseName(manual), kind: kind)
            } else if let executable = array?.first?.asObject?["script"]?.asObject?["executable"]?.asString {
                appendEntry(pathBaseName(executable), kind: kind, isExecutable: true)
            }
        case "generate_completions_from_executable":
            let baseName = array?.last?.asObject?["base_name"]?.asString
            appendEntry(baseName ?? sourceRaw.map(pathBaseName), kind: kind)
        case _ where linkArtifactKinds.contains(kind) || copyArtifactKinds.contains(kind):
            if let target = object?["target"]?.asString {
                appendEntry(pathBaseName(target), kind: kind, isExecutable: kind == "binary")
            } else if let nested = (array ?? []).dropFirst().compactMap({ $0.asObject?["target"]?.asString }).first {
                appendEntry(pathBaseName(nested), kind: kind, isExecutable: kind == "binary")
            } else {
                appendEntry(sourceRaw.map(pathBaseName), kind: kind, isExecutable: kind == "binary")
            }
        default:
            appendEntry(sourceRaw.map(pathBaseName), kind: kind)
        }
    }

    return entries
}

public func artifactFileNames(in artifacts: [JSONValue]) -> [String] {
    artifactFileEntries(in: artifacts).map(\.name)
}

/// App names for `info`: every string element of every `app` artifact array,
/// matching `jq '.artifacts[] | select(has("app")) | .app[] | select(type == "string")'`.
func appNames(in artifacts: [JSONValue]) -> [String] {
    artifacts.flatMap { artifact -> [String] in
        guard let object = artifact.asObject, let app = object["app"]?.asArray else {
            return []
        }
        return app.compactMap(\.asString)
    }
}

struct AppInstallPlan: Equatable {
    /// Source path of the .app bundle, relative to the extraction directory.
    var source: String
    /// Name to install it as in /Applications.
    var destinationName: String
}

/// Resolves an `app` artifact to the bundle to copy and its destination name,
/// honoring both target spellings in addition to the Bash logic
/// (`app[1].target`, otherwise the basename of the source):
/// `{"app": ["Foo.app", {"target": "Bar.app"}]}` uses "Bar.app", and the
/// current API's sibling key `{"app": ["Foo.app"], "target": "/Applications/Bar.app"}`
/// is honored as well.
func appInstallPlan(from artifact: JSONValue) -> AppInstallPlan? {
    guard
        let object = artifact.asObject,
        let app = object["app"]?.asArray,
        let source = app.first?.asString
    else {
        return nil
    }

    var destinationName: String?
    if app.count > 1,
       let target = app[1].asObject?["target"]?.asString {
        destinationName = target
    } else if let target = object["target"]?.asString {
        destinationName = target
    }

    let resolved = destinationName.map(pathBaseName) ?? pathBaseName(source)
    return AppInstallPlan(source: source, destinationName: resolved)
}

/// The first (and, in the Bash version, only) package of a `pkg` artifact.
func pkgFile(from artifact: JSONValue) -> String? {
    artifact.asObject?["pkg"]?.asArray?.first?.asString
}

/// String values of one directive (`pkgutil`, `delete`, `trash`, ...)
/// across all `uninstall` artifacts. Each directive value may be a single
/// string or a list of strings. Used by `remove`, whose handling of `pkg`
/// artifacts (and of files a package installed outside the artifacts
/// spigot installs itself) comes from the cask's uninstall stanza.
func uninstallDirectiveStrings(in artifacts: [JSONValue], key: String) -> [String] {
    var values: [String] = []
    for artifact in artifacts where artifactKind(artifact) == "uninstall" {
        for element in artifact.asObject?["uninstall"]?.asArray ?? [] {
            switch element.asObject?[key] {
            case .string(let value):
                values.append(value)
            case .array(let array):
                values.append(contentsOf: array.compactMap(\.asString))
            default:
                break
            }
        }
    }
    return values
}

/// Package identifiers declared for `pkgutil --forget` when removing a
/// `pkg` cask.
func uninstallPkgutilIDs(in artifacts: [JSONValue]) -> [String] {
    uninstallDirectiveStrings(in: artifacts, key: "pkgutil")
}

/// Resolves the variable-laden paths found in cask artifacts. Homebrew
/// artifact sources and targets use variables such as `$APPDIR` (the
/// `/Applications` directory), `$HOMEBREW_PREFIX` (Homebrew's installation
/// prefix) and `$HOMEBREW_PREFIX/Caskroom/<token>/<version>/...` (the cask's
/// staged download). Spigot has no Homebrew prefix, so `$HOMEBREW_PREFIX`
/// expands to the Spigot prefix (`~/.local/share/spigot`), and staged
/// Caskroom paths map back onto the extraction directory, where the
/// downloaded files actually are.
struct ArtifactPaths: Equatable {
    var extractDirectory: String
    var caskName: String
    var home: String
    var spigotPrefix: String
    var appDirectory: String = "/Applications"

    /// Expands `$APPDIR`, `$HOMEBREW_PREFIX` (including staged
    /// `$HOMEBREW_PREFIX/Caskroom/<token>/<version>/` paths) and `$HOME`
    /// anywhere in a string — used for embedded occurrences in arguments
    /// and script contents.
    func expandVariables(_ string: String) -> String {
        var result = replacingCaskroomStagedPaths(in: string)
        result = result.replacingOccurrences(of: "$HOMEBREW_PREFIX", with: spigotPrefix)
        result = result.replacingOccurrences(of: "$APPDIR", with: appDirectory)
        result = result.replacingOccurrences(of: "$HOME", with: home)
        return result
    }

    private func replacingCaskroomStagedPaths(in string: String) -> String {
        let marker = "$HOMEBREW_PREFIX/Caskroom/"
        var result = ""
        var rest = string
        while let range = rest.range(of: marker) {
            result += rest[..<range.lowerBound]
            let afterMarker = rest[range.upperBound...]
            var tail = afterMarker
            var segmentsSkipped = 0
            while segmentsSkipped < 2 {
                guard let slash = tail.firstIndex(of: "/") else { break }
                tail = tail[tail.index(after: slash)...]
                segmentsSkipped += 1
            }
            if segmentsSkipped < 2 {
                // Not a `<token>/<version>/` path; leave it for the generic
                // prefix replacement in `expandVariables`.
                result += marker
                rest = String(afterMarker)
                continue
            }
            // The slash after the version segment was consumed while
            // skipping it; put it back between the extraction directory
            // and whatever followed.
            result += extractDirectory + "/"
            rest = String(tail)
        }
        result += rest
        return result
    }

    /// Expands a whole source or target path: variable-prefixed and absolute
    /// paths are expanded as-is, `~/` paths are rooted at the home
    /// directory, and anything else is relative to the extraction directory.
    func expandPath(_ raw: String) -> String {
        if raw == "/$HOME" {
            return home
        }
        if raw.hasPrefix("/$HOME/") {
            return home + String(raw.dropFirst("/$HOME".count))
        }
        if raw == "~" {
            return home
        }
        if raw.hasPrefix("~/") {
            return home + String(raw.dropFirst(1))
        }
        if raw.hasPrefix("$APPDIR") || raw.hasPrefix("$HOMEBREW_PREFIX") || raw.hasPrefix("$HOME") {
            return expandVariables(raw)
        }
        if raw.hasPrefix("/") {
            return expandVariables(raw)
        }
        return joinPath(extractDirectory, expandVariables(raw))
    }

    /// The directory an artifact kind installs into when the artifact does
    /// not specify a target, mirroring Homebrew's defaults. The Spigot
    /// prefix stands in for `$HOMEBREW_PREFIX`.
    func defaultDirectory(for kind: String, sourceRaw: String) -> String? {
        func homeLibrary(_ subdirectory: String) -> String {
            joinPath(joinPath(home, "Library"), subdirectory)
        }

        switch kind {
        case "binary":
            return joinPath(spigotPrefix, "bin")
        case "manpage":
            var base = pathBaseName(sourceRaw)
            for suffix in [".gz", ".bz2", ".xz"] where base.hasSuffix(suffix) {
                base = String(base.dropLast(suffix.count))
            }
            let section = base.split(separator: ".").last.flatMap { part -> String? in
                Int(part) != nil ? String(part) : nil
            }
            let manRoot = joinPath(joinPath(spigotPrefix, "share"), "man")
            return section.map { joinPath(manRoot, "man\($0)") } ?? manRoot
        case "bash_completion":
            return joinPath(joinPath(spigotPrefix, "etc"), "bash_completion.d")
        case "zsh_completion":
            return joinPath(joinPath(joinPath(spigotPrefix, "share"), "zsh"), "site-functions")
        case "fish_completion":
            return joinPath(joinPath(joinPath(spigotPrefix, "share"), "fish"), "vendor_completions.d")
        case "font":
            return homeLibrary("Fonts")
        case "suite":
            return appDirectory
        case "qlplugin":
            return homeLibrary("QuickLook")
        case "prefpane":
            return homeLibrary("PreferencePanes")
        case "screen_saver":
            return homeLibrary("Screen Savers")
        case "service":
            return homeLibrary("Services")
        case "dictionary":
            return homeLibrary("Dictionaries")
        case "keyboard_layout":
            return "/Library/Keyboard Layouts"
        case "input_method":
            return homeLibrary("Input Methods")
        case "colorpicker":
            return homeLibrary("ColorPickers")
        case "audio_unit_plugin":
            return homeLibrary("Audio/Plug-Ins/Components")
        case "vst_plugin":
            return homeLibrary("Audio/Plug-Ins/VST")
        case "vst3_plugin":
            return homeLibrary("Audio/Plug-Ins/VST3")
        case "app_image":
            return joinPath(home, "Applications")
        default:
            return nil
        }
    }
}

/// Resolves an artifact's destination: the sibling `target` key when
/// present, otherwise a nested `{"target": ...}` entry, otherwise the
/// kind's default directory plus the source's file name.
func artifactDestinationPath(
    from artifact: JSONValue,
    kind: String,
    sourceRaw: String,
    paths: ArtifactPaths
) -> String? {
    guard let object = artifact.asObject else { return nil }

    if let siblingTarget = object["target"]?.asString {
        return paths.expandPath(siblingTarget)
    }

    let nestedTargets = (object[kind]?.asArray ?? [])
        .dropFirst()
        .compactMap { $0.asObject?["target"]?.asString }
    if let nestedTarget = nestedTargets.first {
        if nestedTarget.hasPrefix("$") || nestedTarget.hasPrefix("/") || nestedTarget.hasPrefix("~") {
            return paths.expandPath(nestedTarget)
        }
        if let directory = paths.defaultDirectory(for: kind, sourceRaw: sourceRaw) {
            return joinPath(directory, nestedTarget)
        }
        return paths.expandPath(nestedTarget)
    }

    guard let directory = paths.defaultDirectory(for: kind, sourceRaw: sourceRaw) else {
        return nil
    }
    return joinPath(directory, pathBaseName(sourceRaw))
}

/// Artifact kinds Homebrew installs as a symlink to the staged source.
/// When the source instead lives in spigot's (ephemeral) extraction
/// directory, spigot copies it so the link target doesn't dangle.
let linkArtifactKinds: Set<String> = [
    "binary", "manpage", "bash_completion", "zsh_completion", "fish_completion",
]

/// Artifact kinds installed by copying (or moving, in Homebrew's terms)
/// the source to its destination.
let copyArtifactKinds: Set<String> = [
    "font", "suite", "qlplugin", "prefpane", "screen_saver", "service",
    "dictionary", "keyboard_layout", "input_method", "colorpicker",
    "audio_unit_plugin", "vst_plugin", "vst3_plugin", "app_image", "artifact",
]

enum GenericArtifactAction: Equatable {
    case copy
    case link
}

struct GenericArtifactPlan: Equatable {
    var kind: String
    /// The source string as written in the artifact (for display).
    var sourceRaw: String
    /// Expanded absolute source path.
    var sourcePath: String
    /// Expanded absolute destination path.
    var destinationPath: String
    var action: GenericArtifactAction
}

/// Resolves a link/copy artifact (e.g. `binary`) to concrete paths. Returns
/// nil for kinds this doesn't handle or malformed artifacts.
func genericArtifactPlan(from artifact: JSONValue, paths: ArtifactPaths) -> GenericArtifactPlan? {
    let kind = artifactKind(artifact)
    guard linkArtifactKinds.contains(kind) || copyArtifactKinds.contains(kind) else {
        return nil
    }
    guard
        let sourceRaw = artifact.asObject?[kind]?.asArray?.first?.asString,
        let destinationPath = artifactDestinationPath(from: artifact, kind: kind, sourceRaw: sourceRaw, paths: paths)
    else {
        return nil
    }

    let sourcePath = paths.expandPath(sourceRaw)
    let sourceIsStaged = sourcePath == paths.extractDirectory
        || sourcePath.hasPrefix(paths.extractDirectory + "/")
    let action: GenericArtifactAction = (linkArtifactKinds.contains(kind) && !sourceIsStaged)
        ? .link
        : .copy

    return GenericArtifactPlan(
        kind: kind,
        sourceRaw: sourceRaw,
        sourcePath: sourcePath,
        destinationPath: destinationPath,
        action: action
    )
}

/// Shell-quotes a string as a single-quoted literal.
func shellQuoted(_ string: String) -> String {
    "'" + string.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

struct CommandWrapperPlan: Equatable {
    var name: String
    var destinationPath: String
    var script: String
}

/// Resolves a `command_wrapper` artifact: a small shell script, installed
/// under the (Spigot) prefix's `bin`, that execs the real executable —
/// which may live inside an installed app — with optional arguments and
/// environment. Some wrappers instead provide the script verbatim via
/// `{"content": ...}`.
func commandWrapperPlan(from artifact: JSONValue, paths: ArtifactPaths) -> CommandWrapperPlan? {
    guard artifactKind(artifact) == "command_wrapper" else { return nil }
    guard
        let object = artifact.asObject,
        let array = object["command_wrapper"]?.asArray,
        let name = array.first?.asString,
        let options = array.dropFirst().compactMap({ $0.asObject }).first
    else {
        return nil
    }

    let destinationPath = object["target"]?.asString.map(paths.expandPath)
        ?? joinPath(joinPath(paths.spigotPrefix, "bin"), name)

    if let content = options["content"]?.asString {
        var script = paths.expandVariables(content)
        if !script.hasSuffix("\n") {
            script += "\n"
        }
        return CommandWrapperPlan(name: name, destinationPath: destinationPath, script: script)
    }

    guard let executable = options["executable"]?.asString else {
        return nil
    }

    var lines = ["#!/bin/sh"]
    if let env = options["env"]?.asObject {
        for key in env.keys.sorted() {
            let value = env[key]?.asString ?? env[key]?.jsonString() ?? ""
            lines.append("export \(key)=\(shellQuoted(paths.expandVariables(value)))")
        }
    }
    let extraArguments = (options["args"]?.asArray ?? [])
        .map { paths.expandVariables($0.asString ?? $0.jsonString()) }
    let tokens = [paths.expandVariables(executable)] + extraArguments
    lines.append("exec " + tokens.map(shellQuoted).joined(separator: " ") + " \"$@\"")

    return CommandWrapperPlan(
        name: name,
        destinationPath: destinationPath,
        script: lines.joined(separator: "\n") + "\n"
    )
}

struct InstallerScriptPlan: Equatable {
    var executableRaw: String
    var executablePath: String
    var arguments: [String]
    var useSudo: Bool
    var suppressStderr: Bool
    var inputData: Data?
}

/// Resolves an `installer` artifact with a `script` (an executable to run,
/// optionally via sudo). `manual` installers, which require following GUI
/// instructions, deliberately do not resolve here and remain unsupported.
func installerScriptPlan(from artifact: JSONValue, paths: ArtifactPaths) -> InstallerScriptPlan? {
    guard artifactKind(artifact) == "installer" else { return nil }
    guard
        let first = artifact.asObject?["installer"]?.asArray?.first,
        let script = first.asObject?["script"]?.asObject,
        let executableRaw = script["executable"]?.asString
    else {
        return nil
    }

    let arguments = (script["args"]?.asArray ?? [])
        .map { paths.expandVariables($0.asString ?? $0.jsonString()) }

    var inputData: Data?
    if let input = script["input"]?.asArray, !input.isEmpty {
        let text = input.map { $0.asString ?? $0.jsonString() }.joined(separator: "\n") + "\n"
        inputData = Data(text.utf8)
    }

    return InstallerScriptPlan(
        executableRaw: executableRaw,
        executablePath: paths.expandPath(executableRaw),
        arguments: arguments,
        useSudo: script["sudo"]?.asBool ?? false,
        suppressStderr: script["print_stderr"]?.asBool == false,
        inputData: inputData
    )
}

struct CompletionCommand: Equatable {
    var executablePath: String
    var arguments: [String]
    var destinationPath: String
}

/// Resolves a `generate_completions_from_executable` artifact to one
/// command per shell: run the executable with the artifact's argument
/// prefix plus a shell-specific invocation (`<shell>` appended, `completion
/// <shell>` for cobra-style CLIs, `<format><shell>` for a custom format
/// string, or nothing for format `"none"`), then write its output under
/// the Spigot prefix's completion directories.
func generateCompletionsPlan(from artifact: JSONValue, paths: ArtifactPaths) -> [CompletionCommand]? {
    let kind = "generate_completions_from_executable"
    guard artifactKind(artifact) == kind else { return nil }
    guard
        let array = artifact.asObject?[kind]?.asArray,
        let options = array.last?.asObject,
        let shells = options["shells"]?.asArray?.compactMap(\.asString),
        !shells.isEmpty
    else {
        return nil
    }

    let commandStrings = array.dropLast().compactMap(\.asString)
    guard commandStrings.count == array.count - 1, let first = commandStrings.first else {
        return nil
    }

    let executablePath: String
    if first.contains("/") || first.hasPrefix("$") {
        executablePath = paths.expandPath(first)
    } else {
        executablePath = joinPath(paths.extractDirectory, first)
    }

    let baseName = options["base_name"]?.asString ?? pathBaseName(first)
    let shellParameterFormat = options["shell_parameter_format"]?.asString
    let baseArguments = commandStrings.dropFirst().map { paths.expandVariables($0) }

    var commands: [CompletionCommand] = []
    for shell in shells {
        let destinationPath: String
        switch shell {
        case "bash":
            destinationPath = joinPath(joinPath(joinPath(paths.spigotPrefix, "etc"), "bash_completion.d"), baseName)
        case "zsh":
            destinationPath = joinPath(joinPath(joinPath(joinPath(paths.spigotPrefix, "share"), "zsh"), "site-functions"), "_" + baseName)
        case "fish":
            destinationPath = joinPath(joinPath(joinPath(joinPath(paths.spigotPrefix, "share"), "fish"), "vendor_completions.d"), baseName + ".fish")
        case "pwsh":
            destinationPath = joinPath(joinPath(joinPath(joinPath(paths.spigotPrefix, "share"), "powershell"), "completion"), "_" + baseName + ".ps1")
        default:
            continue
        }

        var arguments = baseArguments
        switch shellParameterFormat {
        case nil:
            arguments.append(shell)
        case "cobra":
            arguments += ["completion", shell]
        case "none":
            break
        case let format?:
            arguments.append(format + shell)
        }

        commands.append(CompletionCommand(
            executablePath: executablePath,
            arguments: arguments,
            destinationPath: destinationPath
        ))
    }

    return commands.isEmpty ? nil : commands
}

/// The file name a download will be saved under: the query string is stripped
/// first (matching `basename "${url%%\?*}"`), and percent-escapes are kept
/// as-is, exactly as Bash kept them.
func downloadFileName(fromURL urlString: String) -> String {
    let withoutQuery = urlString.components(separatedBy: "?").first ?? urlString
    return pathBaseName(withoutQuery)
}

enum DownloadFormat: Equatable {
    case zip
    case tarGzip
    case tarXz
    case dmg
    case pkg
}

/// Determines how to extract a downloaded file, primarily from its file name
/// extension (case-insensitively; the Bash `case` patterns only matched
/// lowercase). Several casks publish downloads whose URL has no meaningful
/// file name at all (e.g. `.../stable` or `.../download?...`), or whose name
/// ends in something other than the archive extension — Steam's is
/// `appdmg_osx.zip.<sha1>`, hash and all — which the Bash version rejected
/// outright with "Sorry! I don't understand downloads named ...". Whenever
/// no supported extension ends the file name, the file's magic bytes are
/// inspected instead: a ZIP, a gzip stream (tar.gz), an xz stream (tar.xz),
/// an `xar!` package header, or a DMG's `koly` trailer. A zip's `PK`
/// signature is also searched for past a leading prefix (Steam prepends 20
/// bytes before its first local file header), and an end-of-central-directory
/// record at the end of the file identifies a zip whatever the prefix length.
func downloadFormat(fileName: String, fileURL: URL?) -> DownloadFormat? {
    let lowercased = fileName.lowercased()
    if lowercased.hasSuffix(".zip") {
        return .zip
    }
    if lowercased.hasSuffix(".tgz") || lowercased.hasSuffix(".tar.gz") {
        return .tarGzip
    }
    if lowercased.hasSuffix(".txz") || lowercased.hasSuffix(".tar.xz") {
        return .tarXz
    }
    if lowercased.hasSuffix(".dmg") {
        return .dmg
    }
    if lowercased.hasSuffix(".pkg") {
        return .pkg
    }

    guard let fileURL, let data = try? Data(contentsOf: fileURL, options: [.mappedIfSafe]) else {
        return nil
    }
    let header = [UInt8](data.prefix(6))
    if header.count >= 4, header[0] == 0x50, header[1] == 0x4B,
       (header[2] == 0x03 || header[2] == 0x05 || header[2] == 0x07) {
        return .zip // PK\x03\x04, PK\x05\x06 (empty archive), PK\x07\x08
    }
    if header.count >= 2, header[0] == 0x1F, header[1] == 0x8B {
        return .tarGzip
    }
    if header.count >= 6, header[0] == 0xFD, header[1] == 0x37, header[2] == 0x7A,
       header[3] == 0x58, header[4] == 0x5A, header[5] == 0x00 {
        return .tarXz // "\xFD7zXZ\x00"
    }
    if header.count >= 4, Array(header.prefix(4)) == [0x78, 0x61, 0x72, 0x21] {
        return .pkg // "xar!"
    }
    // A DMG ends with a 512-byte UDIF trailer beginning with "koly".
    if data.count >= 512 {
        let trailerStart = data.count - 512
        let signature = [UInt8](data[trailerStart..<(trailerStart + 4)])
        if signature == [0x6B, 0x6F, 0x6C, 0x79] { // "koly"
            return .dmg
        }
    }
    // A zip may carry bytes before its first local file header (Steam's
    // `appdmg_osx.zip.<sha1>` prepends 20), pushing the `PK` signature past
    // offset zero. Search the first megabyte for a local/empty/spanned
    // signature. The exact-offset checks above run first, so a gzip, xz,
    // xar or DMG payload that merely contains these bytes later is not
    // misclaimed as a zip.
    let scanCount = min(data.count, 1024 * 1024)
    if scanCount >= 3 {
        let scan = [UInt8](data.prefix(scanCount))
        for offset in 0..<(scanCount - 2)
        where scan[offset] == 0x50 && scan[offset + 1] == 0x4B
            && (scan[offset + 2] == 0x03 || scan[offset + 2] == 0x05 || scan[offset + 2] == 0x07) {
            return .zip // PK\x03\x04, PK\x05\x06 (empty archive), PK\x07\x08
        }
    }
    // Failing that, a well-formed end-of-central-directory record — 22 bytes
    // plus a comment whose length lands exactly at EOF — near the end of the
    // file identifies a zip whatever its prefix length (the comment is at
    // most 64 KiB, bounding the search).
    if data.count >= 22 {
        var position = data.count - 22
        let earliest = max(0, data.count - 22 - 65_535)
        while position >= earliest {
            if data[position] == 0x50, data[position + 1] == 0x4B,
               data[position + 2] == 0x05, data[position + 3] == 0x06 {
                let commentLength = Int(data[position + 20]) | Int(data[position + 21]) << 8
                if position + 22 + commentLength == data.count {
                    return .zip
                }
            }
            position -= 1
        }
    }
    return nil
}
