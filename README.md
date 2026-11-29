# theOS

A curated Wayland desktop ecosystem that bridges **Niri**, **Quickshell**, and a
native Rust-based **OSD** into a cohesive, customizable, and
performance-conscious environment.

theOS is not a monolithic desktop environment. It is a small, opinionated
configuration and tooling layer around three independent projects:

| Component | Responsibility | Configuration |
| --- | --- | --- |
| **Niri** | Scrollable-tiling Wayland compositor: windows, workspaces, input, outputs, keybinds | `~/.config/niri/*.kdl` |
| **Quickshell** | Persistent, reactive UI: the top bar | `~/.config/quickshell/topbar/config.yaml` and QML |
| **osd** | Transient native Wayland on-screen display for keyboard-layout changes | `~/.config/osd/config.yaml` |
| **theos-sessiond** | Optional canonical configuration authority for the top bar | `$XDG_CONFIG_HOME/theos/config.yaml` |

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
 ├─ sessiond ──> org.theos.Session1 (canonical config.quickshell_topbar)
 └─ owns windows, workspaces, outputs, input
```

The boundaries are intentional:

- **Niri is the source of truth** for window, workspace, output, and input
  state. It also hosts layer-shell surfaces.
- **Quickshell is a client of Niri.** The top bar observes Niri's JSON event
  stream, sends actions back through `niri msg action`, and renders persistent
  UI. It does not manage windows itself.
- **`osd` is a transient overlay.** The first invocation becomes a short-lived
  layer-shell server; later invocations send content over
  `$XDG_RUNTIME_DIR/osd/osd.sock` and exit. It does not poll Niri and leaves no
  idle daemon behind.
- **sessiond is an optional canonical authority, not a mandatory daemon.** The
  top bar can use it for one canonical configuration source, or stay fully
  local. Niri and `osd` continue to own their own configuration.
- **There is no shared icon store.** Top-bar modules do receive a shared style
  object from their parent (`foreground`, `accent`, font size, tooltip colors and
  spacing, and hover delay), but each module keeps its own defaults and its own
  option keys.

See [`docs/architecture.md`](docs/architecture.md) for data flow, install
layout, testing boundaries, and design constraints. OSD internals (IPC
security, renderer, animation, performance) are documented in
[`osd/README.md`](osd/README.md).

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
systemd user unit, and the topbar schema at
`$XDG_DATA_HOME/theos/schemas.d/config.quickshell_topbar.json`. Reload the
session bus and run `systemctl --user daemon-reload` afterward.

### Start and verify

Niri reads `~/.config/niri/config.kdl`; the included `startup.kdl` starts the
top bar with:

```sh
qs -n -d -c topbar
```

If Niri is already running and you just installed, restart the session or run
that command manually. For foreground logs while debugging:

```sh
qs -c topbar
```

Verify the pieces:

```sh
osd --version
qs ipc -c topbar call topbar status
osd keyboard-layout US "English (US)"
niri msg keyboard-layouts
```

`osd keyboard-layout ...` should draw a transient panel. `qs ipc -c topbar call
topbar status` should print the bar's force/fullscreen/hidden state. The Niri
keybind `Alt+Space` runs `~/.config/niri/scripts/layout-switch-osd`, which
switches the layout and shows the OSD.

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
| `make install-sessiond` | Install sessiond, its activation files, and the topbar schema |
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
sh -n scripts/install-file.sh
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

Quickshell has no automated test target in this repository. Validate QML changes
by running `qs -c topbar` in a Wayland session and checking `qs log -c topbar`.

`make clean` runs `cargo clean` for the `osd` crate. It never removes installed
binaries, user configuration, or source files.

### Repository layout

```text
osd/                          Native Rust OSD crate
shell/topbar/                 Quickshell top bar (shell, modules, services)
niri/                         Niri configuration and the layout OSD helper
core/                         Shared schemas/session scripts (currently reserved)
scripts/install-file.sh       Conflict-safe symlink helper used by make install
docs/architecture.md          Component boundaries, data flow, install layout
Makefile                      Root build, test, install, and clean targets
```

### Conventions

- Top-level directories follow domain boundaries: `osd/` (Rust),
  `shell/topbar/` (Quickshell), `niri/` (compositor), and `core/` (shared).
  `osd/`, `shell/topbar/`, and `niri/` are installed to XDG paths; `core/` is
  repository-only.
- The repository is the source of truth for the top bar and Niri modules.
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
