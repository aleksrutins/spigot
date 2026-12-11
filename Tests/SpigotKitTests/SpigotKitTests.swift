import Foundation
import Testing
@testable import SpigotKit
@testable import spigot

private func decodeCask(_ json: String) throws -> Cask {
    try JSONDecoder().decode(Cask.self, from: Data(json.utf8))
}

private func decodeJSONValue(_ json: String) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
}

@Test func validCaskNames() {
    for name in ["firefox", "visual-studio-code", "1password", "firefox@beta", "a.b_c+d-e", "A0"] {
        #expect(isValidCaskName(name), "expected \(name) to be valid")
    }
}

@Test func invalidCaskNames() {
    for name in ["", "../etc", "foo/bar", "foo bar", "foo;rm -rf", "foo$", "café", "foo?bar"] {
        #expect(!isValidCaskName(name), "expected \(name) to be invalid")
    }
}

@Test func caskDecoding() throws {
    let cask = try decodeCask("""
        {
            "token": "firefox",
            "name": ["Mozilla Firefox"],
            "desc": "Web browser",
            "url": "https://example.com/Firefox%20162.0.dmg",
            "sha256": "abc123",
            "artifacts": [
                {"uninstall": [{"quit": "org.mozilla.firefox"}]},
                {"app": ["Firefox.app"], "target": "/Applications/Firefox.app"},
                {"zap": [{"trash": ["~/Library/Caches/Firefox"]}]}
            ]
        }
        """)
    #expect(cask.token == "firefox")
    #expect(cask.name == ["Mozilla Firefox"])
    #expect(cask.desc == "Web browser")
    #expect(cask.url == "https://example.com/Firefox%20162.0.dmg")
    #expect(cask.sha256 == "abc123")
    #expect(cask.artifacts.count == 3)
}

@Test func caskDecodingToleratesMissingFields() throws {
    let cask = try decodeCask(#"{"token": "minimal", "desc": null}"#)
    #expect(cask.token == "minimal")
    #expect(cask.name.isEmpty)
    #expect(cask.desc == nil)
    #expect(cask.url == nil)
    #expect(cask.sha256 == nil)
    #expect(cask.artifacts.isEmpty)
}

@Test func infoAppNames() throws {
    let artifacts: [JSONValue] = [
        try decodeJSONValue(#"{"app": ["Firefox.app"], "target": "/Applications/Firefox.app"}"#),
        try decodeJSONValue(#"{"zap": []}"#),
        try decodeJSONValue(#"{"app": ["Second.app", {"target": "Renamed.app"}]}"#),
        try decodeJSONValue(#""a string artifact""#),
    ]
    #expect(appNames(in: artifacts) == ["Firefox.app", "Second.app"])
}

@Test func artifactKinds() throws {
    #expect(artifactKind(try decodeJSONValue(#"{"app": ["Foo.app"], "target": "/Applications/Foo.app"}"#)) == "app")
    #expect(artifactKind(try decodeJSONValue(#"{"pkg": ["Foo.pkg"]}"#)) == "pkg")
    #expect(artifactKind(try decodeJSONValue(#"{"zap": []}"#)) == "zap")
    #expect(artifactKind(try decodeJSONValue(#"{"binary": ["foo"], "target": "/usr/local/bin/foo"}"#)) == "binary")
    #expect(artifactKind(try decodeJSONValue(#""just a string""#)) == "unknown")
    #expect(artifactKind(try decodeJSONValue(#"{}"#)) == "unknown")
}

@Test func silentArtifactKinds() {
    for kind in [
        "zap", "uninstall", "preflight", "postflight",
        "uninstall_preflight", "uninstall_postflight",
        "preflight_steps", "postflight_steps",
        "uninstall_preflight_steps", "uninstall_postflight_steps",
    ] {
        #expect(isSilentArtifactKind(kind), "expected \(kind) to be silent")
    }
    for kind in ["app", "pkg", "binary", "unknown"] {
        #expect(!isSilentArtifactKind(kind), "expected \(kind) not to be silent")
    }
}

@Test func appInstallPlanUsesBasename() throws {
    let artifact = try decodeJSONValue(#"{"app": ["Firefox.app"]}"#)
    #expect(appInstallPlan(from: artifact) == AppInstallPlan(source: "Firefox.app", destinationName: "Firefox.app"))
}

@Test func appInstallPlanUsesNestedTarget() throws {
    // Legacy shape: {"app": ["Thorium.app", {"target": "Thorium Browser.app"}]}
    let artifact = try decodeJSONValue(#"{"app": ["Thorium.app", {"target": "Thorium Browser.app"}], "target": "/Applications/Thorium Browser.app"}"#)
    #expect(appInstallPlan(from: artifact)?.destinationName == "Thorium Browser.app")
}

@Test func appInstallPlanUsesSiblingTarget() throws {
    // Current API shape: the target is a sibling of "app" and is a full path.
    let artifact = try decodeJSONValue(#"{"app": ["AccessMenuBarApps2.6.1/AccessMenuBarApps.app"], "target": "/Applications/AccessMenuBarApps.app"}"#)
    let plan = appInstallPlan(from: artifact)
    #expect(plan?.source == "AccessMenuBarApps2.6.1/AccessMenuBarApps.app")
    #expect(plan?.destinationName == "AccessMenuBarApps.app")
}

@Test func appInstallPlanFallsBackToBasenameOfNestedSource() throws {
    let artifact = try decodeJSONValue(#"{"app": ["SomeFolder/SomeApp.app"]}"#)
    #expect(appInstallPlan(from: artifact)?.destinationName == "SomeApp.app")
}

@Test func pkgFileIsFirstPackage() throws {
    let artifact = try decodeJSONValue(#"{"pkg": ["Zoom.pkg", {"choices": []}]}"#)
    #expect(pkgFile(from: artifact) == "Zoom.pkg")
    #expect(pkgFile(from: try decodeJSONValue(#"{"app": ["Foo.app"]}"#)) == nil)
}

@Test func downloadFileNames() {
    #expect(downloadFileName(fromURL: "https://example.com/Firefox%20162.0.dmg") == "Firefox%20162.0.dmg")
    #expect(downloadFileName(fromURL: "https://example.com/file.zip?token=abc&x=1") == "file.zip")
    #expect(downloadFileName(fromURL: "https://x.raycast-releases.com/download?platform=macos") == "download")
    #expect(downloadFileName(fromURL: "https://update.code.visualstudio.com/1.149.1/darwin-arm64/stable") == "stable")
    #expect(downloadFileName(fromURL: "https://example.com/dir.with.dots/archive.tar.gz") == "archive.tar.gz")
}

@Test func downloadFormatsFromExtension() {
    #expect(downloadFormat(fileName: "Firefox.dmg", fileURL: nil) == .dmg)
    #expect(downloadFormat(fileName: "App.zip", fileURL: nil) == .zip)
    #expect(downloadFormat(fileName: "App.tgz", fileURL: nil) == .tarGzip)
    #expect(downloadFormat(fileName: "App.tar.gz", fileURL: nil) == .tarGzip)
    #expect(downloadFormat(fileName: "App.txz", fileURL: nil) == .tarXz)
    #expect(downloadFormat(fileName: "App.tar.xz", fileURL: nil) == .tarXz)
    #expect(downloadFormat(fileName: "App.TAR.XZ", fileURL: nil) == .tarXz)
    #expect(downloadFormat(fileName: "Installer.pkg", fileURL: nil) == .pkg)
    #expect(downloadFormat(fileName: "App.ZIP", fileURL: nil) == .zip)
    #expect(downloadFormat(fileName: "stable", fileURL: nil) == nil)
    #expect(downloadFormat(fileName: "download", fileURL: nil) == nil)
}

@Test func downloadFormatsFromMagicBytes() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    func sniffedFormat(_ bytes: [UInt8], fileName: String = "download") -> DownloadFormat? {
        let file = directory.appendingPathComponent("download")
        try? Data(bytes).write(to: file)
        return downloadFormat(fileName: fileName, fileURL: file)
    }

    #expect(sniffedFormat([0x50, 0x4B, 0x03, 0x04, 0x00]) == .zip)
    #expect(sniffedFormat([0x1F, 0x8B, 0x08, 0x00]) == .tarGzip)
    #expect(sniffedFormat([0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]) == .tarXz) // xz magic
    #expect(sniffedFormat([0x78, 0x61, 0x72, 0x21, 0x00]) == .pkg) // "xar!"
    #expect(sniffedFormat([0x00, 0x01, 0x02, 0x03]) == nil)

    // Steam's download is named `appdmg_osx.zip.<sha1>`: the hash suffix
    // hides the `.zip` extension, so the format must come from the magic
    // bytes even though the final extension is unsupported. The magic is
    // authoritative: unknown bytes under such a name are still rejected.
    let steamFileName = "appdmg_osx.zip.984652b88a9737e3f4e77c656d9ffa67d5042c2c"
    #expect(sniffedFormat([0x50, 0x4B, 0x03, 0x04, 0x00], fileName: steamFileName) == .zip)
    #expect(sniffedFormat([0x1F, 0x8B, 0x08, 0x00], fileName: "archive.tar.gz.abcdef") == .tarGzip)
    #expect(sniffedFormat([0x00, 0x01, 0x02, 0x03], fileName: steamFileName) == nil)

    // Steam's zip also prepends 20 bytes before its first local file
    // header, so the `PK` signature is not at offset zero.
    let steamPrefix: [UInt8] = [
        0x96, 0x34, 0x85, 0xD5, 0x29, 0xD2, 0xBF, 0xFD, 0x89, 0x4F,
        0x85, 0x32, 0x78, 0x21, 0x0E, 0xB7, 0xEE, 0x7E, 0xE2, 0x78,
    ]
    #expect(sniffedFormat(steamPrefix + [0x50, 0x4B, 0x03, 0x04, 0x00], fileName: steamFileName) == .zip)
    // An empty zip behind such a prefix is recognized by its end-of-
    // central-directory record (`PK\x05\x06`, zero comment length).
    #expect(sniffedFormat(steamPrefix + [0x50, 0x4B, 0x05, 0x06] + [UInt8](repeating: 0x00, count: 18), fileName: steamFileName) == .zip)

    // A DMG is recognized by the "koly" signature starting its trailing
    // 512-byte UDIF trailer.
    var dmgBytes = [UInt8](repeating: 0x00, count: 600)
    dmgBytes.replaceSubrange(600 - 512..<(600 - 512 + 4), with: [0x6B, 0x6F, 0x6C, 0x79])
    #expect(sniffedFormat(dmgBytes) == .dmg)
}

@Test func tarXzDownloadExtractsAndInstalls() throws {
    guard FileManager.default.isExecutableFile(atPath: "/usr/bin/tar") else { return }

    let home = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let cache = CachePaths(home: home.path)

    // Stage a payload and archive it as the .tar.xz download it would be.
    let stage = home.appendingPathComponent("stage")
    try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
    try Data("payload".utf8).write(to: stage.appendingPathComponent("foo-tool"))
    let urlString = "https://example.com/foo.tar.xz"
    let downloadOut = cache.downloadFilePath(for: "foo", urlString: urlString)
    #expect(runProcess("/usr/bin/tar", arguments: ["-cJf", downloadOut, "-C", stage.path, "foo-tool"]) == 0)

    let artifacts: [JSONValue] = [
        try decodeJSONValue(#"{"binary": ["foo-tool"]}"#),
    ]
    let outcomes = try extractAndInstallArtifacts(
        caskName: "foo",
        urlString: urlString,
        artifacts: artifacts,
        cache: cache
    )
    #expect(outcomes == [ArtifactOutcome(kind: "binary", name: "foo-tool", succeeded: true, isExecutable: true)])
    let installed = cache.spigotPrefix + "/bin/foo-tool"
    #expect(try String(contentsOfFile: installed, encoding: .utf8) == "payload")
}

@Test func hashSuffixedPrefixedZipDownloadExtractsAndInstalls() throws {
    guard FileManager.default.isExecutableFile(atPath: "/usr/bin/zip") else { return }

    let home = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let cache = CachePaths(home: home.path)

    // Stage a payload and zip it as Steam's download would arrive: named
    // `appdmg_osx.zip.<sha1>`, with 20 bytes prepended before the first
    // local file header.
    let stage = home.appendingPathComponent("stage")
    try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
    try Data("payload".utf8).write(to: stage.appendingPathComponent("foo-tool"))
    let urlString = "https://example.com/appdmg_osx.zip.984652b88a9737e3f4e77c656d9ffa67d5042c2c"
    let downloadOut = cache.downloadFilePath(for: "foo", urlString: urlString)
    #expect(runProcess("/usr/bin/zip", arguments: ["-q", "-j", downloadOut, stage.appendingPathComponent("foo-tool").path]) == 0)
    let zipBytes = try Data(contentsOf: URL(fileURLWithPath: downloadOut))
    let prefix = Data([UInt8](repeating: 0xAB, count: 20))
    try (prefix + zipBytes).write(to: URL(fileURLWithPath: downloadOut))

    let artifacts: [JSONValue] = [
        try decodeJSONValue(#"{"binary": ["foo-tool"]}"#),
    ]
    let outcomes = try extractAndInstallArtifacts(
        caskName: "foo",
        urlString: urlString,
        artifacts: artifacts,
        cache: cache
    )
    #expect(outcomes == [ArtifactOutcome(kind: "binary", name: "foo-tool", succeeded: true, isExecutable: true)])
    let installed = cache.spigotPrefix + "/bin/foo-tool"
    #expect(try String(contentsOfFile: installed, encoding: .utf8) == "payload")
}

@Test func nestedContainersFromContainerObject() throws {
    let steam = try decodeCask(#"{"token": "steam", "container": {"nested": "SteamMacBootstrapper.tar.gz", "type": "zip"}}"#)
    #expect(steam.nestedContainers == ["SteamMacBootstrapper.tar.gz"])
    let list = try decodeCask(#"{"token": "foo", "container": {"nested": ["a.dmg", "b.zip"], "type": "zip"}}"#)
    #expect(list.nestedContainers == ["a.dmg", "b.zip"])
    #expect(try decodeCask(#"{"token": "foo"}"#).nestedContainers == [])
    #expect(try decodeCask(#"{"token": "foo", "container": {"type": "dmg"}}"#).nestedContainers == [])
}

@Test func nestedContainerDownloadExtractsAndInstalls() throws {
    guard FileManager.default.isExecutableFile(atPath: "/usr/bin/tar"),
          FileManager.default.isExecutableFile(atPath: "/usr/bin/zip") else { return }

    let home = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let cache = CachePaths(home: home.path)

    // Mirror Steam: a payload tar.gz inside a prefixed, hash-suffixed zip.
    let stage = home.appendingPathComponent("stage")
    try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
    try Data("payload".utf8).write(to: stage.appendingPathComponent("foo-tool"))
    let innerTar = stage.appendingPathComponent("inner.tar.gz").path
    #expect(runProcess("/usr/bin/tar", arguments: ["-czf", innerTar, "-C", stage.path, "foo-tool"]) == 0)

    let urlString = "https://example.com/appdmg_osx.zip.984652b88a9737e3f4e77c656d9ffa67d5042c2c"
    let downloadOut = cache.downloadFilePath(for: "foo", urlString: urlString)
    #expect(runProcess("/usr/bin/zip", arguments: ["-q", "-j", downloadOut, innerTar]) == 0)
    let zipBytes = try Data(contentsOf: URL(fileURLWithPath: downloadOut))
    let prefix = Data([UInt8](repeating: 0xAB, count: 20))
    try (prefix + zipBytes).write(to: URL(fileURLWithPath: downloadOut))

    let artifacts: [JSONValue] = [
        try decodeJSONValue(#"{"binary": ["foo-tool"]}"#),
    ]
    let outcomes = try extractAndInstallArtifacts(
        caskName: "foo",
        urlString: urlString,
        artifacts: artifacts,
        cache: cache,
        nestedContainers: ["inner.tar.gz"]
    )
    #expect(outcomes == [ArtifactOutcome(kind: "binary", name: "foo-tool", succeeded: true, isExecutable: true)])
    let installed = cache.spigotPrefix + "/bin/foo-tool"
    #expect(try String(contentsOfFile: installed, encoding: .utf8) == "payload")
}

@Test func sha256OfFile() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let file = directory.appendingPathComponent("abc.txt")
    try Data("abc".utf8).write(to: file)
    // SHA-256 of "abc" (FIPS 180-2 example vector).
    #expect(try sha256Hex(ofFileAt: file) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
}

@Test func searchMatching() throws {
    #expect(try tokenMatches(query: "fire", token: "firefox"))
    #expect(try tokenMatches(query: "^firefox$", token: "firefox"))
    #expect(try tokenMatches(query: "fox@beta", token: "firefox@beta"))
    #expect(!tokenMatchesNoThrow(query: "^firefox$", token: "firefox@beta"))
    #expect(throws: SpigotError.self) {
        _ = try tokenMatches(query: "[", token: "firefox")
    }
}

private func tokenMatchesNoThrow(query: String, token: String) -> Bool {
    (try? tokenMatches(query: query, token: token)) ?? false
}

@Test func helpText() {
    let bold = "\u{1B}[1m", italic = "\u{1B}[3m", reset = "\u{1B}[0m"
    let expected = """
    Usage: spigot \(bold)<command>\(reset) \(italic)[arguments...]\(reset)

    Commands:
    \(bold)install\(reset) \(italic)<package>\(reset)    Install a package.
    \(bold)info\(reset) \(italic)<package>\(reset)       View info about a package.
    \(bold)search\(reset) \(italic)<query>\(reset)       Search for packages by token.
    \(bold)installed\(reset)            List installed packages.
    \(bold)remove\(reset) \(italic)<package>\(reset)     Remove a package.
    \(bold)clean\(reset)                Delete the cache.
    """ + "\n"
    #expect(formatHelp(programName: "spigot") == expected)
}

@Test func infoText() throws {
    let cask = try decodeCask("""
        {
            "token": "firefox",
            "name": ["Mozilla Firefox", "Firefox"],
            "desc": "Web browser",
            "url": "https://example.com/Firefox.dmg",
            "sha256": "abc123",
            "artifacts": [
                {"app": ["Firefox.app"], "target": "/Applications/Firefox.app"},
                {"zap": []}
            ]
        }
        """)
    let bold = "\u{1B}[1m", italic = "\u{1B}[3m", green = "\u{1B}[32m", reset = "\u{1B}[0m"
    let expected = """
    \(bold)firefox\(reset) - Mozilla Firefox, Firefox

    \(italic)Web browser\(reset)

    • \(green)Firefox.app\(reset)
    """ + "\n"
    #expect(formatInfo(displayName: "firefox", cask: cask) == expected)
}

@Test func infoTextMarksInstalled() throws {
    let cask = try decodeCask(#"{"token": "firefox", "name": ["Mozilla Firefox"], "desc": "Web browser", "artifacts": [{"app": ["Firefox.app"]}]}"#)
    let bold = "\u{1B}[1m", italic = "\u{1B}[3m", green = "\u{1B}[32m", reset = "\u{1B}[0m"
    let expected = """
    \(bold)firefox\(reset) - Mozilla Firefox \(green)✓ installed\(reset)

    \(italic)Web browser\(reset)

    • \(green)Firefox.app\(reset)
    """ + "\n"
    #expect(formatInfo(displayName: "firefox", cask: cask, isInstalled: true) == expected)
    // Not installed (the default) carries no mark.
    #expect(!formatInfo(displayName: "firefox", cask: cask).contains("installed"))
}

@Test func infoTextWithBinaryArtifact() throws {
    let cask = try decodeCask("""
        {
            "token": "sourcetree",
            "name": ["Atlassian SourceTree"],
            "desc": "Graphical client for Git version control",
            "url": "https://example.com/st.dmg",
            "sha256": "abc123",
            "artifacts": [
                {"uninstall": [{"quit": "com.example.st"}]},
                {"app": ["Sourcetree.app"], "target": "/Applications/Sourcetree.app"},
                {"binary": ["$APPDIR/Sourcetree.app/Contents/Resources/stree"], "target": "$HOMEBREW_PREFIX/bin/stree"},
                {"zap": []}
            ]
        }
        """)
    let bold = "\u{1B}[1m", italic = "\u{1B}[3m", green = "\u{1B}[32m", blue = "\u{1B}[34m", reset = "\u{1B}[0m"
    let expected = """
    \(bold)sourcetree\(reset) - Atlassian SourceTree

    \(italic)Graphical client for Git version control\(reset)

    • \(green)Sourcetree.app\(reset)
    • \(blue)stree*\(reset)
    """ + "\n"
    #expect(formatInfo(displayName: "sourcetree", cask: cask) == expected)
}

@Test func infoTextWithMissingDescription() throws {
    let cask = try decodeCask(#"{"token": "minimal", "name": [], "artifacts": []}"#)
    let bold = "\u{1B}[1m", reset = "\u{1B}[0m"
    #expect(formatInfo(displayName: "minimal", cask: cask) == "\(bold)minimal\(reset)\n")
}

@Test func artifactFileEntriesListing() throws {
    let artifacts: [JSONValue] = [
        try decodeJSONValue(#"{"uninstall": [{}]}"#),
        try decodeJSONValue(#"{"app": ["Herdr.app"], "target": "/Applications/Herdr.app"}"#),
        try decodeJSONValue(#"{"binary": ["$APPDIR/Herdr.app/Contents/MacOS/Herdr", {"target": "herdr-app"}], "target": "$HOMEBREW_PREFIX/bin/herdr-app"}"#),
        try decodeJSONValue(#"{"font": ["fonts/Foo.ttf"], "target": "/$HOME/Library/Fonts/Foo.ttf"}"#),
        try decodeJSONValue(#"{"pkg": ["extras/Bar.pkg"]}"#),
        try decodeJSONValue(#"{"font": ["fonts/Foo.ttf"], "target": "/$HOME/Library/Fonts/Foo.ttf"}"#),
        try decodeJSONValue(#"{"zap": []}"#),
    ]
    #expect(artifactFileEntries(in: artifacts) == [
        ArtifactFileEntry(name: "Herdr.app", kind: "app"),
        ArtifactFileEntry(name: "herdr-app", kind: "binary", isExecutable: true),
        ArtifactFileEntry(name: "Foo.ttf", kind: "font"),
        ArtifactFileEntry(name: "Bar.pkg", kind: "pkg"),
    ])
    #expect(artifactFileNames(in: artifacts) == ["Herdr.app", "herdr-app", "Foo.ttf", "Bar.pkg"])
}

@Test func searchTableRendering() throws {
    func fixture(_ json: String) throws -> Cask { try decodeCask(json) }
    let sourcetree = try fixture(#"{"token": "sourcetree", "name": ["Atlassian SourceTree"], "desc": "Graphical client for Git version control", "artifacts": []}"#)
    let firefox = try fixture(#"{"token": "firefox", "name": ["Mozilla Firefox"], "desc": "Web browser", "artifacts": []}"#)

    let table = formatSearchTable(
        results: [(token: "sourcetree", cask: sourcetree), (token: "firefox", cask: firefox)],
        terminalWidth: 80
    )
    let lines = table.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    #expect(lines.count == 5) // header, separator, 2 rows, trailing empty
    #expect(lines[0].contains("token"))
    #expect(lines[0].contains("name"))
    #expect(lines[0].contains("description"))
    #expect(!lines[0].contains("\u{1B}")) // header is not bold
    #expect(lines[1].allSatisfy { $0 == "-" || $0 == " " })
    #expect(lines[2].contains("Atlassian SourceTree"))
    #expect(lines[2].contains("Graphical client for Git version control"))
    #expect(lines[2].contains("\u{1B}[1msourcetree\u{1B}[0m")) // token bold
    #expect(lines[3].contains("Mozilla Firefox"))

    // Overlong descriptions are truncated to fit the terminal width.
    let narrow = formatSearchTable(
        results: [(token: "sourcetree", cask: sourcetree)],
        terminalWidth: 60
    )
    let plain = narrow.replacingOccurrences(
        of: "\u{1B}\\[[0-9;]*m",
        with: "",
        options: .regularExpression
    )
    #expect(plain.split(separator: "\n").allSatisfy { $0.count <= 60 })
    #expect(plain.contains("…"))
}

@Test func searchTableMarksInstalledTokens() throws {
    func fixture(_ json: String) throws -> Cask { try decodeCask(json) }
    let sourcetree = try fixture(#"{"token": "sourcetree", "name": ["Atlassian SourceTree"], "desc": "Graphical client for Git version control", "artifacts": []}"#)
    let firefox = try fixture(#"{"token": "firefox", "name": ["Mozilla Firefox"], "desc": "Web browser", "artifacts": []}"#)

    let table = formatSearchTable(
        results: [(token: "sourcetree", cask: sourcetree), (token: "firefox", cask: firefox)],
        terminalWidth: 80,
        installedTokens: ["firefox"]
    )
    let lines = table.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    #expect(lines[3].contains("\u{1B}[1mfirefox\u{1B}[0m \u{1B}[32m✓\u{1B}[0m"))
    #expect(!lines[2].contains("✓"))

    // The check counts towards the token column width, so plain-text
    // rows still fit the terminal and the name columns stay aligned.
    let plainLines = table
        .replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
        .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    #expect(plainLines.allSatisfy { $0.count <= 80 })
    #expect(plainLines[3].contains("firefox ✓"))
    func column(of needle: String, in line: String) -> Int {
        let range = line.range(of: needle)!
        return line.distance(from: line.startIndex, to: range.lowerBound)
    }
    #expect(column(of: "Mozilla Firefox", in: plainLines[3]) == column(of: "Atlassian SourceTree", in: plainLines[2]))
}

@Test func jsonValueRendering() throws {
    #expect(try decodeJSONValue(#"{"b": 1, "a": [true, null, "x"]}"#).jsonString() == #"{"a":[true,null,"x"],"b":1}"#)
    #expect(try decodeJSONValue(#""hi\"there""#).jsonString() == #""hi\"there""#)
    #expect(try decodeJSONValue("3").jsonString() == "3")
}

@Test func downloadProgressBarRendering() {
    #expect(downloadProgressBar(totalBytesWritten: 0, totalBytesExpectedToWrite: 200) == "[--------------------] 0%")
    #expect(downloadProgressBar(totalBytesWritten: 100, totalBytesExpectedToWrite: 200) == "[##########----------] 50%")
    #expect(downloadProgressBar(totalBytesWritten: 300, totalBytesExpectedToWrite: 200) == "[####################] 100%")
    #expect(downloadProgressBar(totalBytesWritten: 512, totalBytesExpectedToWrite: -1) == "512 B")
    #expect(downloadProgressBar(totalBytesWritten: 2048, totalBytesExpectedToWrite: -1) == "2 KB")
    #expect(downloadProgressBar(totalBytesWritten: 1_572_864, totalBytesExpectedToWrite: -1) == "1.5 MB")
}

@Test func spinnerLineRendering() {
    #expect(
        spinnerLine(frame: "⠋", message: "Extracting", progressText: nil, terminalWidth: 80)
            == "⠋ Extracting"
    )
    #expect(
        spinnerLine(frame: "⠙", message: "Downloading https://example.com/file.zip", progressText: "[##########----------] 50%", terminalWidth: 80)
            == "⠙ Downloading https://example.com/file.zip [##########----------] 50%"
    )
    // Long messages are truncated with an ellipsis so the progress bar
    // always fits on the single line.
    let truncated = spinnerLine(
        frame: "⠋",
        message: "Downloading https://example.com/a/very/long/path/Firefox-162.0.dmg",
        progressText: "[####################] 100%",
        terminalWidth: 40
    )
    #expect(truncated.count <= 40)
    #expect(truncated.hasSuffix("[####################] 100%"))
    #expect(truncated.contains("…"))
}

@Test func searchTableWidthsLayout() {
    #expect(searchTableWidths(maxTokenWidth: 10, terminalWidth: 80) == SearchTableWidths(token: 10, name: 24, description: 42))
    #expect(searchTableWidths(maxTokenWidth: 15, terminalWidth: 60) == SearchTableWidths(token: 15, name: 24, description: 17))
    #expect(searchTableWidths(maxTokenWidth: 10, terminalWidth: 40) == SearchTableWidths(token: 10, name: 15, description: 11))
    #expect(searchTableWidths(maxTokenWidth: 30, terminalWidth: 80) == SearchTableWidths(token: 30, name: 24, description: 22))
    #expect(searchTableWidths(maxTokenWidth: 0, terminalWidth: 80).token == 5)
}

@Test func searchTableHeaderAndRowFormatting() {
    let widths = SearchTableWidths(token: 7, name: 7, description: 11)
    #expect(
        formatSearchHeader(widths)
            == "token    name     description\n-------  -------  -----------\n"
    )

    let bold = "\u{1B}[1m", reset = "\u{1B}[0m"
    #expect(
        formatSearchRow(token: "aldente", name: ["AlDente"], description: "Menu bar tool to limit charging", widths: widths)
            == "\(bold)aldente\(reset)  AlDente  Menu bar t…\n"
    )
    #expect(
        formatSearchRow(token: "aldente", name: [], description: nil, widths: widths)
            == "\(bold)aldente\(reset)           \n"
    )

    // An installed row puts a green check after the token, inside the
    // token column's width.
    let green = "\u{1B}[32m"
    let wideWidths = SearchTableWidths(token: 9, name: 7, description: 11)
    #expect(
        formatSearchRow(token: "aldente", name: ["AlDente"], description: "Menu bar tool to limit charging", widths: wideWidths, isInstalled: true)
            == "\(bold)aldente\(reset) \(green)✓\(reset)  AlDente  Menu bar t…\n"
    )
}

@Test func installedTableRendering() {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let records = [
        InstalledCaskRecord(token: "firefox", name: ["Mozilla Firefox"], desc: "Web browser", version: "143.0.1", installedAt: date, artifacts: []),
        InstalledCaskRecord(token: "stats", name: ["Stats"], installedAt: date, artifacts: []),
    ]

    let table = formatInstalledTable(records: records, terminalWidth: 80)
    let lines = table.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    #expect(lines.count == 5) // header, separator, 2 rows, trailing empty
    #expect(lines[0].contains("token"))
    #expect(lines[0].contains("name"))
    #expect(lines[0].contains("version"))
    #expect(lines[0].contains("description"))
    #expect(!lines[0].contains("\u{1B}")) // header is not bold
    #expect(lines[1].allSatisfy { $0 == "-" || $0 == " " })
    #expect(lines[2].contains("\u{1B}[1mfirefox\u{1B}[0m")) // token bold
    #expect(lines[2].contains("Mozilla Firefox"))
    #expect(lines[2].contains("143.0.1"))
    #expect(lines[2].contains("Web browser"))
    #expect(lines[3].contains("\u{1B}[1mstats\u{1B}[0m"))
    #expect(lines[3].contains("Stats"))
    #expect(!lines[3].contains("143.0.1")) // missing version renders blank

    // No installed packages renders nothing, like search with no matches.
    #expect(formatInstalledTable(records: [], terminalWidth: 80) == "")

    // Overlong fields are truncated to fit a narrow terminal.
    let longRecord = InstalledCaskRecord(
        token: "firefox", name: ["Mozilla Firefox"],
        desc: "Web browser, with a very long description to truncate",
        version: "143.0.1", installedAt: date, artifacts: []
    )
    let narrow = formatInstalledTable(records: [longRecord], terminalWidth: 40)
    let plain = narrow.replacingOccurrences(
        of: "\u{1B}\\[[0-9;]*m",
        with: "",
        options: .regularExpression
    )
    #expect(plain.split(separator: "\n").allSatisfy { $0.count <= 40 })
    #expect(plain.contains("…"))
}

@Test func installedTableWidthsLayout() {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let records = [
        InstalledCaskRecord(token: "firefox", name: ["Mozilla Firefox"], version: "143.0.1", installedAt: date, artifacts: []),
        InstalledCaskRecord(token: "stats", name: ["Stats"], installedAt: date, artifacts: []),
    ]
    #expect(installedTableWidths(records: records, terminalWidth: 80) == InstalledTableWidths(token: 7, name: 24, version: 7, description: 36))
    #expect(installedTableWidths(records: records, terminalWidth: 40) == InstalledTableWidths(token: 7, name: 9, version: 7, description: 11))
}

@Test func caskSearchEntryDecoding() throws {
    let entries = try JSONDecoder().decode([CaskSearchEntry].self, from: Data("""
        [
            {"token": "sourcetree", "name": ["Atlassian SourceTree"], "desc": "Graphical client", "artifacts": [{"app": ["Sourcetree.app"]}], "homepage": "https://example.com"},
            {"token": "minimal"}
        ]
        """.utf8))
    #expect(entries.count == 2)
    #expect(entries[0].token == "sourcetree")
    #expect(entries[0].name == ["Atlassian SourceTree"])
    #expect(entries[0].desc == "Graphical client")
    #expect(entries[1].name.isEmpty)
    #expect(entries[1].desc == nil)
}

@Test func artifactOutcomeFormatting() {
    let green = "\u{1B}[32m", blue = "\u{1B}[34m", red = "\u{1B}[31m", bold = "\u{1B}[1m", reset = "\u{1B}[0m"
    #expect(
        formatArtifactOutcome(ArtifactOutcome(kind: "app", name: "Herdr.app", succeeded: true))
            == "\(green)✓\(reset) \(bold)\(green)Herdr.app\(reset)"
    )
    #expect(
        formatArtifactOutcome(ArtifactOutcome(kind: "binary", name: "herdr-app", succeeded: true))
            == "\(green)✓\(reset) \(bold)\(blue)herdr-app*\(reset)"
    )
    #expect(
        formatArtifactOutcome(ArtifactOutcome(kind: "font", name: "Foo.ttf", succeeded: false))
            == "\(red)✗\(reset) \(bold)Foo.ttf\(reset)"
    )
    #expect(
        formatArtifactOutcome(ArtifactOutcome(kind: "installer", name: "Adobe AIR Installer", succeeded: true, isExecutable: true))
            == "\(green)✓\(reset) \(bold)\(blue)Adobe AIR Installer*\(reset)"
    )
    // Removal replaces the checkmark with a trash can; failures stay ✗.
    #expect(
        formatArtifactOutcome(ArtifactOutcome(kind: "binary", name: "herdr-app", succeeded: true), removing: true)
            == "\(green)🗑️\(reset) \(bold)\(blue)herdr-app*\(reset)"
    )
    #expect(
        formatArtifactOutcome(ArtifactOutcome(kind: "app", name: "Herdr.app", succeeded: false), removing: true)
            == "\(red)✗\(reset) \(bold)\(green)Herdr.app\(reset)"
    )
    // No bracketed artifact type is shown in any case.
    for removing in [false, true] {
        let line = formatArtifactOutcome(ArtifactOutcome(kind: "app", name: "Herdr.app", succeeded: true), removing: removing)
        #expect(!line.contains("[app]"))
    }
}

@Test func artifactKindIgnoresTargetCompanionKey() throws {
    // `target` sorts before `zsh_completion`; the kind must still be found.
    #expect(artifactKind(try decodeJSONValue(#"{"zsh_completion": ["_foo"], "target": "$HOMEBREW_PREFIX/share/zsh/site-functions/_foo"}"#)) == "zsh_completion")
    #expect(artifactKind(try decodeJSONValue(#"{"target": "/somewhere"}"#)) == "unknown")
}

@Test func generatedScriptIsSilent() {
    #expect(isSilentArtifactKind("generated_script"))
}

private var testArtifactPaths: ArtifactPaths {
    ArtifactPaths(
        extractDirectory: "/tmp/spigot-extract/testcask",
        caskName: "testcask",
        home: "/Users/tester",
        spigotPrefix: "/Users/tester/.local/share/spigot"
    )
}

@Test func artifactPathExpansion() {
    let paths = testArtifactPaths
    #expect(paths.expandPath("$APPDIR/Herdr.app/Contents/MacOS/Herdr") == "/Applications/Herdr.app/Contents/MacOS/Herdr")
    #expect(paths.expandPath("$HOMEBREW_PREFIX/bin/herdr-app") == "/Users/tester/.local/share/spigot/bin/herdr-app")
    #expect(paths.expandPath("$HOMEBREW_PREFIX/Caskroom/testcask/1.2.3/bin/tool") == "/tmp/spigot-extract/testcask/bin/tool")
    #expect(paths.expandPath("$HOME/Library/Fonts/Foo.ttf") == "/Users/tester/Library/Fonts/Foo.ttf")
    #expect(paths.expandPath("/$HOME/Library/Fonts/Foo.ttf") == "/Users/tester/Library/Fonts/Foo.ttf")
    #expect(paths.expandPath("~/Library/Fonts/Foo.ttf") == "/Users/tester/Library/Fonts/Foo.ttf")
    #expect(paths.expandPath("/Applications/Foo.app") == "/Applications/Foo.app")
    #expect(paths.expandPath("fonts/Foo.ttf") == "/tmp/spigot-extract/testcask/fonts/Foo.ttf")
    #expect(paths.expandVariables("-Dpath=$HOMEBREW_PREFIX/Caskroom/testcask/1.2.3/lib") == "-Dpath=/tmp/spigot-extract/testcask/lib")
}

@Test func binaryArtifactPlanForAppExecutable() throws {
    // The reported Herdr case: a binary inside the installed app, linked
    // into the Spigot prefix's bin.
    let artifact = try decodeJSONValue(#"{"binary": ["$APPDIR/Herdr.app/Contents/MacOS/Herdr", {"target": "herdr-app"}], "target": "$HOMEBREW_PREFIX/bin/herdr-app"}"#)
    let plan = genericArtifactPlan(from: artifact, paths: testArtifactPaths)
    #expect(plan?.kind == "binary")
    #expect(plan?.sourcePath == "/Applications/Herdr.app/Contents/MacOS/Herdr")
    #expect(plan?.destinationPath == "/Users/tester/.local/share/spigot/bin/herdr-app")
    #expect(plan?.action == .link)
}

@Test func binaryArtifactPlanForStagedExecutableCopies() throws {
    let artifact = try decodeJSONValue(#"{"binary": ["op"], "target": "$HOMEBREW_PREFIX/bin/op"}"#)
    let plan = genericArtifactPlan(from: artifact, paths: testArtifactPaths)
    #expect(plan?.sourcePath == "/tmp/spigot-extract/testcask/op")
    #expect(plan?.destinationPath == "/Users/tester/.local/share/spigot/bin/op")
    #expect(plan?.action == .copy)
}

@Test func binaryArtifactPlanForCaskroomSource() throws {
    let artifact = try decodeJSONValue(#"{"binary": ["$HOMEBREW_PREFIX/Caskroom/android-platform-tools/37.0.3/platform-tools/adb"], "target": "$HOMEBREW_PREFIX/bin/adb"}"#)
    let plan = genericArtifactPlan(from: artifact, paths: testArtifactPaths)
    #expect(plan?.sourcePath == "/tmp/spigot-extract/testcask/platform-tools/adb")
    #expect(plan?.destinationPath == "/Users/tester/.local/share/spigot/bin/adb")
    #expect(plan?.action == .copy)
}

@Test func fontArtifactPlan() throws {
    let artifact = try decodeJSONValue(#"{"font": ["fonts/0xProto-Bold.otf"], "target": "/$HOME/Library/Fonts/0xProto-Bold.otf"}"#)
    let plan = genericArtifactPlan(from: artifact, paths: testArtifactPaths)
    #expect(plan?.sourcePath == "/tmp/spigot-extract/testcask/fonts/0xProto-Bold.otf")
    #expect(plan?.destinationPath == "/Users/tester/Library/Fonts/0xProto-Bold.otf")
    #expect(plan?.action == .copy)
}

@Test func manpageDefaultDestination() throws {
    let artifact = try decodeJSONValue(#"{"manpage": ["$APPDIR/Alacritty.app/Contents/Resources/alacritty.1.gz"]}"#)
    let plan = genericArtifactPlan(from: artifact, paths: testArtifactPaths)
    #expect(plan?.destinationPath == "/Users/tester/.local/share/spigot/share/man/man1/alacritty.1.gz")
    #expect(plan?.action == .link)
}

@Test func commandWrapperPlan() throws {
    let artifact = try decodeJSONValue(#"{"command_wrapper": ["thorium", {"executable": "$APPDIR/Thorium Browser.app/Contents/MacOS/Thorium"}], "target": "$HOMEBREW_PREFIX/bin/thorium"}"#)
    let plan = commandWrapperPlan(from: artifact, paths: testArtifactPaths)
    #expect(plan?.name == "thorium")
    #expect(plan?.destinationPath == "/Users/tester/.local/share/spigot/bin/thorium")
    #expect(plan?.script == "#!/bin/sh\nexec '/Applications/Thorium Browser.app/Contents/MacOS/Thorium' \"$@\"\n")
}

@Test func commandWrapperPlanWithEnvAndArgs() throws {
    let artifact = try decodeJSONValue(#"{"command_wrapper": ["agy", {"executable": "$HOMEBREW_PREFIX/Caskroom/antigravity-cli/1.0/antigravity", "env": {"AGY_CLI_DISABLE_AUTO_UPDATE": "true"}}], "target": "$HOMEBREW_PREFIX/bin/agy"}"#)
    let plan = commandWrapperPlan(from: artifact, paths: testArtifactPaths)
    #expect(plan?.script.contains("export AGY_CLI_DISABLE_AUTO_UPDATE='true'") == true)
    #expect(plan?.script.contains("'/tmp/spigot-extract/testcask/antigravity'") == true)
}

@Test func commandWrapperPlanWithContent() throws {
    let artifact = try decodeJSONValue(##"{"command_wrapper": ["gogs", {"content": "#!/bin/sh\ncd '$HOMEBREW_PREFIX/Caskroom/gogs/0.14.4/gogs' && ./gogs \"$@\"\n"}], "target": "$HOMEBREW_PREFIX/bin/gogs"}"##)
    let plan = commandWrapperPlan(from: artifact, paths: testArtifactPaths)
    #expect(plan?.script == "#!/bin/sh\ncd '/tmp/spigot-extract/testcask/gogs' && ./gogs \"$@\"\n")
}

@Test func installerScriptPlanResolution() throws {
    let scripted = try decodeJSONValue(#"{"installer": [{"script": {"executable": "Adobe AIR Installer.app/Contents/MacOS/Adobe AIR Installer", "args": ["-silent"], "sudo": true}}]}"#)
    let plan = installerScriptPlan(from: scripted, paths: testArtifactPaths)
    #expect(plan?.executablePath == "/tmp/spigot-extract/testcask/Adobe AIR Installer.app/Contents/MacOS/Adobe AIR Installer")
    #expect(plan?.arguments == ["-silent"])
    #expect(plan?.useSudo == true)

    let manual = try decodeJSONValue(#"{"installer": [{"manual": "Some Installer.app"}]}"#)
    #expect(installerScriptPlan(from: manual, paths: testArtifactPaths) == nil)
}

@Test func generateCompletionsPlanFormats() throws {
    let prefix = testArtifactPaths.spigotPrefix

    let opArtifact = try decodeJSONValue(#"{"generate_completions_from_executable": ["op", "completion", {"base_name": null, "shell_parameter_format": null, "shells": ["bash", "zsh", "fish"]}]}"#)
    let opCommands = generateCompletionsPlan(from: opArtifact, paths: testArtifactPaths)
    #expect(opCommands?.count == 3)
    #expect(opCommands?.first?.executablePath == "/tmp/spigot-extract/testcask/op")
    #expect(opCommands?.first?.arguments == ["completion", "bash"])
    #expect(opCommands?.first?.destinationPath == "\(prefix)/etc/bash_completion.d/op")
    #expect(opCommands?.last?.destinationPath == "\(prefix)/share/fish/vendor_completions.d/op.fish")

    let cobraArtifact = try decodeJSONValue(#"{"generate_completions_from_executable": ["/Applications/Arm Performix.app/Contents/assets/apx/apx", {"base_name": null, "shell_parameter_format": "cobra", "shells": ["zsh"]}]}"#)
    let cobraCommands = generateCompletionsPlan(from: cobraArtifact, paths: testArtifactPaths)
    #expect(cobraCommands?.first?.arguments == ["completion", "zsh"])
    #expect(cobraCommands?.first?.destinationPath == "\(prefix)/share/zsh/site-functions/_apx")

    let formatArtifact = try decodeJSONValue(#"{"generate_completions_from_executable": ["darwin-arm64/btp", {"base_name": null, "shell_parameter_format": "--autocomplete=init:", "shells": ["bash"]}]}"#)
    let formatCommands = generateCompletionsPlan(from: formatArtifact, paths: testArtifactPaths)
    #expect(formatCommands?.first?.executablePath == "/tmp/spigot-extract/testcask/darwin-arm64/btp")
    #expect(formatCommands?.first?.arguments == ["--autocomplete=init:bash"])
}

@Test func installByLinkingCreatesSymlink() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let source = root.appendingPathComponent("Foo.app/Contents/MacOS/foo").path
    try FileManager.default.createDirectory(
        atPath: (source as NSString).deletingLastPathComponent,
        withIntermediateDirectories: true
    )
    try Data("binary".utf8).write(to: URL(fileURLWithPath: source))

    let destination = root.appendingPathComponent("prefix/bin/foo").path
    #expect(installByLinking(source: source, destination: destination) == 0)
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: destination) == source)
}

@Test func installByCopyingCopiesFileAndCreatesParents() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let source = root.appendingPathComponent("payload/tool").path
    try FileManager.default.createDirectory(
        atPath: (source as NSString).deletingLastPathComponent,
        withIntermediateDirectories: true
    )
    try Data("tool-bytes".utf8).write(to: URL(fileURLWithPath: source))

    let destination = root.appendingPathComponent("prefix/bin/tool").path
    let staging = root.appendingPathComponent("staging").path
    #expect(installByCopying(source: source, destination: destination, stagingDirectory: staging) == 0)
    #expect(try String(contentsOfFile: destination, encoding: .utf8) == "tool-bytes")
    // No staged copy is left behind, in the staging directory or next to
    // the destination (where LaunchServices would register it).
    #expect((try? FileManager.default.contentsOfDirectory(atPath: staging))?.isEmpty == true)
    #expect((try? FileManager.default.contentsOfDirectory(atPath: (destination as NSString).deletingLastPathComponent)) == ["tool"])
}

@Test func installByCopyingFailureLeavesNoStage() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let staging = root.appendingPathComponent("staging").path
    let destination = root.appendingPathComponent("apps/Foo.app").path

    // Missing source: ditto fails, and neither a stage nor a partial
    // destination may remain.
    #expect(
        installByCopying(
            source: root.appendingPathComponent("missing/Foo.app").path,
            destination: destination,
            stagingDirectory: staging
        ) == 1
    )
    #expect(!FileManager.default.fileExists(atPath: destination))
    #expect((try? FileManager.default.contentsOfDirectory(atPath: staging))?.isEmpty == true)
}

@Test func installCommandWrapperWritesExecutableScript() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let destination = root.appendingPathComponent("prefix/bin/wrapped").path
    let plan = CommandWrapperPlan(name: "wrapped", destinationPath: destination, script: "#!/bin/sh\nexec '/bin/true' \"$@\"\n")
    #expect(installCommandWrapper(plan) == 0)

    let attributes = try FileManager.default.attributesOfItem(atPath: destination)
    #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o755)
    #expect(try String(contentsOfFile: destination, encoding: .utf8) == plan.script)
}

@Test func capturingStdout() {
    let result = runProcessCapturingStdout("/bin/echo", arguments: ["hello"])
    #expect(result.status == 0)
    #expect(String(data: result.stdout, encoding: .utf8) == "hello\n")
}

@Test func gitDownloadDetection() throws {
    // The font-literata shape: Google Fonts repo, branch + only_path.
    let cask = try decodeCask("""
        {
            "token": "font-literata",
            "name": ["Literata"],
            "url": "https://github.com/google/fonts.git",
            "url_specs": {"branch": "main", "only_path": "ofl/literata"},
            "sha256": "no_check",
            "artifacts": []
        }
        """)
    #expect(cask.gitDownload == GitDownloadInfo(
        url: "https://github.com/google/fonts.git",
        branch: "main",
        revision: nil,
        onlyPath: "ofl/literata"
    ))

    // A plain archive download is not a Git download.
    let plain = try decodeCask(#"{"token": "stats", "url": "https://example.com/Stats.dmg", "artifacts": []}"#)
    #expect(plain.gitDownload == nil)

    // `.git` suffix alone (query stripped) suffices, and so does
    // `using: "git"` without the suffix.
    #expect(gitDownloadInfo(url: "https://example.com/repo.git?foo=bar", urlSpecs: [:])?.url == "https://example.com/repo.git?foo=bar")
    #expect(gitDownloadInfo(url: "https://example.com/repo", urlSpecs: ["using": .string("git")]) != nil)
    #expect(gitDownloadInfo(url: "https://example.com/repo.zip", urlSpecs: ["using": .string("post")]) == nil)
    #expect(gitDownloadInfo(url: nil, urlSpecs: [:]) == nil)
}

@Test func gitSparseCheckoutDirectoriesDerivation() throws {
    let fontArtifacts: [JSONValue] = [
        try decodeJSONValue(#"{"font": ["ofl/foo/Foo-Regular.ttf"]}"#),
        try decodeJSONValue(#"{"font": ["ofl/foo/Foo-Bold.ttf"]}"#),
        try decodeJSONValue(#"{"font": ["ofl/bar/Baz.ttf"]}"#),
    ]
    #expect(gitSparseCheckoutDirectories(in: fontArtifacts, onlyPath: nil) == ["ofl/bar", "ofl/foo"])
    #expect(gitSparseCheckoutDirectories(in: fontArtifacts, onlyPath: "ofl/literata") == ["ofl/literata"])

    // A source at the repo root needs the whole checkout.
    let rootArtifacts: [JSONValue] = [
        try decodeJSONValue(#"{"font": ["Foo.ttf"]}"#),
    ]
    #expect(gitSparseCheckoutDirectories(in: rootArtifacts, onlyPath: nil) == [])

    // Sources inside installed apps don't constrain the sparse checkout.
    let appArtifacts: [JSONValue] = [
        try decodeJSONValue(#"{"binary": ["$APPDIR/Foo.app/Contents/MacOS/foo"]}"#),
    ]
    #expect(gitSparseCheckoutDirectories(in: appArtifacts, onlyPath: nil) == [])
}

@Test func cloneFromGitSparseLocalRepo() throws {
    guard FileManager.default.isExecutableFile(atPath: SystemTool.git) else { return }

    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    let source = root.appendingPathComponent("repo")
    let destination = root.appendingPathComponent("clone")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    func git(_ arguments: [String]) -> Int32 {
        runProcess(SystemTool.git, arguments: arguments)
    }

    #expect(git(["init", source.path]) == 0)
    #expect(git(["-C", source.path, "config", "user.email", "test@example.com"]) == 0)
    #expect(git(["-C", source.path, "config", "user.name", "Test"]) == 0)

    for (relativePath, contents) in [
        ("ofl/keep/Keep.ttf", "keep"),
        ("ofl/skip/Skip.ttf", "skip"),
        ("ROOT.txt", "root"),
    ] {
        let file = source.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(
            atPath: (file.path as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true
        )
        try Data(contents.utf8).write(to: file)
    }
    #expect(git(["-C", source.path, "add", "."]) == 0)
    #expect(git(["-C", source.path, "commit", "-m", "initial"]) == 0)

    let info = GitDownloadInfo(url: source.path, branch: nil, revision: nil, onlyPath: "ofl/keep")
    #expect(cloneFromGit(info, to: destination.path, sparseDirectories: ["ofl/keep"]) == 0)

    let kept = destination.appendingPathComponent("ofl/keep/Keep.ttf")
    #expect(try String(contentsOf: kept, encoding: .utf8) == "keep")
    #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("ofl/skip/Skip.ttf").path))
}

@Test func registerFontRejectsInvalidFile() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let notAFont = root.appendingPathComponent("NotAFont.ttf")
    try Data("this is not a font".utf8).write(to: notAFont)
    #expect(!registerFont(at: notAFont.path))
    #expect(!registerFont(at: root.appendingPathComponent("missing.ttf").path))
}

@Test func uninstallDirectiveParsing() throws {
    let artifacts: [JSONValue] = [
        try decodeJSONValue(#"{"uninstall": [{"pkgutil": "us.zoom.pkg.videomeeting", "delete": ["/Applications/zoom.us.app", "/Library/Logs/zoom.us*"], "trash": "~/Library/Caches/Zoom", "quit": "us.zoom.xos"}]}"#),
        try decodeJSONValue(#"{"pkg": ["Zoom.pkg"]}"#),
        try decodeJSONValue(#"{"app": ["Zoom.app"]}"#),
    ]
    #expect(uninstallPkgutilIDs(in: artifacts) == ["us.zoom.pkg.videomeeting"])
    #expect(uninstallDirectiveStrings(in: artifacts, key: "delete") == ["/Applications/zoom.us.app", "/Library/Logs/zoom.us*"])
    #expect(uninstallDirectiveStrings(in: artifacts, key: "trash") == ["~/Library/Caches/Zoom"])
    #expect(uninstallDirectiveStrings(in: artifacts, key: "missing") == [])
}

@Test func globPathExpansion() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    for relative in ["logs/a.log", "logs/b.txt", "logs/c.log", "other/d.log"] {
        let file = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(
            atPath: (file.path as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true
        )
        try Data("x".utf8).write(to: file)
    }

    let paths = ArtifactPaths(
        extractDirectory: root.path,
        caskName: "test",
        home: root.path,
        spigotPrefix: root.path + "/prefix"
    )
    #expect(expandGlobPath("$HOME/logs/*.log", paths: paths) == [
        root.appendingPathComponent("logs/a.log").path,
        root.appendingPathComponent("logs/c.log").path,
    ])
    #expect(expandGlobPath("$HOME/logs/*.missing", paths: paths) == [])
    #expect(expandGlobPath("$HOME/logs/b.txt", paths: paths) == [root.appendingPathComponent("logs/b.txt").path])
    #expect(expandGlobPath("logs/*.log", paths: paths).count == 2)
}

@Test func removeInstalledPathBehavior() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let file = root.appendingPathComponent("file.txt")
    try Data("bye".utf8).write(to: file)
    #expect(removeInstalledPath(file.path, home: root.path) == 0)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    // Already gone counts as success; protected paths are refused.
    #expect(removeInstalledPath(file.path, home: root.path) == 0)
    #expect(removeInstalledPath("/", home: root.path) == 1)
    #expect(removeInstalledPath("/Applications", home: root.path) == 1)
    #expect(removeInstalledPath(root.path, home: root.path) == 1)

    // A symlink is unlinked, not followed.
    let target = root.appendingPathComponent("target.txt")
    try Data("keep".utf8).write(to: target)
    let link = root.appendingPathComponent("link")
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: target.path)
    #expect(removeInstalledPath(link.path, home: root.path) == 0)
    #expect(try String(contentsOf: target, encoding: .utf8) == "keep")
}

@Test func removeDeclaredArtifactsInTempHome() throws {
    let home = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }

    let cache = CachePaths(home: home.path)

    let fontFile = home.appendingPathComponent("Library/Fonts/Foo.ttf")
    let binaryLink = cache.spigotPrefix + "/bin/foo-tool"
    let completionsDir = cache.spigotPrefix + "/share/zsh/site-functions"
    for path in [fontFile.path, binaryLink, completionsDir + "/_foo-tool"] {
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true
        )
        try Data("payload".utf8).write(to: URL(fileURLWithPath: path))
    }
    // Make the binary a symlink into a fake installed app, as install does.
    let appBinary = home.appendingPathComponent("Applications/Foo.app/Contents/MacOS/foo-tool")
    try FileManager.default.createDirectory(
        atPath: (appBinary.path as NSString).deletingLastPathComponent,
        withIntermediateDirectories: true
    )
    try Data("binary".utf8).write(to: appBinary)
    try FileManager.default.removeItem(atPath: binaryLink)
    try FileManager.default.createSymbolicLink(atPath: binaryLink, withDestinationPath: appBinary.path)

    let artifacts: [JSONValue] = [
        try decodeJSONValue(#"{"font": ["Foo.ttf"], "target": "/$HOME/Library/Fonts/Foo.ttf"}"#),
        try decodeJSONValue(#"{"binary": ["$APPDIR/Foo.app/Contents/MacOS/foo-tool"], "target": "$HOMEBREW_PREFIX/bin/foo-tool"}"#),
        try decodeJSONValue(#"{"zsh_completion": ["completions/_foo-tool"], "target": "$HOMEBREW_PREFIX/share/zsh/site-functions/_foo-tool"}"#),
        try decodeJSONValue(#"{"zap": [{"trash": ["~/Library/Caches/Foo"]}]}"#),
    ]

    let outcomes = removeDeclaredArtifacts(
        caskName: "foo",
        artifacts: artifacts,
        cache: cache,
        reporter: Spinner()
    )

    // Reverse declaration order; zap is skipped.
    let kinds = outcomes.map(\.kind)
    let allSucceeded = outcomes.allSatisfy(\.succeeded)
    #expect(kinds == ["zsh_completion", "binary", "font"])
    #expect(allSucceeded)
    #expect(!FileManager.default.fileExists(atPath: fontFile.path))
    #expect(!pathExistsForRemoval(binaryLink))
    #expect(!FileManager.default.fileExists(atPath: completionsDir + "/_foo-tool"))
    // The app the binary pointed into is not declared by these artifacts.
    #expect(FileManager.default.fileExists(atPath: appBinary.path))
}

@Test func runCleanDeletesCache() throws {
    let home = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)")
    let cacheFile = home.appendingPathComponent(".cache/spigot/dl/x/file.dmg")
    try FileManager.default.createDirectory(
        atPath: (cacheFile.path as NSString).deletingLastPathComponent,
        withIntermediateDirectories: true
    )
    try Data("cached".utf8).write(to: cacheFile)
    defer { try? FileManager.default.removeItem(at: home) }

    let cache = CachePaths(home: home.path)
    #expect(runClean(cache: cache, reporter: Spinner()))
    #expect(!FileManager.default.fileExists(atPath: cache.cacheDirectory))
    // Cleaning an absent cache is still success.
    #expect(runClean(cache: cache, reporter: Spinner()))
}

@Test func cachePaths() {
    let home = FileManager.default.temporaryDirectory
        .appendingPathComponent("spigot-tests-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: home) }

    let cache = CachePaths(home: home)
    #expect(cache.spigotPrefix == "\(home)/.local/share/spigot")
    #expect(cache.downloadDirectory(for: "firefox") == "\(home)/.cache/spigot/dl/firefox")
    #expect(cache.extractDirectory(for: "firefox") == "\(home)/.cache/spigot/extract/firefox")
    #expect(cache.mountDirectory(for: "firefox") == "\(home)/.cache/spigot/mnt/firefox")
    #expect(
        cache.downloadFilePath(for: "firefox", urlString: "https://example.com/Firefox.dmg?x=1")
            == "\(home)/.cache/spigot/dl/firefox/Firefox.dmg"
    )
}

@Test func sudoArgumentsNeverPrompt() {
    // Privileged commands run non-interactively against credentials
    // validated beforehand (-n), never letting sudo read a password
    // from a background-process-group child or a missing tty.
    #expect(
        sudoNonInteractiveArguments("/usr/sbin/installer", ["-pkg", "Foo.pkg", "-target", "/"])
            == ["-n", "/usr/sbin/installer", "-pkg", "Foo.pkg", "-target", "/"]
    )
    #expect(
        sudoNonInteractiveArguments("rm", ["-rf", "--", "/Applications/Foo.app"])
            == ["-n", "rm", "-rf", "--", "/Applications/Foo.app"]
    )
    // Password validation feeds sudo on stdin with no prompt of its own.
    #expect(sudoStdinValidationArguments() == ["-S", "-p", "", "-v"])
}

@Test func strippedPasswordDataOnlyDropsTheLineEnding() {
    #expect(strippedPasswordData(Data("secret\n".utf8)) == Data("secret".utf8))
    #expect(strippedPasswordData(Data("secret\r\n".utf8)) == Data("secret".utf8))
    #expect(strippedPasswordData(Data("secret".utf8)) == Data("secret".utf8))
    // Spaces (even trailing) and interior newlines are password bytes.
    #expect(strippedPasswordData(Data("a b \n".utf8)) == Data("a b ".utf8))
    #expect(strippedPasswordData(Data("\n".utf8)).isEmpty)
    #expect(strippedPasswordData(Data()).isEmpty)
}

@Test func sudoCredentialsCheckNeverHangsWithoutACache() {
    // With no cached credentials `sudo -n true` must fail immediately;
    // that is what lets ensureSudoCredentials decide to ask (terminal
    // or graphical dialog) instead of hanging. This holds whether or
    // not a valid cache happens to exist on the test machine: either
    // way the call returns promptly with a definite answer.
    _ = sudoCredentialsValid()
}

@Test func validateSudoPasswordRejectsWrongPasswordPromptly() {
    // A wrong password fed on stdin must be rejected, not retried
    // against a terminal forever. (Only run when no valid credential
    // cache exists, so the password is actually consulted.)
    guard !sudoCredentialsValid() else { return }
    #expect(!validateSudoPassword(Data("spigot-definitely-wrong-password".utf8)))
}