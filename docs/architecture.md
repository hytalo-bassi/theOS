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

`Catalog.qml` delays `DesktopEntries.applications` until first activation. Only
a bounded viewport of delegates exists: `LauncherGrid.qml` reuses fixed
`AppDelegate` items and advances a window offset for keyboard navigation, so
sixty catalog entries do not create sixty icons. `Quickshell.iconPath()` resolves
a name and `Image.asynchronous` decodes it only in the visible delegate; missing
names use the theme fallback or the delegate's initial text badge.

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
| `~/.config/osd/config.yaml` | `osd` | YAML | `osd --config PATH` |

There is no global settings UI and no cross-component schema: Niri and `osd`
keep their own files. The top bar and launcher may each delegate their settings
to sessiond, but only through their own canonical namespace. Module-level
options remain owned by their QML modules and are passed unchanged through
`Config.optionsFor(name)`. Launcher appearance keys are
`accent_color`, `foreground_color`, `background_color`, `corner_radius`,
`icon_size`, `font_size`, `blur_enabled`, `background_opacity`, `columns`,
`max_results`, `views`, `bottom_actions`, `power_enabled`, and `power_actions`.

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

`make install` maps the repository's component directories into the user's XDG
configuration directory.

| Source | Destination | Method | Conflict behavior |
| --- | --- | --- | --- |
| `osd/target/release/osd` | `~/.local/bin/osd` | copy | replaced |
| `osd/config.example.yaml` | `~/.config/osd/config.yaml` | copy | copied if absent; kept unless `FORCE=1` |
| `niri/**` | `~/.config/niri/**` | symlink | skipped unless `FORCE=1` |
| `shell/topbar/**` | `~/.config/quickshell/topbar/**` | symlink | skipped unless `FORCE=1` |
| `shell/launcher/**` | `~/.config/quickshell/launcher/**` | symlink | skipped unless `FORCE=1` |

`make install-sessiond` additionally installs both daemon binaries, the D-Bus
activation file, the systemd user unit, and both schemas
(`config.quickshell_topbar.json` and `config.launcher.json`) into
`$XDG_DATA_HOME/theos/schemas.d/`. The generated service files start the daemon
with `--system-schema-dir` pointing at that directory.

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
