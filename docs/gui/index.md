---
icon: lucide/app-window
---

# GUI app (`SpigotApp`)

`SpigotApp` is a SwiftUI frontend colocated in this package, built over the
same `SpigotKit` library as the CLI — it never shells out to the `spigot`
binary. Bundle id `com.farthergate.spigot`; see
[Getting started](../getting-started/index.md) for build/run options.

## Window layout

A `NavigationSplitView` with three columns:

1. **Sidebar** — Search / Installed sections, with the **Tasks** button
   pinned to the bottom (see below).
2. **List column** — search results or tracked installs. Drag the divider
   between the list and detail columns to resize it (200–600pt, with the
   detail pane kept at least 320pt wide when the window allows; the width
   is remembered across launches). Double-click the divider to reset it
   to the default 308pt.
3. **Detail column** — the selected cask, or the live install view.

### Search

- Toolbar search field (⌘K-style, debounced 250ms) regex-matches cask
  tokens against the cached cask list (one list fetch, then instant
  filtering).
- Rows lead with the **friendly name**, then token, then description —
  one per line so long names/tokens don't overflow. A green ✓ marks
  already-tracked casks; a spinner marks the one currently installing.
- Selecting a row loads its detail pane: friendly name, token ·
  description, version chip, meta chips (SHA-256 verified, archive kind,
  Installed), the artifact list with per-kind icons, Details
  (homepage, source), an orange **Install** button under the version,
  and **View cask JSON** inline with the badges.

### Installing

While a cask installs, its detail pane switches to **Installing <Name>**
with a **Cancel** button top-right, overall percentage and bar, and the
four-step checklist (Download → Check SHA-256 → Extract disk image →
Install …) driven live by library progress messages. Cancel is
cooperative: it stops between download chunks and artifacts; an
in-flight subprocess is not killed.

### Installed

- Built entirely from the registry (`installed.json`) — the list is the
  source of truth. Each row shows friendly name, token, version ·
  Installed, and a trailing **trash button** (with confirmation) that
  removes the whole cask, mirroring `spigot remove`.
- While the cache is non-empty, an ephemeral **banner** sits above the
  list (“*N* in cache — `~/.cache/spigot`”) with a trash button that runs
  `clean`. It disappears once the cache is empty.
- Selecting a cask shows its details: version, Installed chip, recorded
  artifacts (refreshed from the live cask when online), homepage/source,
  install date, and a destructive **Remove** button top-right.

## Tasks popover

Installs are **serial**: clicking Install while one is running queues
the next cask instead of dropping the request. All work — running,
queued, finished, failed, cancelled — is listed in the popover opened
from the sidebar's **Tasks** button:

- **Running:** spinner, live stage text, download bar; **Cancel**.
- **Queued:** clock icon; **Cancel** removes it from the queue.
- **Finished / Failed / Cancelled:** terminal icons; **Dismiss**.
- **Dismiss All** (header) clears every terminal-state task, leaving
  queued/running work untouched.

The sidebar button itself reflects state: spinner + count while work is
active, green ✓ + count when only completed-but-undismissed tasks
remain, and nothing when the list is empty.

## Installed-app tracking

Both frontends record successful installs in
`~/.local/share/spigot/installed.json` (inside the prefix, so `clean`
keeps it): token, friendly name, description, version, install date,
and the artifacts that succeeded. `remove` deregisters on success.
CLI and GUI installs therefore appear in each other's lists. Installs
made before tracking existed are not listed until reinstalled.

## Architecture (MVVM + services)

```text
Sources/SpigotApp/
├── Models/        SidebarSection, ActivityTask/TaskStatus, InstallStage
├── Services/      CaskService · RegistryService · CacheService
│                  InstallService · ProgressReporter · ErrorFormatting
├── ViewModels/    AppModel (coordinator)
│                  SearchViewModel · InstalledViewModel
│                  TasksViewModel · InstallViewModel
├── Views/         SearchColumnView · InstalledColumnView · CaskDetailView
│                  InstallingView · InstalledDetailView · Tasks*
├── Components/    Tile, Chip, SectionLabel, ArtifactRow, DetailRow, EmptyState
├── Theme.swift    colors (dark-mode adaptive system colors + brand orange)
└── SpigotApp.swift  @main entry point
```

- Views bind to their feature view model plus small injected closures
  (e.g. `isInstalled`, `onCancelTask`), so each is previewable alone.
- `AppModel` owns the services + child VMs and forwards each child's
  `objectWillChange`, so root-view updates repaint on any child change.
- Install/remove work runs in detached utility tasks; the reporter
  marshals progress to the main actor (coalesced). See
  [Library → Threading](../library/index.md#threading).

## Dark mode

All surfaces use adaptive system colors (`labelColor`, `separatorColor`,
`controlColor`, system tints) except the brand orange accent and the
per-cask tile palette, so the app follows Light/Dark automatically.

## Known limits

- Cooperative cancellation only (see Installing above).
- Bare executable in SwiftPM; the Xcode bundle is ad-hoc signed and
  unsandboxed by necessity (`sudo`/`hdiutil` installs).
- Pre-tracking installs aren't in the registry until reinstalled.

Next: [Library](../library/index.md) · [Reference](../reference/index.md)

