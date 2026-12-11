---
icon: lucide/library
---

# Library (`SpigotKit`)

`SpigotKit` is the shared engine behind both frontends. It contains the
Cask API client, cask model/planning, the installer/remover, the
installed registry, and the copy/extract primitives. Frontends differ
only in presentation: the CLI renders a spinner and summaries, the GUI
publishes to view models — both through the same
`ProgressReporting` protocol.

## Package layout

| Target | Kind | Role |
|---|---|---|
| `SpigotKit` | library | API, model, installer, registry (this page) |
| `CLibArchive` | C shim | libarchive declarations + `-larchive` link |
| `spigot` | CLI executable | args, spinner, formatting (`Sources/spigot/`) |
| `SpigotApp` | GUI executable | SwiftUI app (`Sources/SpigotApp/`) |

```text
Sources/
├── SpigotKit/     BrewAPI · Cask · Installer · Commands
│                  InstalledRegistry · ArchiveExtractor · Copying · Progress
├── CLibArchive/   include/CLibArchive.h · module.modulemap · CLibArchive.c
├── spigot/        main · CLICommands · Spinner · Formatting
└── SpigotApp/     Models · Services · ViewModels · Views · Components
```

## Public API

### Cask API — `BrewAPI`, `Cask`, `CaskSearchEntry`

- `fetchCask(_:)` — one cask by token from
  `https://formulae.brew.sh/api/cask/<token>.json` (any failure reads as
  “not found”, matching the Bash original).
- `fetchCaskSearchEntries()` — the whole tap's lightweight list
  (token/name/description) in one request.
- `compileSearchRegex(_:)` / `tokenMatches(...)` — token regex search.
- `Cask` (token, names, desc, url, sha256, version, homepage,
  `url_specs`, artifacts) and `JSONValue` (dynamically-typed JSON for
  heterogeneous artifact objects) decode with `JSONDecoder`.
- `artifactFileEntries(in:)` — installed file names + kinds +
  executable flags for `info`/GUI lists.

### Install / remove — `runInstall`, `runRemove`, `runClean`

```swift
let outcomes = try await runInstall(
    name: "firefox", api: BrewAPI(), cache: .fromEnvironment(),
    reporter: myReporter, cancellation: flag)
let outcomes = try await runRemove(name: token, api: api, cache: cache, reporter: r)
let ok = runClean(cache: cache, reporter: r)
```

- Both return `[ArtifactOutcome]` (kind, name, succeeded, isExecutable)
  for the caller's summary UI; extraction/mount/checksum failures throw
  `SpigotError`.
- `runInstall` records to the registry on success; `runRemove`
  deregisters on full success — tracking is a library behaviour, so
  both frontends stay in sync for free.
- `CancellationFlag` is cooperative: checked between download callbacks
  and artifacts (a running subprocess is never killed).

### Registry — `InstalledStore`

Persists `InstalledCaskRecord`s (token, names, desc, version,
`installedAt`, successful artifacts) to
`~/.local/share/spigot/installed.json`, atomically. Load is forgiving
(missing/corrupt ⇒ empty); save failures never fail an install.
`installedTokens(cache:)` / `isInstalled(token:cache:)` answer
membership checks — the CLI loads the token set once to mark installed
rows in `search` and `info`.

### Errors — `SpigotError`

`invalidCaskName`, `caskNotFound`, `downloadFailed`, `noChecksum`,
`checksumMismatch`, `extractionFailed`, `mountFailed`,
`unsupportedDownload`, `cancelled`, `failure(String)` — mapped to
GUI strings by the app's `ErrorFormatting`, and to streams by the
CLI's `renderError`.

## The install pipeline

```mermaid
flowchart LR
    A[Fetch cask JSON] --> B{Git download?}
    B -->|yes| C[Shallow/sparse git clone]
    B -->|no| D[Download + SHA-256 verify]
    C --> E[Extract / mount]
    D --> E
    E --> F{Format}
    F -->|zip / tar.gz| G[libarchive in-process]
    F -->|dmg| H[hdiutil attach]
    F -->|pkg| I[locate installer]
    G --> J[Install artifacts]
    H --> J
    I --> J
    J --> K[Record in registry]
```

1. **Fetch** the cask JSON; Git-download casks (all current ones are
   Google Fonts) skip download+checksum and clone sparsely instead.
2. **Download** with progress callbacks; verify SHA-256 against the
   published checksum (`no_check` ⇒ refuse, after downloading, exactly
   like the Bash original).
3. **Extract:** zip and tar.gz/tar.xz via libarchive; DMGs via
   `hdiutil attach` at a chosen mountpoint; `.pkg` is its own installer.
4. **Install artifacts** in declaration order (see
   [Reference → Artifact kinds](../reference/index.md#artifact-kinds)):
   `app` staged-copied to `/Applications`; `pkg` via `sudo installer`;
   link kinds symlinked (or copied when the source only exists in the
   ephemeral extraction dir); copy kinds copied (`copyfile`, APFS-clone
   first); fonts registered with fontd; wrappers/completions/scripts
   materialised as declared.
5. **Record** successful artifacts in the registry.

Privileged steps go through one helper (`runPrivileged`): it makes
sure sudo's credential cache is valid — prompting on `/dev/tty` when
the process has a controlling terminal, otherwise with a graphical
`osascript` hidden-answer dialog (and honouring `SUDO_ASKPASS` when
set) — and then runs the command with `sudo -n`. Sudo therefore never
tries to read a password from a background-process-group child (which
the kernel stops with SIGTTIN, hanging the install) or from a GUI
process that has no terminal to prompt on.

Removal mirrors this in reverse: artifacts in reverse order, then the
`uninstall` stanza (`pkgutil --forget`, `delete`/`trash` with glob and
variable expansion), fonts unregistered, root-owned files via `sudo rm`.

## Progress and cancellation

Frontends implement one small protocol — the kit never renders:

```swift
public protocol ProgressReporting: AnyObject, Sendable {
    func setMessage(_ message: String)
    func setProgressText(_ progressText: String?)
    func renderNow()
    func pause()   // terminal needed by a subprocess (sudo, git)
    func resume()
}
```

- **CLI:** `Spinner` renders one stderr line (`⠙ Downloading … [####------] 42%`),
  terminals only; `pause()`/`resume()` bracket subprocesses that need
  the terminal.
- **GUI:** `GUIReporter` coalesces bursts into one pending main-queue
  delivery, then hops to the main actor to update stage/fraction/task
  cards. Completion is driven by the detached task's exit
  (`installDidFinish`), never by callbacks — a dropped callback can
  never strand a task in “running”.

## Copying and extraction

- **Copying (`Copying.swift`):** public `copyfile()` with
  `COPYFILE_ALL | COPYFILE_RECURSIVE`, trying `COPYFILE_CLONE` (APFS CoW)
  first — same metadata fidelity `ditto` had, in-process.
- **Extraction (`ArchiveExtractor.swift`, via `CLibArchive`):**
  libarchive streaming with strict hardening (see
  [Reference → Security notes](../reference/index.md#security-notes)):
  escape-proof paths, deferred in-tree symlinks, no devices/encrypted
  entries, permissions masked to `0o777`.
- `CachePaths` resolves `~/.cache/spigot` + the
  `~/.local/share/spigot` prefix from `$HOME`, mirroring the Bash layout.

## External tools

Copying/extraction are in-process. What still shells out — because it
needs admin, a private framework, or is arbitrary code by definition:

| Tool | Why it stays a subprocess |
|---|---|
| `hdiutil` | No public DMG-mount API (`DiskImageKit` is the ASIF container format) |
| `sudo installer`, `sudo pkgutil` | PackageKit is private; installs need privilege |
| `sudo rm`, `sudo <script>` | Privilege escalation / arbitrary cask scripts |
| `git` | Font-cask clones (no SDK git library) |
| Completion generators | Arbitrary executables declared by the cask |

## Threading

- The kit's work is synchronous/blocking (`Process.waitUntilExit`,
  hashing, copying) except downloads, which are `async`.
- Frontends must therefore run it off the main actor: the GUI uses
  `Task.detached(priority: .utility)` for install/remove and hops back
  only to publish state. (A plain `Task {}` inside a `@MainActor` model
  inherits the main actor and freezes the UI — this bug shipped once;
  see the git history.)
- `BrewAPI`, `Cask`, `CachePaths`, `ArtifactOutcome` are `Sendable` so
  detached work can cross actors safely.

Next: [Reference](../reference/index.md)

