---
icon: lucide/book-open
---

# Reference

## Repository layout

```text
spigot/
├── Package.swift              SwiftPM manifest (library + CLI + app)
├── project.yml                XcodeGen spec → SpigotApp.xcodeproj
├── SpigotApp.xcodeproj/       Generated Xcode project (regenerate, don't hand-edit)
├── Sources/
│   ├── SpigotKit/             Library: BrewAPI, Cask, Installer, Commands,
│   │                          InstalledRegistry, ArchiveExtractor, Copying, Progress
│   ├── CLibArchive/           C shim: libarchive declarations + modulemap
│   ├── spigot/                CLI: main, CLICommands, Spinner, Formatting
│   └── SpigotApp/             GUI: Models · Services · ViewModels · Views · Components
├── Tests/SpigotKitTests/      Registry + engine tests (Swift Testing)
├── docs/                      This site (Zensical)
├── zensical.toml
└── .github/workflows/         release.yml (tag → unsigned .app zip)
```

## Paths and environment

| Path | Meaning |
|---|---|
| `~/.cache/spigot/dl/<cask>/` | Downloads |
| `~/.cache/spigot/extract/<cask>/` | Extraction/staging of payloads |
| `~/.cache/spigot/mnt/<cask>/` | DMG mount points |
| `~/.cache/spigot/staging/` | Atomic-copy staging (`<name>.spigot-new`) |
| `~/.local/share/spigot/` | Prefix (`$HOMEBREW_PREFIX`): `bin/`, completions |
| `~/.local/share/spigot/installed.json` | Installed-cask registry |

`HOME` is taken from the environment (falling back to
`FileManager.homeDirectoryForCurrentUser`), matching the Bash original.
`spigot clean` deletes only the cache directory.

## Artifact kinds

Kinds come from the cask JSON's `artifacts` objects (first sorted key,
ignoring the companion `target` key). Silent kinds are skipped:
`zap`, `uninstall`, pre/postflight (+ `*_steps` spellings),
`generated_script`.

| Kind | Install behaviour |
|---|---|
| `app` | Staged copy to `/Applications` (honours `target`) |
| `pkg` | `sudo installer -pkg … -target /` |
| `binary`, `manpage`, `*_completion` | Symlink if source lives in an installed app, else copy to declared target |
| `font` | Copy to `~/Library/Fonts` + register with fontd |
| `suite`, `qlplugin`, `prefpane`, `screen_saver`, `service`, `dictionary`, `keyboard_layout`, `input_method`, `colorpicker`, audio plugins, `app_image`, `artifact` | Copy to kind's default directory (or `target`) |
| `command_wrapper` | Generated wrapper script at `target` |
| `installer` (script) | Run script (`sudo` if declared); `manual` ⇒ reported failing |
| `generate_completions_from_executable` | Run generator, write output to completion destinations |
| anything else | Reported as failing with its JSON |

Variables `$APPDIR`, `$HOME`, `$HOMEBREW_PREFIX` expand in sources and
targets; nested `{"target": …}` and sibling `target:` spellings both
work. Removal walks artifacts in reverse, then applies `uninstall`
`delete`/`trash`/`pkgutil` directives (globs expanded); `zap` and
process directives (`quit`, `launchctl`) are intentionally untouched.

Downloads are identified by extension first, then magic bytes (ZIP
`PK`, gzip `1F 8B`, `xar!`, DMG `koly` trailer) whenever no supported
extension ends the file name — including hash-suffixed names like
Steam's `appdmg_osx.zip.<sha1>`, whose zip prepends 20 bytes before its
first local header. A cask's declared `container nested:` archive is
extracted/mounted next and artifacts are installed from it.
Git casks (`.git` URL or `using: git`) are shallow/sparse-cloned and
skip checksum verification.

## Security notes

- **Downloads** are SHA-256-verified before extraction; `no_check`
  casks are refused (Git casks excepted — there is no checksum to check).
- **Archives** are treated as hostile: `ArchiveExtractor` rejects
  absolute/`..` escapes, unsafe symlink targets (links are deferred
  until all files are written), device/fifo/socket entries, encrypted
  entries; modes are masked to `0o777`; ownership is never honored.
- **Staged copies** live in the cache (never beside the destination)
  so a staged `.app` can't register a LaunchServices ghost; replacement
  is stage-then-rename.
- **Removal** refuses protected paths (`/`, `/Applications`, `/Library`,
  `$HOME`) and never follows symlinks when deleting.
- **GUI bundle** is ad-hoc signed, hardened-runtime, unsandboxed —
  installs need `sudo`/`hdiutil` by design.

## Releases (GitHub Actions)

`.github/workflows/release.yml` runs on `v*` tags:

1. macOS runner + latest-stable Xcode, Homebrew XcodeGen,
   `xcodegen generate`.
2. Release build with signing disabled (unsigned `.app`);
   `MARKETING_VERSION` stamped from the tag (leading `v` stripped).
3. Verify bundle (id, version, icon), zip with `ditto -c -k`,
   publish a GitHub Release with auto-generated notes (Gatekeeper
   instructions included; `-`-suffixed tags become prereleases).

To cut a release: `git tag v0.4.0 && git push origin v0.4.0`.

## Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| “Cask 'x' not found.” | Bad token, or offline — any fetch failure reads as not-found (Bash-compatible) |
| “This cask doesn't publish a checksum…” | `no_check` cask; use Homebrew for it |
| Gatekeeper blocks the downloaded app | Unsigned build: right-click → Open, or `xattr -dr com.apple.quarantine` |
| Binary not found by name after install | `~/.local/share/spigot/bin` not on `PATH` |
| GUI Installed list missing an app | Pre-tracking install — reinstall to register it |
| DMG stays mounted after a failure | `hdiutil detach ~/.cache/spigot/mnt/<cask>` (or `spigot clean`) |

## Building & testing

```sh
swift build            # library + CLI + app executable
swift build -c release && install -m 0755 .build/release/spigot ~/.local/bin/spigot
swift test             # 69 tests (Swift Testing)
xcodegen generate && xcodebuild -project SpigotApp.xcodeproj \
  -scheme SpigotApp -configuration Release build   # the .app bundle
zensical build         # this site → site/
```

Back to [Overview](../index.md) · [Library](../library/index.md)

