import Foundation
import SpigotKit

enum CLI {
    /// Runs the command described by `arguments` (`argv`, including argv[0])
    /// and returns the process exit code.
    static func run(arguments: [String]) async -> Int32 {
        #if !os(macOS)
        stdoutLine("spigot only works on macOS.")
        return 1
        #endif

        // The Bash version also required curl, jq, coreutils' basename and
        // perl's shasum; the Swift version only needs macOS's own `ditto`
        // (for copying app bundles and extracting zips).
        guard FileManager.default.isExecutableFile(atPath: SystemTool.ditto) else {
            stdoutLine(
                "Required utility \(Format.boldText("ditto")) not found. "
                    + "On most systems, it can be installed from the \(Format.boldText("macOS")) package."
            )
            return 1
        }

        let programName = arguments.first ?? "spigot"
        let command = arguments.count > 1 ? arguments[1] : ""
        let argument = arguments.count > 2 ? arguments[2] : ""

        let api = BrewAPI()
        let cache = CachePaths.fromEnvironment()

        func requireArgument() -> Bool {
            !argument.isEmpty
        }

        do {
            switch command {
            case "info", "in":
                guard requireArgument() else {
                    stdoutWrite(formatHelp(programName: programName))
                    return 1
                }
                try await runInfo(name: argument, api: api)
            case "install", "i":
                guard requireArgument() else {
                    stdoutWrite(formatHelp(programName: programName))
                    return 1
                }
                // During installation a spinner (on stderr, terminal only)
                // shows progress; afterwards it is replaced by the summary
                // list of installed artifacts on stdout.
                let spinner = Spinner(message: "Installing \(argument)")
                spinner.start()
                do {
                    let outcomes = try await runInstall(
                        name: argument,
                        api: api,
                        cache: cache,
                        reporter: spinner
                    )
                    spinner.stop()
                    for outcome in outcomes {
                        stdoutLine(formatArtifactOutcome(outcome))
                    }
                    return outcomes.allSatisfy(\.succeeded) ? 0 : 1
                } catch let error as SpigotError {
                    spinner.stop()
                    renderError(error)
                    return 1
                } catch {
                    spinner.stop()
                    stderrLine("\(error)")
                    return 1
                }
            case "remove", "rm", "uninstall":
                guard requireArgument() else {
                    stdoutWrite(formatHelp(programName: programName))
                    return 1
                }
                let spinner = Spinner(message: "Removing \(argument)")
                spinner.start()
                do {
                    let outcomes = try await runRemove(
                        name: argument,
                        api: api,
                        cache: cache,
                        reporter: spinner
                    )
                    spinner.stop()
                    for outcome in outcomes {
                        stdoutLine(formatArtifactOutcome(outcome, removing: true))
                    }
                    return outcomes.allSatisfy(\.succeeded) ? 0 : 1
                } catch let error as SpigotError {
                    spinner.stop()
                    renderError(error)
                    return 1
                } catch {
                    spinner.stop()
                    stderrLine("\(error)")
                    return 1
                }
            case "clean":
                let spinner = Spinner(message: "Deleting cache...")
                spinner.start()
                let cleaned = runClean(cache: cache, reporter: spinner)
                spinner.stop()
                if cleaned {
                    stdoutLine(formatArtifactOutcome(
                        ArtifactOutcome(kind: "cache", name: "~/.cache/spigot", succeeded: true),
                        removing: true
                    ))
                    return 0
                }
                stderrLine("Failed to delete the cache at \(cache.cacheDirectory).")
                return 1
            case "search", "s":
                guard requireArgument() else {
                    stdoutWrite(formatHelp(programName: programName))
                    return 1
                }
                try await runSearch(query: argument, api: api)
            default:
                stdoutWrite(formatHelp(programName: programName))
                return 0
            }
            return 0
        } catch let error as SpigotError {
            renderError(error)
            return 1
        } catch {
            stderrLine("\(error)")
            return 1
        }
    }
}

@main
struct SpigotMain {
    static func main() async {
        Foundation.exit(await CLI.run(arguments: CommandLine.arguments))
    }
}
