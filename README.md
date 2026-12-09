# spigot

A tiny Homebrew Cask installer for macOS, written in Swift. It installs
`.app` bundles and `.pkg` installers directly from the Homebrew Cask API,
without needing Homebrew itself.

## Usage

```
spigot <command> [arguments...]

Commands:
install <package>    Install a package.
info <package>       View info about a package.
search <query>       Search for packages by token.
```

(`i`, `in` and `s` work as short aliases for the three commands.)

For example:

```
spigot search aldente
spigot info firefox
spigot install stats
```

Downloads are cached under `~/.cache/spigot/` (`dl/`, `extract/`, `mnt/`),
exactly as in the original Bash version, and are SHA-256 verified against
the checksum published by Homebrew before anything is installed. Casks that
publish no checksum (`no_check`) are refused, as before.

Casks whose URL is a Git repository (all 536 in the tap are font casks
cloning e.g. `google/fonts.git` with `sha256: "no_check"`) are cloned
rather than downloaded as a file: a shallow clone of the `url_specs`
branch, sparse when the cask only stages part of the repo (`only_path`,
as the Google Fonts casks do with e.g. `ofl/literata` — so
`font-literata` fetches a few MB, not the whole fonts repo). Artifact
sources are then relative to the `only_path` subdirectory. There is no
checksum to verify for a moving Git HEAD, so the signature step is
skipped for these.

Besides `app` and `pkg` artifacts, spigot installs the other file-based
artifact kinds — `binary`, `manpage`, shell completions (including
completions generated from the executable), `font`, `suite`, `qlplugin`,
`prefpane`, `screen_saver`, `service`, `dictionary`, `keyboard_layout`,
`input_method`, `colorpicker`, audio plugins, `app_image`, generic
`artifact`s, `command_wrapper`s, and script `installer`s — honoring each
artifact's `target` and expanding `$APPDIR`, `$HOME` and
`$HOMEBREW_PREFIX`. Binaries, manpages and completions that live inside an
installed app are symlinked (as Homebrew does); sources that only exist in
the download's extraction directory are copied instead, so they keep
working after the cache is cleaned. Manual (`installer … manual`)
artifacts still can't be driven automatically and are reported as failing.

There is no Homebrew installation, so `$HOMEBREW_PREFIX` is spigot's own
prefix: **`~/.local/share/spigot`**. For example, a `binary` targeting
`$HOMEBREW_PREFIX/bin/herdr-app` installs to
`~/.local/share/spigot/bin/herdr-app`. Put that `bin` directory on your
`PATH` to run such binaries by name:

```
export PATH="$HOME/.local/share/spigot/bin:$PATH"
```

## Building

Requires a Swift toolchain (the package declares `swift-tools-version: 6.4`).

```
swift build -c release
install -m 0755 .build/release/spigot ~/.local/bin/spigot
```

Tests:

```
swift test
```

## Implementation notes

This is a Swift port of the Bash script formerly at `~/.local/bin/spigot`
(a copy is kept at `~/.local/bin/spigot.bash`). The user-facing behaviour —
commands, output, exit codes, cache layout — is preserved, but the external
tool dependencies are gone: where Bash shelled out to `curl`, `jq`,
coreutils' `basename` and perl's `shasum`, the Swift version uses
`URLSession`, `JSONDecoder` and CryptoKit. The only remaining subprocesses
are macOS's own `ditto` (app copies and zip extraction, which preserve
bundle symlinks and signatures), `tar`, `hdiutil` and `sudo installer`.

Intentional deviations from the Bash version, all in cases it mishandled:

- `app "Foo.app", target: "Bar.app"` is honored in both of the API's
  spellings (nested `{"target": ...}` and the sibling `target` key), not
  only the nested one.
- The `*_steps` preflight/postflight artifact kinds are ignored like their
  Bash-era counterparts instead of failing the install.
- Artifact kinds beyond `app`/`pkg` are installed (see above) instead of
  being reported as `unknown … not ok`; `$HOMEBREW_PREFIX/Caskroom/...`
  source paths map back onto the extraction directory.
- Downloads whose URL has no file-name extension (e.g. VS Code's `.../stable`
  zip or Raycast's `.../download` DMG) are identified by magic bytes
  (ZIP/gzip/`xar!`/`koly`) instead of being rejected.
- An invalid `search` query or a failed cask-list fetch exits non-zero; in
  Bash these were masked by the exit status of the `curl | jq | while` pipeline.
- Download progress is reported on stderr in a `[####------] 42%` format
  rather than curl's bar.
