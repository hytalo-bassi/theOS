# Architecture

theOS is a thin integration layer around independent programs. There is no
supervisor daemon and no shared rendering toolkit. `theos-sessiond` is an
optional canonical settings service for the top bar and launcher; Niri and `osd`
continue to own their own configuration. Each program owns one concern and
communicates through Wayland, Niri's IPC, Quickshell IPC, D-Bus, or a small Unix
socket.

## Repository domains

| Directory | Domain |
| --- | --- |
| `osd/` | Rust OSD crate |
| `sessiond/` | Optional canonical configuration service |
| `shell/topbar/` | Quickshell top bar |
| `shell/launcher/` | Resident Quickshell launcher |
| `niri/` | Niri configuration and layout helper |
| `core/` | Shared schemas/session scripts; currently reserved |
| `scripts/` | Build/install tooling |
| `docs/` | Architecture and development documentation |

## Responsibilities

| Component | Owns | Does not own |
| --- | --- | --- |
| **Niri** | Window and column management, workspaces, outputs, input, keybinds, layer-shell hosting | Top-bar rendering, OSD rendering |
| **Quickshell top bar** | Persistent UI, module layout, Niri state mirror, top-bar IPC | Window management, OSD lifecycle |
| **Quickshell launcher** | One resident window, `launcher` IPC target, lazy application catalog and views | Niri state, OSD lifecycle, new daemon/config selector |
| **`osd`** | Transient keyboard-layout overlay, its renderer, its IPC singleton | Persistent UI, Niri state, notifications other than keyboard layout |
| **`theos-sessiond`** | Canonical configuration in the `config.quickshell_topbar` and `config.launcher` namespaces | Rendering, module config ownership, Niri state |
| **Makefile / install helper** | Build, test, and user-local installation | Runtime supervision |

## Data flow

### Keyboard-layout OSD

```text
Alt+Space
  -> ~/.config/niri/scripts/layout-switch-osd
       -> niri msg action switch-layout next
       -> niri msg keyboard-layouts
       -> osd keyboard-layout <ACRONYM> <NAME>
            -> connect to $XDG_RUNTIME_DIR/osd/osd.sock
               (or become the transient server)
            -> render one layer-shell panel
            -> exit after the configured timer
```

Niri does not expose a synchronous layout-change callback to a keybind, so the
helper performs the switch and then queries the new layout. `osd` receives only
the final acronym and name; it never talks to Niri.

The first `osd` invocation binds the socket and becomes a short-lived server.
Subsequent invocations send a length-prefixed message, receive an
acknowledgement, and exit. The server resets its visibility timer on each
update and exits when the panel has faded out. There is no idle daemon.

### Top bar

```text
Niri startup
  -> qs -n -d -c topbar
       -> ~/.config/quickshell/topbar/shell.qml
            -> services/Config.qml  (reads configuration.source)
                 -> manual:    yq parses the local config.yaml
                 -> sessiond:  services/SessionConfig.qml
                      -> busctl GetSnapshot (initial canonical state)
                      -> theosctl watch --json (ConfigChanged events)
            -> services/Niri.qml    (niri msg --json event-stream)
            -> components/Section.qml + components/Slot.qml
            -> modules/*.qml        (loaded by kebab-case name)
```

`Niri.qml` maintains a local mirror of workspaces, windows, outputs, focus, and
the full-width window state used for auto-hide. User actions call
`niri msg action ...` through `Quickshell.execDetached`. The top bar never
modifies Niri state directly.

`Config.qml` resolves the selector file in this order:

1. `$TOPBAR_CONFIG`, if set.
2. `Quickshell.shellDir + "/config.yaml"` (normally
   `~/.config/quickshell/topbar/config.yaml`).

`configuration.source` selects `sessiond` (the default when absent) or
`manual`. The file is watched so a mode change takes effect without restarting
Quickshell. In manual mode only this file is parsed with `yq -o=json`. In
sessiond mode this file is used only for the selector; canonical values come
from the D-Bus API and local values are never treated as fallback data. A change
to an unreadable or unsupported selector resolves back to sessiond, so local
values from a previous manual session cannot remain authoritative. In manual
mode the same watcher re-parses local values.

`Slot.qml` converts a kebab-case module name (`window-name`) to a PascalCase QML
file (`WindowName.qml`) under `modules/`. A missing module logs a warning
instead of crashing the bar.

### Resident launcher

```text
Niri startup
  -> qs -n -d -c launcher
       -> shell/launcher/shell.qml
            Stage 0: ShellRoot + IpcHandler(target: launcher) + one PanelWindow
            Stage 1: qs ipc call launcher show|hide|toggle|visible
                     toggles window.visible; core/window are never recreated
            Stage 2: first activation creates LauncherView and initializes
                     DesktopEntries only then; icons decode in visible delegates
            Stage 3: favorites, recent, and power views instantiate on first open
            Stage 4: explicit cleanup releases transient query/selection state
                     without destroying the resident core

Mod+Space -> qs ipc -c launcher call launcher toggle
```

The launcher is loaded once and stays resident while hidden. `Controller.qml`
owns the single visible state; all control paths (IPC, keys, and clicks) call the
same functions. `show`, `hide`, `toggle`, and `visible` are deterministic under
rapid repeated commands. `query`, `key`, `view`, `select`, `activate`, `status`,
`stats`, `config`, `catalog`, and `cleanup` expose diagnostics and keyboard
behavior through the same target. A persistent socket client, rather than a new
`qs ipc` process, is used for latency measurement so the measured value is the
command-to-visible round-trip. The criterion requires a median under 100 ms;
each run's samples and median are recorded in the activation-latency evidence.
No hidden animation timer, catalog
scan, search, delegate creation, or icon decode runs between activations, and
blur is an optional `Loader` that is off the default path.

Keyboard directions now follow one derived spatial model. `Controller.selected`
is the single authoritative index, and page state is derived from it and the
grid-reported `pageCapacity`. `Controller.moveHorizontal()` follows row-major
order across rows and page boundaries; `Controller.moveVertical()` moves by
`Config.effectiveColumns` only inside the current page; `movePage()` handles
explicit horizontal paging; and `Controller.wheel()` maps vertical deltas to
page-local rows and Shift/horizontal deltas to row-major movement. Pointer hover
and clicks call the same `Controller.select()` path, with `selectionSource`
used only for visual emphasis. `SearchField` publishes `TextInput.activeFocus`
as `Controller.searchFocused`, so `Escape` can clear and blur a focused query
before it exits the launcher. `gridReport()` and `pageReport()` expose `page=`,
`pageStart=`, `displayedPageStart=`, `pagePhase=`, and `firstIndex=` to prove a
boundary crossing starts with the first unseen entry. The bounded delegate count
never changes during paging.

Page feedback is horizontal-only. `pageNavigated(direction)` is emitted only by
derived page changes from horizontal movement or explicit page controls, never
by vertical movement. `LauncherGrid` owns `displayedPageStart` as visual state:
on a visible page change the resident slots slide out to one side, then the new
slice enters from the opposite side, and only then does the owned mirror update.
While hidden, or during capacity/filter changes, the derived page is applied
immediately without animation. No delegate or icon is recreated by the slide.

Animations are deliberately finite. `LauncherView.resultsAnimation` and each
`AppDelegate.appearAnimation` are one-shot fades triggered only by result or
entry replacement while visible. `Controller` separates logical `visible` from
rendered `rendered`: `exitAnimation` fades `cardOpacity` once on hide or launch,
then unmaps the single window. A new `show` calls `exitAnimation.stop()` and
restores full opacity immediately, so no animation adds activation latency.
`timers()` includes `exitAnimation.running`, and the `animation` IPC method
exposes `visible`, `windowVisible`, `exitActive`, `cardOpacity`, and
`resultsActive` for criterion verification.

`Catalog.qml` delays `DesktopEntries.applications` until first activation. Only
a bounded viewport of delegates exists: `LauncherGrid.qml` reuses fixed
`AppDelegate` items and advances a window offset for keyboard navigation, so
sixty catalog entries do not create sixty icons. `Quickshell.iconPath()` resolves
a name and `Image.asynchronous` decodes it only in the visible delegate; missing
names use the theme fallback or the delegate's initial text badge. `Stats.noteIcon()`
counts each distinct decoded source once, so a later Ready notification from the
already-cached icon cannot be mistaken for a new decode after `resetStats()`.

`AppDelegate.qml` is the single tile used by the primary, favorites, and recent
grids. It places a large icon above a centered, single-line elided name with a
fixed gap, so long labels never overflow their cell. The base cell height is
`icon-size + 52`, which keeps three rows visible at the default 760×540 panel;
the effective height also grows when vertical spacing is large or a larger
`cell-height` cap is configured. The tile radius is derived from
`corner-radius`. Selection uses a low-opacity accent wash and a one-pixel accent
border, pointer hover uses a neutral lifted surface, and keyboard navigation
adds a small accent underline. `Controller.selectionSource` records whether the
shared selection came from a key or a click; no extra state store or icon path
is introduced.

`Config.qml` resolves the grid from additive keys rather than fixed geometry.
`configuredRows` and `content.columns` define the requested grid;
`effectiveColumns` reduces the column count when the popup cannot fit the
minimum cell width, and `effectiveMaxVisible` caps the viewport at
`content.max-visible` or `rows * columns`. `grid-spacing` is the base gap and
the two axis overrides inherit it when zero. Cell width and height overrides
are caps, so a small screen clamps them instead of overlapping or clipping
tiles. With `auto-height` enabled, the panel height starts from the configured
`window.height` for three rows and adds one effective cell height per extra
row; the layer-shell card still clamps to the output and the bottom navigation
keeps its own inset.

The canonical `config.launcher` schema and the sessiond bridge mirror these
keys with bounded integer/bool values. Manual mode resolves the same keys
through `Config.qml`, so both sources produce identical layout diagnostics and
hot-reload behaviour.

The launcher surface is one transparent, full-screen layer-shell window whose
only input region is the floating popup card. Horizontal centring, configured
width/height, and a configured top margin are applied to the card and clamped
to the output; the window itself is never recreated when these values change.
The card uses the configured background colour and opacity, optional blur, a
subtle border, and a shared inner padding for the search field, content area,
and bottom navigation. Two dividers keep those areas visually distinct without
adding extra surfaces.

`BottomBar.qml` renders the configured bottom actions through `NavButton.qml`, a
narrow extraction of the topbar's spaced-slot and subtle-active-surface patterns.
`NerdGlyph.qml` renders the four direct `FiraCode Nerd Font` code points
`U+F0570`, `U+F04CE`, `U+F02DA`, and `U+F0425`; theme-icon lookup remains only
in application catalog delegates. The topbar has no directly importable
`IconButton` or `RoundedButton`, and Quickshell component imports are config-root
relative, so the launcher keeps its own small tile instead of duplicating the
full topbar style system. All colours, type, radius, spacing, and margins come
from the launcher `Config` singleton. `Controller.setView()` remains the single
view switch path. Power is only one possible action: its loader and action list
stay in `PowerView.qml` and are not consulted by the application grid.

Phase 7 adds a derived token layer to the launcher `Config` singleton. Font
family/size and foreground mirror the topbar defaults; radii, spacing, divider,
and state opacities are named once and consumed by `SearchField`,
`LauncherGrid`, `AppDelegate`, `NavButton`, `BottomBar`, and `LauncherView`.
This is a visual-language alignment only: no topbar source, module style
precedence, shader, or IPC behaviour is changed, and launcher components still
cannot import topbar-local QML files because Quickshell imports are
config-root relative.

Phase 8 makes that token layer configurable. `Config.qml` resolves a `visual`
block from either the manual file or the `config.launcher` canonical values,
coerces every leaf to its declared type and range, and exposes it through the
same named properties. `SessionConfig.qml` maps each canonical snake_case key
to its kebab-case `visual.*` path, and `sessiond/schemas/config.launcher.json`
declares the defaults and bounds. Components and views consume only those
properties; no private colour or state opacity remains. The existing
`FileView` and `ConfigChanged` transports provide reload without recreating the
window, content loader, catalog, delegates, or icon cache. The verification-only
`animationDurationOverride` continues to override `animation_duration` so
criterion checks can sample one-shot transitions deterministically. Criterion
checks may also call `freezeCatalogWatch` to ignore unrelated `DesktopEntries`
scan bursts while comparing lifecycle counters; normal UI paths never call it.

`SearchField.qml` is launcher-specific; no shared theOS input component exists,
so it is improved in place. It draws its magnifier with declarative
`QtQuick.Shapes` paths, avoiding a theme-icon or font-glyph dependency, and
keeps a single `TextInput` whose `Keys.onPressed` handler and `onTextChanged`
call are unchanged from the original launcher. `Controller.setQuery()` and
`Controller.query` remain the only search state, so IPC and real keystrokes
follow one path. The surface and focus colours come from configuration; the
accent is applied only to interactive state (focus border, outer ring, icon).

Configuration uses `LAUNCHER_CONFIG` or `shell/launcher/config.yaml` as the
selector. `configuration.source: manual` parses only that file with `yq` and
starts no sessiond transport. `configuration.source: sessiond` (the default)
uses the canonical `config.launcher` namespace through `SessionConfig.qml`,
including `ConfigChanged` hot reload. Secondary views are sticky once opened:
each is instantiated once and subsequently only shown or hidden.

### Module style

`Config.qml` normalizes the optional top-level `style:` map into camelCase
module properties and `Slot.qml` forwards only the keys the parent actually
supplies. Each module declares those properties with its own QML defaults, so
a missing parent key leaves the module default in force. Existing per-module
options are applied first: `options["font-size"]` beats `style.fontSize`, which
beats the module's own `13`. The shared keys are `foreground`, `accent`,
`font-size`, `tooltip-bg`, `tooltip-fg`, `tooltip-margin`,
`tooltip-edge-margin`, `tooltip-pad-x`, `tooltip-pad-y`, `tooltip-radius`,
`tooltip-slide`, and `hover-delay`. In sessiond mode the canonical snake_case
keys (for example `tooltip_background`) are validated by the schema and mapped
to the same `style.*` local paths. `qs ipc -c topbar call topbar moduleStyle
<module-name>` reports the effective values for a loaded module.

## Configuration ownership

| File | Owner | Format | Alternate path |
| --- | --- | --- | --- |
| `~/.config/niri/config.kdl` and includes | Niri | KDL | `NIRI_CONFIG` / `niri -c` |
| `~/.config/quickshell/topbar/config.yaml` | Quickshell top bar (selector; manual source) | YAML | `TOPBAR_CONFIG` |
| `~/.config/quickshell/launcher/config.yaml` | Quickshell launcher (selector; manual source) | YAML | `LAUNCHER_CONFIG` |
| `config.quickshell_topbar` in `theos-sessiond` | Canonical top bar settings | D-Bus values + schema | `theosctl get/watch` |
| `config.launcher` in `theos-sessiond` | Canonical launcher settings | D-Bus values + schema | `theosctl get/watch` |
| `config.ui` in `theos-sessiond` | Session-wide UI colour tokens | D-Bus values + schema | `theosctl get/watch` |
| `~/.config/osd/config.yaml` | `osd` | YAML | `osd --config PATH` |

There is no global settings UI. `config.ui` is a cross-component token
namespace rather than a settings file: clients read it through sessiond and
apply only the tokens they support. The token-to-component map, precedence
rules, and live-update behavior are in
[`docs/ui-tokens.md`](ui-tokens.md); [`docs/developer-guide.md`](developer-guide.md)
covers the sessiond workflow and client integration. Niri keeps its own file.
`osd` keeps its YAML for geometry, typography, icon, animation, and
per-component colour overrides, and reads session-wide colour tokens from
`config.ui`. The top bar
and launcher may each delegate their settings to sessiond through their own
canonical namespace. Module-level options remain owned by their QML modules and
are passed unchanged through `Config.optionsFor(name)`. Launcher keys cover the
existing appearance, background, window, content, and feature groups plus the
complete Phase 8
`visual:*` token set listed in `sessiond/schemas/config.launcher.json`; the
shipped `config.yaml` mirrors them under its `visual:` block.

### Sessiond mode failure policy

Sessiond mode never falls back to local configuration values. Initial
connection failure, service activation failure, invalid/incompatible canonical
config, D-Bus disconnection, daemon restart, revision gaps, config update
failure, and retry exhaustion are distinct status values exposed through
`Config.status` and `qs ipc -c topbar call topbar status`. If either transport
fails to start or does not become ready, a five-second timeout reports the
initial connection failure instead of leaving the bar in an initializing state.
While sessiond is unavailable, the bar renders with built-in defaults and
retries with a bounded three-attempt policy. Valid canonical snapshots replace
those defaults; invalid updates leave the last known-good canonical state
active.

`ConfigReloadFailed` is not delivered to watch clients. A rejected daemon-side
reload leaves the active configuration unchanged, so the top bar does not see a
failed reload as a value change.

Migration from an existing local file is explicit and one-shot:
`scripts/migrate-topbar-config.sh` reads the local config, calls `theosctl set`
for mapped leaves (including the shared `style:` keys), and reports unknown
keys without editing the local file.
The top bar itself never performs this transfer, so canonical values are not
repeatedly overwritten from local state.

### Launcher failure policy

The launcher core always loads, even when configuration or catalog data is
unavailable. A malformed selector file is reported as `config-parse-failed`, an
unsupported `configuration.source` as `invalid-source`, and manual YAML parse
errors as `manual-parse-failed`; all keep the safe sessiond source and built-in
defaults. Sessiond transport failures use the same bounded status vocabulary as
the top bar and never fall back to local values. An empty application directory
yields a usable launcher with zero results, and an icon name that cannot be
resolved uses the theme fallback or the delegate's text badge. Failure status is
observable through `qs ipc -c launcher call launcher config` and `status`.

## Install layout

`make install` installs the core component binaries and maps the repository's
configuration directories into the user's XDG configuration directory.

| Source | Destination | Method | Conflict behavior |
| --- | --- | --- | --- |
| `osd/target/release/osd` | `~/.local/bin/osd` | copy | replaced |
| `osd/schemas/config.osd.json` | `~/.local/share/theos/schemas.d/config.osd.json` | copy | replaced |
| `wallctl/target/release/wallctl` | `~/.local/bin/wallctl` | copy | replaced |
| `wallctl/schemas/config.wallpaper.json` | `~/.local/share/theos/schemas.d/config.wallpaper.json` | copy | replaced |
| `wallctl-renderer/target/release/wallctl-renderer` | `~/.local/bin/wallctl-renderer` | copy | replaced |
| `assets/wallpapers/**` | `~/.local/share/theOS/wallpapers/**` | copy | replaced |
| `osd/config.example.yaml` | `~/.config/osd/config.yaml` | copy | copied if absent; kept unless `FORCE=1` |
| `niri/**` | `~/.config/niri/**` | symlink | skipped unless `FORCE=1` |
| `shell/topbar/**` | `~/.config/quickshell/topbar/**` | symlink | skipped unless `FORCE=1` |
| `shell/launcher/**` | `~/.config/quickshell/launcher/**` | symlink | skipped unless `FORCE=1` |

`make install` also runs the `install-sessiond` target, which installs both
daemon binaries, the D-Bus activation file, the systemd user unit, and the
component schemas (`config.launcher.json`, `config.quickshell_topbar.json`, and
`config.ui.json`) into `$XDG_DATA_HOME/theos/schemas.d/`. The generated service
files start the daemon with `--system-schema-dir` pointing at that directory.

After installing the wallpaper schema, `make install` restarts the session
daemon and seeds `config.wallpaper.source` with the bundled default wallpaper.
The seed is skipped when wallctl and wallctl-renderer were already installed and
either sessiond already has a wallpaper source or `~/.config/wallctl/config.yaml`
exists; `FORCE=1` overrides that guard. `install-sessiond` remains available as
a smaller target for refreshing the daemon only.

`FORCE=1` moves an existing destination to
`<destination>.bak.YYYYMMDD-HHMMSS` before replacing it. Re-running the install
is idempotent: correct symlinks and identical files are left alone.

The binary is copied rather than symlinked because `make clean` removes
`osd/target/`; a symlink into the build directory would break the installed
command. Configuration files are symlinked because the checkout is the source
of truth for the project's defaults and module definitions.

`PREFIX` and `CONFIG_HOME` can override the destinations without touching the
defaults:

```sh
make install PREFIX=/tmp/theos/.local CONFIG_HOME=/tmp/theos/.config
```

## Testing boundaries

| Layer | Command | Requirements |
| --- | --- | --- |
| Rust unit and integration tests | `cargo test --locked --manifest-path osd/Cargo.toml` | Rust, Wayland/Cairo/Pango libraries |
| Configuration validation | `make check-config` | `yq`; `niri` for KDL validation |
| Live OSD surface tests | `OSD_LIVE_TESTS=1 cargo test ... --test live` | A real Wayland session |
| Top-bar validation | `qs -c topbar` and `qs log -c topbar` | Niri, Quickshell, `yq` |
| Top-bar sessiond task | `make verify-task TASK_ID=task-20261128-topbar-sessiond-config` | Rust binaries, `dbus-daemon`, `yq`, `python3` |
| Top-bar module style task | `make verify-task TASK_ID=task-20261128-topbar-module-style` | Quickshell, Rust binaries, `dbus-daemon`, `yq`, `python3` |
| Launcher task | `make verify-task TASK_ID=task-20261129-launcher` | Quickshell, Rust binaries, `dbus-run-session`, `yq`, `python3` |

Rust tests never import or start Quickshell, and Quickshell has no legacy
automated test suite in this repository. The launcher task is the exception: it
starts private Quickshell and sessiond instances and verifies criterion-level
runtime behavior. This keeps the Rust test loop fast and prevents a QML change
from breaking backend tests. The live OSD tests are opt-in because
they create a real layer-shell surface; they use a temporary `XDG_RUNTIME_DIR`
and an absolute `WAYLAND_DISPLAY` path so they do not talk to a real OSD
socket.

## Design constraints

- **Transient over daemonic.** `osd` exits when it is done. The top bar and
  launcher run continuously; `theos-sessiond` is optional and can be activated
  on demand.
- **Resident over reopened.** The launcher is created once at Quickshell startup.
  Hiding only unmaps its window; activation never recreates the core, window,
  catalog, or visible delegates. The activation budget is a measured median
  under 100 ms from a persistent IPC command to a visible window.
- **Event-driven over polling.** The top bar consumes Niri's event stream. The
  Wi-Fi module is the exception: `nmcli` has no event stream here, so it polls
  on a configurable interval.
- **Rendering stays local.** `osd` renders with Cairo/Pango into shared memory
  and composites fade frames from an offscreen image. Quickshell renders with
  Qt. They do not share a renderer or a pixmap cache.
- **No shell execution in `osd`.** Configuration cannot run commands; the only
  dynamic content is the two validated keyboard-layout strings.
- **Small failure domains.** A missing top-bar module logs a warning; a missing
  OSD icon falls back to the built-in glyph; invalid OSD fields fall back to
  defaults. One component failing does not take down the others.

## Known limitations

- The top bar requires `yq` at runtime for the selector and manual mode. In
  sessiond mode, missing `theosctl` or `busctl` renders built-in defaults with
  an explicit error status and bounded retries.
- Quickshell 0.3.2 has no generic QML D-Bus client module in this environment,
  so the bridge uses `busctl --json=short` and `theosctl watch --json` rather
  than direct QML D-Bus calls.
- There is no shared icon store or theme engine. `osd` uses a built-in glyph or
  a configured PNG/SVG; the top bar uses `Quickshell.iconPath` for application
  icons and text labels for its modules.
- Quickshell has no legacy automated test target. Top-bar UI changes are
  verified by running the shell in a Wayland session; launcher UI changes also
  have the criterion-level `task-20261129-launcher` gate.
- The launcher's visual design is based on the written specification; exact
  pixel matching against an external reference image has not been verified.
- Niri is the tested compositor. Other compositors must provide
  `zwlr_layer_shell_v1` for `osd` and the Quickshell panels.
