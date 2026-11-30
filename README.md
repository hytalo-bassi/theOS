# theOS

A curated Wayland desktop ecosystem that bridges **Niri**, **Quickshell**, and a
native Rust-based **OSD** into a cohesive, customizable, and
performance-conscious environment.

theOS is not a monolithic desktop environment. It is a small, opinionated
configuration and tooling layer around three independent projects:

| Component | Responsibility | Configuration |
| --- | --- | --- |
| **Niri** | Scrollable-tiling Wayland compositor: windows, workspaces, input, outputs, keybinds | `~/.config/niri/*.kdl` |
| **Quickshell** | Persistent, reactive UI: the top bar and the resident application launcher | `~/.config/quickshell/topbar/` and `~/.config/quickshell/launcher/` |
| **osd** | Transient native Wayland on-screen display for keyboard-layout changes | `~/.config/osd/config.yaml` |
| **theos-sessiond** | Optional canonical configuration authority for the top bar and launcher | `$XDG_CONFIG_HOME/theos/config.yaml` |

The repository is organized by domain: `osd/` for the Rust crate,
`shell/topbar/` for Quickshell, `niri/` for compositor configuration, and
`core/` for shared resources. `make install` maps the component files into the
user's XDG locations.

## Architecture

```text
Niri (Wayland compositor)
 ├─ keybind ──> ~/.config/niri/scripts/layout-switch-osd
 │                 ├─ niri msg action switch-layout next
 │                 ├─ niri msg keyboard-layouts
 │                 └─ osd keyboard-layout <ACRONYM> <NAME>
 │                       └─ layer-shell panel, then exit
 ├─ startup ──> qs -n -d -c topbar
 │                 ├─ niri msg --json event-stream  (state)
 │                 ├─ niri msg action ...           (commands)
 │                 └─ configuration.source selector
 │                      ├─ manual: topbar config.yaml (yq only)
 │                      └─ sessiond: D-Bus GetSnapshot + ConfigChanged watch
 ├─ startup ──> qs -n -d -c launcher
 │                 ├─ resident core + one persistent PanelWindow
 │                 ├─ qs ipc target: launcher show|hide|toggle|visible
 │                 └─ lazy content, catalog, icons, and optional views
 ├─ Mod+Space ──> launcher toggle via `qs ipc -c launcher call launcher toggle`
 ├─ sessiond ──> org.theos.Session1
 │                 ├─ canonical config.quickshell_topbar
 │                 └─ canonical config.launcher
 └─ owns windows, workspaces, outputs, input
```

The boundaries are intentional:

- **Niri is the source of truth** for window, workspace, output, and input
  state. It also hosts layer-shell surfaces.
- **Quickshell is a client of Niri.** The top bar observes Niri's JSON event
  stream, sends actions back through `niri msg action`, and renders persistent
  UI. The launcher is a second resident Quickshell configuration with one
  persistent window; it is controlled by `qs ipc` and does not launch a daemon
  or manage windows itself.
- **`osd` is a transient overlay.** The first invocation becomes a short-lived
  layer-shell server; later invocations send content over
  `$XDG_RUNTIME_DIR/osd/osd.sock` and exit. It does not poll Niri and leaves no
  idle daemon behind.
- **sessiond is an optional canonical authority, not a mandatory daemon.** The
  top bar and launcher can use it for canonical configuration sources, or stay
  fully local. Niri and `osd` continue to own their own configuration.
- **There is no shared icon store.** Top-bar modules do receive a shared style
  object from their parent (`foreground`, `accent`, font size, tooltip colors and
  spacing, and hover delay), but each module keeps its own defaults and its own
  option keys.

See [`docs/architecture.md`](docs/architecture.md) for data flow, install
layout, testing boundaries, and design constraints. OSD internals (IPC
security, renderer, animation, performance) are documented in
[`osd/README.md`](osd/README.md).

## Application launcher

The resident application launcher is a first-class theOS feature. It is a single
Quickshell configuration with one persistent window: starting it once keeps the
core, IPC target, and window alive, while hiding only unmaps the window. The
application catalog, visible icons, and secondary views are loaded lazily, so
repeated activations do not rescan applications or decode icon bursts.

### Use it with `qs`

The launcher is started by `niri/startup.kdl`:

```sh
qs -n -d -c launcher
```

Its IPC target is `launcher`. Control the same persistent window from the CLI:

```sh
qs ipc -c launcher call -- launcher show       # activate
qs ipc -c launcher call -- launcher hide       # dismiss
qs ipc -c launcher call -- launcher toggle     # show/hide
qs ipc -c launcher call -- launcher visible    # true or false
```

Useful diagnostics:

```sh
qs ipc -c launcher call -- launcher status     # view, query, selection, config
qs ipc -c launcher call -- launcher stats      # instance/counter report
qs ipc -c launcher call -- launcher config     # resolved configuration
qs ipc -c launcher call -- launcher catalog    # lazy catalog state
```

For foreground logs while developing, run `qs -c launcher` and check
`qs log -c launcher`. From a checkout you can run
`LAUNCHER_CONFIG=/path/to/config.yaml qs -p shell/launcher`.

Once visible, type to filter applications. `Left`/`Right` follow row-major order
across rows and page boundaries; `Up`/`Down` move one row inside the current
page and clamp there; `Home`/`End` jump to the first/last result; `PageUp`/
`PageDown` move one page horizontally; `Tab` cycles views; and `Enter` launches.
`Escape` clears a non-empty focused search and leaves the popup open; a second
`Escape` exits. The mouse wheel follows the same axes: vertical stays on the
current page, while `Shift`+wheel or a horizontal delta moves in row-major order.
Hover or click selects the same entry as the keyboard, and the minimal page
controls are mouse-only. Crossing a page boundary starts the next viewport with
the first unseen application. These paths share
`qs ipc -c launcher call -- launcher key <key>`,
`launcher wheel <dx> <dy> <horizontal>`, `launcher hover <index>`, and
`launcher query <text>`.

### Default Niri binding

`niri/binds.kdl` ships this default binding:

```kdl
Mod+Space { spawn-sh "qs ipc -c launcher call -- launcher toggle"; }
```

`make install` links the Niri module into `~/.config/niri/`. If you maintain a
custom Niri configuration, merge that line into your `binds` block. Validate
the result with `niri validate -c ~/.config/niri/config.kdl`.

### Configure the launcher

The shipped selector is `~/.config/quickshell/launcher/config.yaml`. Set
`configuration.source` to `sessiond` (the default) or `manual`, or point
`LAUNCHER_CONFIG` at another file before starting Quickshell. In `manual` mode
only this file is read with `yq`; no sessiond transport is started:

```yaml
configuration:
  source: manual
appearance:
  accent-color: "#7fc8ff"
  foreground-color: "#cccccc"
  background-color: "#181b22"
  corner-radius: 20
  border-color: "#2f3642"
  border-width: 1
  panel-padding: 20
  search-height: 52
  font-family: "FiraCode Nerd Font"
  icon-size: 52
  font-size: 13
  grid-spacing: 5
  horizontal-spacing: 0
  vertical-spacing: 0
  cell-width: 0
  cell-height: 0
background:
  blur: false
  opacity: 0.92
window:
  width: 760
  height: 540
  top-margin: 96
  auto-height: true
content:
  columns: 5
  rows: 3
  max-visible: 0
  max-results: 60
  views: [all, favorites, recent, power]
  bottom-actions: [all, favorites, recent, power]
features:
  power: true
  power-actions: [lock, logout, suspend, reboot, shutdown]
```

The launcher is a floating, centred shell popup rather than a full desktop
application window. `window.width`, `window.height`, and `window.top-margin`
size and position the panel; it is clamped to the screen and stays horizontally
centred. `appearance.border-color`, `appearance.border-width`, and
`appearance.corner-radius` define its subtle outline, while
`appearance.panel-padding` gives the search, content, and bottom navigation one
shared inset. Thin dividers separate the three areas. `window.height` remains
the base height for the default grid; with `window.auto-height: true`, changing
`content.rows` adds or removes one cell height so a four-row grid grows to fit
instead of compressing or clipping. Set `auto-height: false` to keep an explicit
height.

The grid layout is computed from `content.rows`, `content.columns`,
`appearance.icon-size`, and the spacing keys. `appearance.grid-spacing` is the
base gap; `horizontal-spacing` and `vertical-spacing` default to `0`, which
means inherit the base gap. `cell-width` and `cell-height` default to `0`, which
means derive them from the popup, icon, and spacing; positive values cap the
dimensions. `content.max-visible` defaults to `0`, meaning `rows * columns`, and
is always clamped to the bounded viewport. Columns are reduced automatically if
the popup is too narrow for the configured cell width, so tiles never overlap.

The search field is the primary input at the top of the popup. It has a vector
magnifier on the left, the placeholder `Search applications...`, a surface lifted
slightly above the panel, and a subtle border. Focus is signalled by the accent
colour on the border, the soft outer ring, and the icon; the border is neutral
otherwise. `appearance.search-height` sets its consistent height and
`appearance.font-family` sets the input and placeholder typeface, matching the
topbar by default.

The application grid uses spacious rounded tiles. Each entry has a large
asynchronous icon, a centered single-line name beneath it with a fixed gap, and
a subtle neutral surface. Pointer hover lifts that surface slightly; keyboard
navigation uses a low-opacity accent wash, a one-pixel accent border, and a
small accent underline so it stays distinct without becoming a bright block.
`appearance.icon-size` controls the icon and therefore the minimum cell height,
while `grid-spacing`, `horizontal-spacing`, and `vertical-spacing` control the
gap on each axis and `corner-radius` derives the tile radius. All grid views
share the same tile component and metrics. The bounded viewport is unchanged:
only the visible slice creates delegates and decodes icons.

The bottom navigation presents `content.bottom-actions` as uniform glyph-and-label
buttons: All Applications, Favorites, Recent, and Power by default. Each uses a
direct `FiraCode Nerd Font` code point (`U+F0570`, `U+F04CE`, `U+F02DA`, and
`U+F0425`), a borderless rounded surface, one shared gap, and the configured
typeface and corner radius. The active entry uses the accent colour for its wash,
glyph, and label; hover uses a slightly stronger neutral wash. The reusable
`NavButton.qml` tile and `NerdGlyph.qml` renderer follow the topbar's row and
active-surface patterns while reading launcher configuration values. Power
remains a separate lazy view; its actions are never added to the application grid.

The launcher visual language is aligned with the topbar without changing the
topbar itself: both default to `FiraCode Nerd Font`, size 13, and `#cccccc`
foreground text. Launcher surfaces, radii, spacing, dividers, and idle/hover/
selected states come from a single derived token layer in `Config.qml`, so
search, grid tiles, and bottom navigation cannot drift into private colours or
opacities. The launcher keeps its own accent colour and floating-card surface.

Every visual token is a setting. The shipped `config.yaml` has a `visual:` block
for manual mode, and the same values are declared under `config.launcher.*` for
sessiond mode: transition durations and fade starts, state opacities,
translucent surfaces, hairlines and gaps, search metrics, optional blur tuning,
and power-row metrics. Defaults are identical in both modes. A valid change
reloads through existing reactive bindings, so the window, content, catalog,
delegates, icons, query, and active view are preserved.

Result changes, new result sets, Escape, and application launches use one-shot
transitions of a shared, bounded duration. The popup card fades out before the
single window unmaps, while a new `show` cancels that fade immediately, so the
activation path stays fast. No animation repeats or runs while the launcher is
hidden.

Blur is intentionally off by default: enabling `background.blur: true` loads an
optional GPU effect, but it is not on the activation fast path. Transparency is
controlled by `background.opacity`.

### Tune it with `theosctl`

With `configuration.source: sessiond` and `theos-sessiond` available on the
session bus, the canonical namespace is `config.launcher`. Changes are
validated by the shipped schema and hot-reload into the running launcher:

```sh
# Inspect the canonical values
theosctl get config.launcher.accent_color --json
theosctl schema show config.launcher
theosctl watch config.launcher --json

# Make it match your theme
theosctl set config.launcher.accent_color string:#a6e3a1 --wait-durable
theosctl set config.launcher.foreground_color string:#cdd6f4 --wait-durable
theosctl set config.launcher.background_color string:#181825 --wait-durable
theosctl set config.launcher.corner_radius int:20 --wait-durable
theosctl set config.launcher.panel_width int:820 --wait-durable
theosctl set config.launcher.panel_height int:560 --wait-durable
theosctl set config.launcher.panel_top_margin int:120 --wait-durable
theosctl set config.launcher.border_color string:#445566 --wait-durable
theosctl set config.launcher.border_width int:2 --wait-durable
theosctl set config.launcher.panel_padding int:24 --wait-durable
theosctl set config.launcher.search_height int:60 --wait-durable
theosctl set config.launcher.font_family string:Monospace --wait-durable
theosctl set config.launcher.icon_size int:56 --wait-durable

# Tune the grid layout
theosctl set config.launcher.rows int:4 --wait-durable
theosctl set config.launcher.columns int:6 --wait-durable
theosctl set config.launcher.grid_spacing int:8 --wait-durable
theosctl set config.launcher.horizontal_spacing int:10 --wait-durable
theosctl set config.launcher.vertical_spacing int:6 --wait-durable
theosctl set config.launcher.cell_width int:130 --wait-durable
theosctl set config.launcher.cell_height int:110 --wait-durable
theosctl set config.launcher.max_visible int:24 --wait-durable
theosctl set config.launcher.auto_height bool:false --wait-durable

# Tune the visual language
theosctl set config.launcher.animation_duration int:240 --wait-durable
theosctl set config.launcher.idle_opacity float:0.08 --wait-durable
theosctl set config.launcher.selected_opacity float:0.22 --wait-durable
theosctl set config.launcher.tile_idle_surface string:#7f2f3542 --wait-durable
theosctl set config.launcher.nav_icon_gap int:8 --wait-durable
theosctl set config.launcher.search_glyph_size int:20 --wait-durable
theosctl set config.launcher.blur_strength float:0.45 --wait-durable
theosctl set config.launcher.power_item_height int:42 --wait-durable

# Tune density and features
theosctl set config.launcher.columns int:4 --wait-durable
theosctl set config.launcher.max_results int:80 --wait-durable
theosctl set config.launcher.blur_enabled bool:true --wait-durable
theosctl set config.launcher.power_actions 'json:["lock","logout","suspend"]' --wait-durable

# Restore a key or persist immediately
theosctl reset config.launcher.columns --wait-durable
theosctl config flush
```

Check the result with
`qs ipc -c launcher call -- launcher config`; `status=sessiond-connected` means
the canonical values are active. The full key list is in the Customize section
and in `sessiond/schemas/config.launcher.json`.

## Prerequisites

### Required

- **Niri** with `zwlr_layer_shell_v1` support. Tested with Niri 26.04.
- **Quickshell**. Tested with Quickshell 0.3.2.
- **`yq`** (mikefarah v4; the Arch package is `go-yq`). The top bar uses it to
  parse the local source selector and manual-mode `config.yaml`.
- For **sessiond mode**: `theos-sessiond`, `theosctl`, `busctl`, and a D-Bus
  session bus. `make install-sessiond` installs the daemon and client.
- **Rust 1.80 or newer** and Cargo.
- **Wayland, Cairo, Pango, fontconfig**, `pkg-config`, and at least one font.
- A valid **`XDG_RUNTIME_DIR`** (provided by a normal Wayland session).

### Optional

These are only needed by the corresponding top-bar module or example bind:

- `nmcli` (NetworkManager) for the `wifi` module.
- UPower for the `battery` module.
- PipeWire for the `volume` module.
- `alacritty`, `fuzzel`, and `foot` for the example Niri binds and the default
  Wi-Fi click action.
- `bash` for `~/.config/niri/scripts/layout-switch-osd`.

### Arch Linux

```sh
sudo pacman -S --needed base-devel pkgconf wayland cairo pango fontconfig \
  niri quickshell go-yq rust

# Optional applets and example applications
sudo pacman -S --needed networkmanager upower pipewire alacritty fuzzel foot
```

Debian/Ubuntu and Fedora build dependencies for `osd` are listed in
[`osd/README.md`](osd/README.md). Niri and Quickshell packaging varies by
distribution; install them from your distribution or upstream.

Verify the core tools:

```sh
for tool in niri qs yq cargo; do command -v "$tool"; done
```

## Quick Start

From a checkout of this repository:

```sh
make build
make test
make install
```

`make install` does not require root. It installs:

| Source | Destination | Method |
| --- | --- | --- |
| `osd/target/release/osd` | `~/.local/bin/osd` | copy |
| `osd/config.example.yaml` | `~/.config/osd/config.yaml` | copy, only if absent |
| `niri/**` | `~/.config/niri/**` | symlink |
| `shell/topbar/**` | `~/.config/quickshell/topbar/**` | symlink |
| `shell/launcher/**` | `~/.config/quickshell/launcher/**` | symlink |

Paths use the default `~/.config`; `make install` honors `$XDG_CONFIG_HOME`.
`PREFIX`, `BINDIR`, and `CONFIG_HOME` override the destinations (`make help`
lists them). The OSD binary is replaced on every install. Existing
**configuration** files are never overwritten silently: if a destination already
exists and differs,
`make install` prints a `skip:` message (`keep:` for the OSD config) and leaves
it alone. To back up the existing file and replace it with the repository
version:

```sh
make install FORCE=1
```

Backups are written next to the original as `*.bak.YYYYMMDD-HHMMSS`. The
install is idempotent: repeating it reuses correct symlinks and leaves
identical files untouched.

Make sure the binary directory is in `PATH`:

```sh
export PATH="$HOME/.local/bin:$PATH"
```

To use sessiond mode, install the optional service as well:

```sh
make install-sessiond
```

This installs `theos-sessiond`, `theosctl`, the D-Bus activation file, the
systemd user unit, and both configuration schemas under
`$XDG_DATA_HOME/theos/schemas.d/`:
`config.quickshell_topbar.json` and `config.launcher.json`. Reload the session
bus and run `systemctl --user daemon-reload` afterward.

### Start and verify

Niri reads `~/.config/niri/config.kdl`; the included `startup.kdl` starts both
persistent Quickshell configurations:

```sh
qs -n -d -c topbar
qs -n -d -c launcher
```

If Niri is already running and you just installed, restart the session or run
those commands manually. For foreground logs while debugging:

```sh
qs -c topbar
qs -c launcher
```

Verify the pieces:

```sh
osd --version
qs ipc -c topbar call topbar status
qs ipc -c launcher call launcher visible
osd keyboard-layout US "English (US)"
niri msg keyboard-layouts
```

`osd keyboard-layout ...` should draw a transient panel. `qs ipc -c topbar call
topbar status` should print the bar's force/fullscreen/hidden state. The launcher
IPC target is `launcher`; `show`, `hide`, `toggle`, and `visible` control the
same persistent window. `Mod+Space` toggles it. Search, arrow keys, `Tab`,
`Return`, and `Escape` drive the same keyboard handler as the IPC `key`
function. The Niri keybind `Alt+Space` runs
`~/.config/niri/scripts/layout-switch-osd`, which switches the layout and shows
the OSD.

### Customize

- **Top bar configuration source** — set `configuration.source` in
  `~/.config/quickshell/topbar/config.yaml` to either `sessiond` or `manual`.
  An absent value defaults to `sessiond`. The selector is read from the local
  file in both modes; no other local value is authoritative in sessiond mode.
  - **sessiond** — the canonical namespace is `config.quickshell_topbar`. The
    top bar reads a D-Bus `GetSnapshot`, follows `ConfigChanged` events, and
    hot-reloads validated revisions. It never writes the local config file.
    Before switching an existing install, run the one-shot migration:
    `sh scripts/migrate-topbar-config.sh`. Unsupported or incompatible local
    keys are reported and are not silently transferred.
  - **manual** — only the local `config.yaml` is read and it is still watched
    for changes. No sessiond process, subscription, or D-Bus hot reload is
    started; the local file is never migrated or modified by the top bar.
  - Set `TOPBAR_CONFIG=/path/to/config.yaml` before starting Quickshell to use
    an alternate selector/config file.
  - To add a module, create `modules/MyModule.qml` with a
    `property var options: ({})`, a `property var style: ({})`, and reference
    `my-module` in the layout. Module-level options remain module-owned; no
    module config was redesigned.
   - **Shared module style** — an optional top-level `style:` map in
     `config.yaml` (or the matching `config.quickshell_topbar` keys in sessiond
     mode) supplies `foreground`, `accent`, `font-size`, `tooltip-bg`,
     `tooltip-fg`, `tooltip-margin`, `tooltip-edge-margin`, `tooltip-pad-x`,
     `tooltip-pad-y`, `tooltip-radius`, `tooltip-slide`, and `hover-delay` to
     every loaded module. `Slot.qml` forwards only the keys present in the
     parent data; a module uses its own QML default for every missing key. A
     module's existing option keys (for example `font-size` or `tooltip-bg`)
     still take precedence over the shared value. Inspect the effective values
     with `qs ipc -c topbar call topbar moduleStyle <module-name>`.
- **Launcher configuration source** — set `configuration.source` in
  `~/.config/quickshell/launcher/config.yaml` to `sessiond` (the default) or
  `manual`. `LAUNCHER_CONFIG=/path/to/config.yaml` overrides the selector path.
  - **sessiond** — the canonical namespace is `config.launcher`. Writable keys
    cover appearance, background, window, content, features, and the complete
    `visual.*` token layer documented in the schema and shipped config. Valid
    changes hot-reload without a Quickshell restart.
  - **manual** — only the local `config.yaml` is parsed with `yq`; no sessiond
    transport starts. Appearance, background, window, content, feature, and
    `visual` keys use the kebab-case names shown in the shipped file.
- **Launcher lazy stages** — Stage 0 creates the core, IPC target, and one
  persistent window at startup. Stage 1 only changes visibility. Stage 2 creates
  content, discovers metadata, and decodes icons for the bounded visible
  viewport on first activation. Stage 3 instantiates favorites, recents, and
  power views only when opened. Stage 4 is explicit `cleanup`/idle state
  release; it never destroys the resident core. Blur is optional and off the
  default activation path. The performance check measures five persistent-socket
  show round-trips and requires a median under 100 ms. Each run's measured
  samples and median are recorded under
  `docs/evidence/task-20261129-launcher/criteria/crit-activation-latency/`.
- **OSD appearance** — edit `~/.config/osd/config.yaml`. Every field is
  optional; see [`osd/config.example.yaml`](osd/config.example.yaml) and
  [`osd/README.md`](osd/README.md). Use `osd --config PATH ...` for an alternate
  file, and `OSD_DEBUG=1` for lifecycle diagnostics.
- **Niri keybinds, layout, input, outputs** — edit `~/.config/niri/*.kdl`.
  Validate with `niri validate`. The repository config is split into modules
  and included from `config.kdl`.
- **Icons** — there is currently no shared icon store. `osd` uses its built-in
  keyboard glyph or the PNG/SVG file at `icon.path`. The top bar resolves
  application icons through `Quickshell.iconPath`, which follows the system
  freedesktop icon theme, and uses text labels for its modules.
- **Colors** — top-bar modules define their own fallbacks, but a shared
  `style:` map can override their foreground, accent, font size, tooltip, and
  hover-delay defaults. OSD colors live in `~/.config/osd/config.yaml` and Niri
  colors in `niri/layout.kdl`. There is no unified theme engine yet.

If you already have a Niri configuration, `make install` will skip conflicting
files. Merge the `Alt+Space` bind from `niri/binds.kdl` and the `startup.kdl`
entry into your own configuration, or back up and replace your files with
`make install FORCE=1`.

### Troubleshooting

- **`osd` reports that layer-shell is unavailable** — the compositor does not
  implement `zwlr_layer_shell_v1`. Niri and other compositors that implement it
  work; GNOME Shell/Mutter does not.
- **`osd` reports `XDG_RUNTIME_DIR is not set`** — run it inside a Wayland
  session, not from a bare TTY.
- **The OSD does not appear** — run `osd keyboard-layout US "English (US)"`
  manually with `OSD_DEBUG=1`; check `niri msg keyboard-layouts`; confirm the
  socket directory `$XDG_RUNTIME_DIR/osd` is writable.
- **The top bar does not appear** — check `qs list -c topbar`,
  `qs log -c topbar`, and run `qs -c topbar` in the foreground. Confirm `yq` is
  installed and `~/.config/quickshell/topbar/config.yaml` exists.
- **The top bar appears empty** — the configuration was not parsed. Check
  `yq -o=json '.' ~/.config/quickshell/topbar/config.yaml` and any
  `TOPBAR_CONFIG` override.
- **`qs ipc -c topbar call topbar status` reports a sessiond error** — the
  status after `config=` distinguishes initial connection failure, activation
  failure, invalid/incompatible config, D-Bus disconnection, daemon restart,
  revision gaps, config update failure, and retry exhaustion. In sessiond mode
  the bar uses built-in defaults plus bounded retries; it never falls back to
  the local config values.
- **The launcher does not appear** — confirm `qs list -c launcher` contains the
  target `launcher`, check `qs log -c launcher`, and call
  `qs ipc -c launcher call launcher show`. `Mod+Space` should toggle the same
  window.
- **`qs ipc -c launcher call launcher config` reports an error** — `config-parse-failed`
  means the selector file is malformed; `invalid-source` means
  `configuration.source` is unsupported. Both keep the safe sessiond source and
  built-in defaults instead of applying local values.
- **A module has no data** — install the corresponding service: `nmcli` for
  Wi-Fi, UPower for battery, PipeWire for volume. Modules fail independently.
- **`make install` prints `skip:` or `keep:`** — an existing file was
  preserved. Merge it manually, or use `make install FORCE=1` to back it up and
  replace it. If only some files were skipped, review the installed tree before
  starting the session; it may mix repository and existing files.
- **`make test` fails on configuration** — install `go-yq`/`yq`; fix the KDL
  reported by `niri validate`.

## Development

| Target | Purpose |
| --- | --- |
| `make build` | Build `osd` in release mode with the locked dependency set |
| `make test` | Validate YAML, scripts, and Niri config, then run the Rust tests |
| `make check-config` | Run only the configuration and script validation |
| `make install` | Install the binary and link the desktop configuration |
| `make install-sessiond` | Install sessiond, its activation files, and both config schemas |
| `make clean` | Remove Rust build artifacts |
| `make help` | Show targets and variables |
| `make verify-task TASK_ID=...` | Run criterion-level verification with evidence |

`make build` delegates to:

```sh
cargo build --release --locked --manifest-path osd/Cargo.toml
```

The release profile is defined in [`osd/Cargo.toml`](osd/Cargo.toml)
(`opt-level = "z"`, full LTO, one codegen unit, stripped symbols,
`panic = "abort"`). The Makefile does not duplicate those settings.

`make test` runs:

```sh
yq -e '.' osd/config.example.yaml
yq -e '.' shell/topbar/config.yaml
yq -e '.' shell/launcher/config.yaml
python3 -c 'import json; json.load(open("sessiond/schemas/config.launcher.json"))'
sh -n scripts/install-file.sh
sh -n scripts/agent/check-launcher.sh
bash -n niri/scripts/layout-switch-osd   # when bash is installed
niri validate -c niri/config.kdl         # when niri is installed
cargo test --locked --manifest-path osd/Cargo.toml
```

The Rust tests do not require Quickshell or Niri. Live Wayland OSD tests are
opt-in because they create a real layer-shell surface:

```sh
OSD_LIVE_TESTS=1 cargo test --locked --manifest-path osd/Cargo.toml --test live -- --test-threads=1
OSD_LIVE_TESTS=1 cargo test --locked --manifest-path osd/Cargo.toml --test live stress_200 -- --ignored --test-threads=1
```

Quickshell has no legacy automated test target in this repository. Validate QML
changes by running `qs -c topbar` and `qs -c launcher` in a Wayland session and
checking `qs log -c <config>`. The launcher's criterion-level gate is
`make verify-task TASK_ID=task-20261129-launcher`; it starts private D-Bus
sessions and exercises the IPC, lazy-loading, config, and latency contracts.

`make clean` runs `cargo clean` for the `osd` crate. It never removes installed
binaries, user configuration, or source files.

### Repository layout

```text
osd/                          Native Rust OSD crate
shell/topbar/                 Quickshell top bar (shell, modules, services)
shell/launcher/               Resident Quickshell launcher (shell, views, services)
niri/                         Niri configuration and the layout OSD helper
core/                         Shared schemas/session scripts (currently reserved)
scripts/install-file.sh       Conflict-safe symlink helper used by make install
docs/architecture.md          Component boundaries, data flow, install layout
Makefile                      Root build, test, install, and clean targets
```

### Conventions

- Top-level directories follow domain boundaries: `osd/` (Rust),
  `shell/topbar/` and `shell/launcher/` (Quickshell), `niri/` (compositor), and
  `core/` (shared). `osd/`, both shell configs, and `niri/` are installed to XDG
  paths; `core/` is repository-only.
- The repository is the source of truth for both Quickshell configurations and
  the Niri modules.
  Installed configuration files are symlinks; edits flow back to the checkout.
- User-owned files are never replaced without an explicit `FORCE=1`.
- Keep [`osd/config.example.yaml`](osd/config.example.yaml) in sync with the
  defaults in `osd/src/config.rs` when adding or changing fields.
- Build artifacts belong in `osd/target/` and are ignored by Git.

## Design principles

### Important

A component or feature is important if it serves a purpose that is highly
integrated into the overall system and its absence makes the system feel
incomplete.

### Look-and-feel

The system's look-and-feel ought to be a constant attribute of the system.
Every part of the UI, every app, and every feature that is consistent with the
overall look-and-feel has:

- A consistent visual language: typography, colors, shapes, feedback, motion.
- A guided workflow: easy to use and intuitive, with a clear path from
  "Problem" to "Solution", hiding complexity from the user.
- A live quality: controlled dynamism such as motion, color differences,
  contrast, and deviations from the standards that feel intentional, different,
  yet noticeably part of something bigger.

### Component

Every feature that is mounted into the system through sensorial signals (visual
or sound) that is interactable and reactive is a component.
