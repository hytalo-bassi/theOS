# Architecture

theOS is a thin integration layer around three independent programs. There is
no supervisor daemon, no central settings service, and no shared rendering
toolkit. Each program owns one concern and communicates through Wayland,
Niri's IPC, or a small Unix socket.

## Repository domains

| Directory | Domain |
| --- | --- |
| `osd/` | Rust OSD crate |
| `shell/topbar/` | Quickshell top bar |
| `niri/` | Niri configuration and layout helper |
| `core/` | Shared schemas/session scripts; currently reserved |
| `scripts/` | Build/install tooling |
| `docs/` | Architecture and development documentation |

## Responsibilities

| Component | Owns | Does not own |
| --- | --- | --- |
| **Niri** | Window and column management, workspaces, outputs, input, keybinds, layer-shell hosting | Top-bar rendering, OSD rendering |
| **Quickshell top bar** | Persistent UI, module layout, Niri state mirror, top-bar IPC | Window management, OSD lifecycle |
| **`osd`** | Transient keyboard-layout overlay, its renderer, its IPC singleton | Persistent UI, Niri state, notifications other than keyboard layout |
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
            -> services/Config.qml  (yq parses config.yaml)
            -> services/Niri.qml    (niri msg --json event-stream)
            -> components/Section.qml + components/Slot.qml
            -> modules/*.qml        (loaded by kebab-case name)
```

`Niri.qml` maintains a local mirror of workspaces, windows, outputs, focus, and
the full-width window state used for auto-hide. User actions call
`niri msg action ...` through `Quickshell.execDetached`. The top bar never
modifies Niri state directly.

`Config.qml` resolves its file in this order:

1. `$TOPBAR_CONFIG`, if set.
2. `Quickshell.shellDir + "/config.yaml"` (normally
   `~/.config/quickshell/topbar/config.yaml`).

It watches the file and re-parses it with `yq -o=json` when it changes.

`Slot.qml` converts a kebab-case module name (`window-name`) to a PascalCase QML
file (`WindowName.qml`) under `modules/`. A missing module logs a warning
instead of crashing the bar.

## Configuration ownership

| File | Owner | Format | Alternate path |
| --- | --- | --- | --- |
| `~/.config/niri/config.kdl` and includes | Niri | KDL | `NIRI_CONFIG` / `niri -c` |
| `~/.config/quickshell/topbar/config.yaml` | Quickshell top bar | YAML | `TOPBAR_CONFIG` |
| `~/.config/osd/config.yaml` | `osd` | YAML | `osd --config PATH` |

There is no global schema or synchronization daemon. A setting that affects
multiple components must be changed in each component's file. This is a
deliberate trade-off: it keeps startup fast and failure domains small, at the
cost of not having one settings UI.

## Install layout

`make install` maps the repository's component directories into the user's XDG
configuration directory.

| Source | Destination | Method | Conflict behavior |
| --- | --- | --- | --- |
| `osd/target/release/osd` | `~/.local/bin/osd` | copy | replaced |
| `osd/config.example.yaml` | `~/.config/osd/config.yaml` | copy | copied if absent; kept unless `FORCE=1` |
| `niri/**` | `~/.config/niri/**` | symlink | skipped unless `FORCE=1` |
| `shell/topbar/**` | `~/.config/quickshell/topbar/**` | symlink | skipped unless `FORCE=1` |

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

Rust tests never import or start Quickshell, and Quickshell has no automated
test suite in this repository. This keeps the Rust test loop fast and prevents
a QML change from breaking backend tests. The live OSD tests are opt-in because
they create a real layer-shell surface; they use a temporary `XDG_RUNTIME_DIR`
and an absolute `WAYLAND_DISPLAY` path so they do not talk to a real OSD
socket.

## Design constraints

- **Transient over daemonic.** `osd` exits when it is done. The only persistent
  process is the Quickshell top bar, which the compositor starts.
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

- The top bar requires `yq` at runtime. Without it, the configuration is not
  parsed and the bar has no modules.
- There is no shared icon store or theme engine. `osd` uses a built-in glyph or
  a configured PNG/SVG; the top bar uses `Quickshell.iconPath` for application
  icons and text labels for its modules.
- Quickshell has no automated test target. UI changes are verified by running
  the shell in a Wayland session.
- Niri is the tested compositor. Other compositors must provide
  `zwlr_layer_shell_v1` for `osd` and the Quickshell panels.
