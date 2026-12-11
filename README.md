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
installed            List installed packages.
remove <package>     Remove a package.
clean                Delete the cache.
```

(`i`, `in` and `s` work as short aliases for the first three commands;
`remove` also answers to `rm` and `uninstall`, and `installed` to
`list` and `ls`.)

For example:

```
spigot search aldente
spigot info firefox
spigot install stats
spigot installed
```

While installing (in a terminal), a single spinner line on stderr shows
the current step — e.g. `⠙ Downloading https://… [####------] 42%`,
`Checking signature...`, `Extracting`, `Installing app Foo.app` — pausing
while subprocesses like `sudo` or `git clone` need the terminal. When the
install finishes, the spinner is replaced by a summary list on stdout, one
line per artifact:

```
✓ Herdr.app
✓ herdr-app*
```

App artifact names are shown in green and executables in blue with a
trailing `*` (as in `ls -F` output); failures get a red ✗ instead of the
green ✓. `remove` and `clean` summaries use a 🗑️ instead of the ✓.
When stdout/stderr are not terminals, no spinner or progress bar
is drawn and only the summary list (and any error) is printed.

`spigot info <package>` prints the bold token and name, the italic
description, and a bulleted list of the artifact file names it would
install (same coloring); when the package is installed, a green
`✓ installed` follows the name:

```
sourcetree - Atlassian SourceTree

Graphical client for Git version control

• Sourcetree.app
• stree*
```

`spigot search <query>` prints the matches as a table with `token`,
`name` and `description` columns, sized to the terminal width. Rows are
streamed (header first, then one row per match as it's processed) from a
single cask-list request, whose entries already carry the name and
description — no per-match fetches. Packages recorded as installed
carry a green `✓` after their token.

`spigot installed` (aliases `list`, `ls`) prints the packages recorded
in the installed-cask registry as a `token` / `name` / `version` /
`description` table (sorted by token), read from
`~/.local/share/spigot/installed.json` alone — no network fetch, so it
works offline. With nothing installed it prints nothing.

`spigot remove <package>` (aliases `rm`, `uninstall`) walks the cask's
declared artifacts in reverse order and removes what they installed —
apps from `/Applications`, prefix binaries/completions, fonts (also
unregistering them with fontd), and the other copy/link artifacts at
their declared targets — with the same spinner + summary UI as install.
For `pkg` casks, whose payload files aren't declared by the artifact
itself, it forgets the package receipts listed in the cask's `uninstall`
stanza (`sudo pkgutil --forget`) and then applies that stanza's `delete`
and `trash` file-removal directives. Root-owned files fall back to
`sudo rm`. Removal is idempotent (already-missing files count as
success), `zap` preferences are left alone, and script/manual
`installer` payloads are reported as failing since their on-disk results
aren't declared. `spigot clean` deletes the whole `~/.cache/spigot`
download/extraction cache (installed artifacts and the
`~/.local/share/spigot` prefix are not cache and are kept).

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

## GUI app

`SpigotApp` is a SwiftUI frontend colocated in this package, built over the
same `SpigotKit` library as the CLI (no shelling out to the CLI):

```
swift run SpigotApp
```

It mirrors the CLI's commands as a three-column window: a sidebar
(Search / Installed), a cask list, and a detail pane. The list column
is resizable by dragging the divider next to the detail pane
(double-click the divider to reset it to its default width); the
chosen width is remembered across launches. Search queries the
Homebrew Cask API by token; Install downloads, checksum-verifies, and
installs with a progress view and step list (Cancel is cooperative — it
stops between download chunks and artifacts); Installed lists tracked
casks with a per-cask trash action, a detail pane (artifacts, homepage,
install date), and — while the cache is non-empty — a banner above the
list showing the cache size with a trash button that runs `clean`.

### Installed-app tracking

Both frontends record successful installs in a registry at
`~/.local/share/spigot/installed.json` (inside the Spigot prefix, so
`clean` keeps it): token, friendly name, description, version, install
date, and the artifacts that succeeded. `remove` deregisters the token
on success. The GUI's Installed list is built from this registry, so
CLI installs show up in the app and vice versa. Installs made before
tracking existed are not listed until reinstalled.

### Xcode / .app bundle

`SpigotApp.xcodeproj` (generated from `project.yml` with XcodeGen) builds
the GUI as a proper `SpigotApp.app` (`com.farthergate.spigot`), depending
on the local `SpigotKit` package product:

```
open SpigotApp.xcodeproj        # or: xcodegen generate, after editing project.yml
xcodebuild -project SpigotApp.xcodeproj -scheme SpigotApp -configuration Release build
```

Signing is ad-hoc (`CODE_SIGN_IDENTITY = "-"`, no team required) and the
app is intentionally **not sandboxed** — installs shell out to `git`,
`sudo installer`, and `pkgutil`, which a sandboxed app cannot do.
Hardened runtime is on. The built app lands in DerivedData under
`Build/Products/<configuration>/SpigotApp.app`; Archive from Xcode (or
the Release `xcodebuild` above) for distribution.

## Documentation

Full documentation (architecture, CLI/GUI/library guides, reference) is
built with [Zensical](https://zensical.org) from `docs/`:

```
pip install zensical
zensical build    # → site/
zensical serve    # local preview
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
(a copy is kept at `~/.local/bin/spigot.bash`). The commands, exit codes
and cache layout are preserved (install output has been redesigned as a
spinner plus summary list, see above), but the external tool dependencies
are gone: where Bash shelled out to `curl`, `jq`,
coreutils' `basename` and perl's `shasum`, the Swift version uses
`URLSession`, `JSONDecoder` and CryptoKit. App copies use the public
`copyfile` API and zip/tar extraction uses libarchive in-process; the
only remaining subprocesses are `hdiutil` (DMG mounting), `git` (font
casks), and privileged `sudo installer`/`pkgutil` calls. Privileged
commands never prompt through sudo itself (a `Process` child sits in a
background process group, so its terminal reads are stopped outright,
and the GUI app has no terminal at all): spigot validates credentials
first — reading the password from `/dev/tty` in the CLI, or from a
graphical hidden-answer dialog when there is no controlling terminal,
or via a configured `SUDO_ASKPASS` helper — then runs each command
with `sudo -n` against sudo's credential cache.

Intentional deviations from the Bash version, all in cases it mishandled:

- `app "Foo.app", target: "Bar.app"` is honored in both of the API's
  spellings (nested `{"target": ...}` and the sibling `target` key), not
  only the nested one.
- The `*_steps` preflight/postflight artifact kinds are ignored like their
  Bash-era counterparts instead of failing the install.
- Artifact kinds beyond `app`/`pkg` are installed (see above) instead of
  being reported as `unknown … not ok`; `$HOMEBREW_PREFIX/Caskroom/...`
  source paths map back onto the extraction directory.
- Downloads whose URL has no supported file-name extension (e.g. VS Code's
  `.../stable` zip, Raycast's `.../download` DMG, or Steam's
  `appdmg_osx.zip.<sha1>` — whose zip also prepends 20 bytes before its
  first local file header) are identified by magic bytes (ZIP/gzip/xz/
  `xar!`/`koly`) instead of being rejected; a cask's declared `container
  nested:` archive (Steam's `SteamMacBootstrapper.tar.gz`) is then
  extracted/mounted and its artifacts installed from there.
- An invalid `search` query or a failed cask-list fetch exits non-zero; in
  Bash these were masked by the exit status of the `curl | jq | while` pipeline.
- Install output is a spinner with an integrated `[####------] 42%`
  download bar (stderr, terminals only), replaced at the end by a
  `✓ [kind] name` summary list, rather than the Bash version's per-step
  `ok`/`not ok` lines.
