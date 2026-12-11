---
icon: lucide/rocket
---

# Getting started

Everything you need to run Spigot — the CLI, the GUI app, and the library they share — on macOS 14 or later.

## Requirements

- **macOS 14+** (the package declares `.macOS(.v14)`; the GUI uses
  `NavigationSplitView` and modern Swift concurrency).
- **Swift 6.4 toolchain** (Xcode 26/27 or a standalone Swift toolchain;
  `Package.swift` declares `swift-tools-version: 6.4`).
- **Node.js 20+** only if you want to build this documentation site.
- For the `.app` bundle: **Xcode** (or `xcodebuild`) and
  **[XcodeGen](https://github.com/yonaskolb/XcodeGen)** (`brew install xcodegen`)
  to regenerate `SpigotApp.xcodeproj` from `project.yml`.

!!! note "No Homebrew required"

    You do **not** need Homebrew installed. Spigot talks to the Homebrew
    Cask API (`formulae.brew.sh`) directly and installs into its own
    prefix. The only external tools it shells out to are macOS system
    tools that ship with every install — see
    [Library → External tools](../library/index.md#external-tools).

## Install the CLI

```sh
swift build -c release
install -m 0755 .build/release/spigot ~/.local/bin/spigot
```

Put Spigot's own `bin` on your `PATH` so prefix binaries (e.g. `herdr-app`)
run by name:

```sh
export PATH="$HOME/.local/share/spigot/bin:$PATH"
```

## Run the GUI app

=== "SwiftPM (quick)"

    ```sh
    swift run SpigotApp
    ```

=== "Xcode (.app bundle)"

    ```sh
    xcodegen generate          # after editing project.yml
    open SpigotApp.xcodeproj
    ```

    Run the **SpigotApp** scheme, or build a signed/unsigned bundle:

    ```sh
    xcodebuild -project SpigotApp.xcodeproj \
      -scheme SpigotApp -configuration Release build
    ```

    The bundle is `com.farthergate.spigot`, ad-hoc signed, hardened-runtime
    on, and intentionally **unsandboxed** — installs need `sudo`/`hdiutil`.

## First installs

```sh
spigot search aldente      # find casks by token (regex)
spigot info firefox        # name, description, artifacts it would install
spigot install stats       # download → verify → extract → install
spigot installed           # list recorded installs (offline, from the registry)
spigot remove stats        # remove exactly what was installed
spigot clean               # delete the download cache
```

In the GUI, search from the toolbar, click **Install**, and watch the
**Tasks** popover (bottom of the sidebar) — installs queue serially, and
completed tasks stay until you dismiss them.

## Where things live on disk

| Path | Used for |
|---|---|
| `~/.cache/spigot/dl/<cask>/` | Downloaded files (checksum-verified) |
| `~/.cache/spigot/extract/<cask>/` | Extracted/staged payloads |
| `~/.cache/spigot/mnt/<cask>/` | DMG mount points (detached after install) |
| `~/.cache/spigot/staging/` | Staged copies before atomic replace |
| `~/.local/share/spigot/` | Spigot prefix (`$HOMEBREW_PREFIX`): `bin/`, completions, … |
| `~/.local/share/spigot/installed.json` | Installed-cask registry (both frontends) |
| `/Applications/*.app` | App artifacts |

`spigot clean` deletes only `~/.cache/spigot`. Installed artifacts and the
registry survive a clean by design.

## Building the documentation

```sh
pip install zensical   # or: uvx zensical
zensical build         # → site/
zensical serve         # local preview with live reload
```

Next: [CLI guide](../cli/index.md) · [GUI guide](../gui/index.md) · [Library](../library/index.md)

