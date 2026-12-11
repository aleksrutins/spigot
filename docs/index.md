---
icon: lucide/home
---

# Spigot

![Spigot logo](assets/logo.png){ width="120" }

A tiny Homebrew Cask installer for macOS, written in Swift. Spigot installs
`.app` bundles and `.pkg` installers directly from the Homebrew Cask API —
**without needing Homebrew itself**.

Spigot ships as three pieces sharing one engine:

| Piece | What it is | Start here |
|---|---|---|
| **CLI** (`spigot`) | Terminal commands: `install`, `info`, `search`, `installed`, `remove`, `clean` | [CLI guide](cli/index.md) |
| **GUI app** (`SpigotApp`) | Native SwiftUI window: search, install queue, tracked installs | [GUI guide](gui/index.md) |
| **Library** (`SpigotKit`) | The shared engine both frontends are built on | [Library guide](library/index.md) |

!!! info "One engine, two frontends"

    The CLI and the GUI call the same `SpigotKit` functions. An install made
    in one frontend shows up in the other's **Installed** list, because both
    record into the same registry (`~/.local/share/spigot/installed.json`).

## Quick start

=== "CLI"

    ```sh
    swift build -c release
    install -m 0755 .build/release/spigot ~/.local/bin/spigot

    spigot search aldente
    spigot info firefox
    spigot install stats
    ```

=== "GUI app"

    ```sh
    swift run SpigotApp
    # or build the .app bundle:
    open SpigotApp.xcodeproj
    ```

## What Spigot does differently

- **No Homebrew required.** Casks are fetched from `formulae.brew.sh` and
  installed directly — apps to `/Applications`, binaries/completions/fonts
  and friends to Spigot's own prefix (`~/.local/share/spigot`).
- **Checksum-verified.** Every download is SHA-256 checked against the
  checksum Homebrew publishes before anything is installed; casks with no
  checksum (`no_check`) are refused.
- **Mostly in-process.** Copying uses the public `copyfile` API and
  extraction uses libarchive; the only remaining subprocesses are the ones
  that genuinely need them (`hdiutil` for DMGs, `sudo installer`/`pkgutil`
  for packages, `git` for font casks).
- **Both frontends, one registry.** Installs are tracked in
  `~/.local/share/spigot/installed.json`, so the GUI's Installed list and
  CLI removals always agree.

## Documentation map

- [Getting started](getting-started/index.md) — requirements, building all
  three targets, first installs, and where files live on disk.
- [CLI](cli/index.md) — every command, output format, exit codes.
- [GUI app](gui/index.md) — windows, queue, Tasks popover, tracking.
- [Library](library/index.md) — `SpigotKit` architecture, public API,
  install/remove pipelines, progress + cancellation.
- [Reference](reference/index.md) — file layout, cache/prefix paths,
  artifact kinds, CI releases, troubleshooting.
