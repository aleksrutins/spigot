---
icon: lucide/terminal
---

# CLI (`spigot`)

The `spigot` executable is a thin terminal frontend over `SpigotKit`:
argument parsing, a stderr spinner, and summary formatting live in the
CLI target (`Sources/spigot/`); all install/remove/search work is library
code. See [Library](../library/index.md) for the engine.

## Usage

```text
spigot <command> [arguments...]

Commands:
install <package>    Install a package.
info <package>       View info about a package.
search <query>       Search for packages by token.
installed            List installed packages.
remove <package>     Remove a package.
clean                Delete the cache.
```

Aliases: `i`, `in`, `s` for `install`/`info`/`search`; `rm` and
`uninstall` for `remove`; `list` and `ls` for `installed`. Running with
no/invalid command prints usage
and exits `0`; a missing required argument prints usage and exits `1`.

## Commands

### `search <query>`

Prints matches as a `token / name / description` table sized to the
terminal. The query is a **regular expression** matched against cask
tokens (the equivalent of Homebrew's token search). One request to the
cask-list endpoint serves every match — entries already carry name and
description, so rows stream with no per-match fetches. Matches recorded
as installed carry a green `✓` after their token (the check counts
towards the token column's width).

```sh
spigot search aldente
spigot s 'firefox.*'
```

An invalid regex or a failed list fetch exits non-zero (a deliberate
deviation from the original Bash version, which masked those failures).
No matches prints nothing and exits `0`.

### `info <package>`

Prints the bold token and friendly name, the italic description, and a
bulleted list of the artifact file names it would install (green for
apps, blue with `*` for executables, as in `ls -F`). When the package is
recorded as installed, a green `✓ installed` follows the name:

```text
sourcetree - Atlassian SourceTree

Graphical client for Git version control

• Sourcetree.app
• stree*
```

### `installed`

Prints the recorded installs as a `token` / `name` / `version` /
`description` table sized to the terminal (sorted by token). The table
comes from the registry (`~/.local/share/spigot/installed.json`) alone —
no API fetch, so it works offline, and it lists exactly what `install`
recorded (in either frontend). With nothing installed it prints nothing
and exits `0`, like `search` with no matches. Aliases: `list`, `ls`.

### `install <package>`

Fetches the cask, downloads (or clones) its payload, verifies the
published SHA-256, extracts/mounts it, and installs every artifact.
While running, a single spinner line on stderr shows the current step —
`⠙ Downloading https://… [####------] 42%`, `Checking signature...`,
`Extracting`, `Installing app Foo.app` — pausing while subprocesses like
`sudo` or `git clone` need the terminal. On completion the spinner is
replaced by a summary list on stdout, one line per artifact:

```text
✓ Herdr.app
✓ herdr-app*
```

Failures get a red `✗`. When stdout/stderr are not terminals, no spinner
or progress bar is drawn — only the summary (and any error). Exit code is
`0` only if every artifact succeeded; partial failures exit `1`.

Refusals and errors (messages and streams match the original Bash tool):

| Case | Behaviour |
|---|---|
| `no_check` cask | Downloaded, then refused: *"This cask doesn't publish a checksum, so spigot won't install it."* |
| Checksum mismatch | Refused before anything is installed |
| Unknown download name | Magic-byte sniffing (ZIP/gzip/`xar!`/`koly`) instead of rejection |
| Extraction/mount failure | Named failure, non-zero exit |

### `remove <package>`

Walks the cask's declared artifacts in **reverse order** and removes what
they installed — apps from `/Applications`, prefix binaries/completions,
fonts (unregistered with fontd), and other copy/link artifacts at their
declared targets — with the same spinner + summary UI (🗑️ instead of ✓).

For `pkg` casks, whose payload files aren't declared by the artifact
itself, removal forgets the receipts in the cask's `uninstall` stanza
(`sudo pkgutil --forget`) and applies its `delete`/`trash` directives.
Removal is idempotent (missing files count as success), `zap`
preferences are left alone, root-owned files fall back to `sudo rm`, and
script/manual `installer` payloads are reported as failing since their
on-disk results aren't declared. A fully successful removal deregisters
the cask from `installed.json`.

### `clean`

Deletes the whole `~/.cache/spigot` download/extraction cache. Installed
artifacts and the `~/.local/share/spigot` prefix (including the registry)
are kept. Prints `🗑️ ~/.cache/spigot` on success.

## Exit codes

| Code | Meaning |
|---|---|
| `0` | Success (including usage with no/invalid command, `search` with no matches, and `installed` with an empty registry) |
| `1` | Missing required argument; any artifact failed; download/extract/mount/checksum failure; cask not found/invalid token; list-fetch or invalid-regex failure |

## Output streams

- **stdout:** summaries, `info`/`search` tables, download/signature/extract
  failure messages (matching the Bash original).
- **stderr:** the spinner (terminals only), API/not-found errors, usage on
  missing-argument errors.

Formatting (ANSI bold/green/blue, table widths, truncation) lives in the
CLI target (`Formatting.swift`, `Spinner.swift`, `CLICommands.swift`);
the library itself never renders — see
[Library → Progress and cancellation](../library/index.md#progress-and-cancellation).

