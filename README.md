# theOS

theOS is a modular Linux desktop environment designed around lightweight components, consistent interfaces, and user-controlled configuration. It integrates **Niri**, **Quickshell**, and a native Rust-based **OSD** into a cohesive, customizable, and performance-conscious desktop ecosystem.

theOS is not a monolithic desktop environment. It is a small, opinionated configuration and tooling layer around independent projects:

| Component | Responsibility | Configuration |
| --- | --- | --- |
| **Niri** | Scrollable-tiling Wayland compositor: windows, workspaces, input, outputs, keybinds | `~/.config/niri/*.kdl` |
| **Quickshell** | Persistent, reactive UI: the top bar and the resident application launcher | `~/.config/quickshell/topbar/` and `~/.config/quickshell/launcher/` |
| **osd** | Transient native Wayland on-screen display for keyboard-layout changes | `~/.config/osd/config.yaml` |
| **theos-sessiond** | Optional canonical configuration authority for the top bar and launcher | `$XDG_CONFIG_HOME/theos/config.yaml` |

---

## 1. Overview & Architecture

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

The component boundaries are strictly maintained:
- **Niri** is the source of truth for window, workspace, output, and input state.
- **Quickshell** provides persistent UI clients for Niri (top bar and launcher).
- **`osd`** is a transient, event-driven overlay that exits immediately after feedback fades.
- **`theos-sessiond`** is an optional canonical configuration service; components operate fully in manual mode without it.

---

## 2. Features

| Component | Feature | Description | Status |
|---|---|---|---|
| Desktop Environment | Niri integration | Keyboard-driven Wayland compositor integration | Available |
| Topbar | Workspace and window context | Displays workspace information and active window title | Available |
| Topbar | System indicators | Displays network, volume, battery status, and clock | Available |
| Launcher | Application discovery | Search and browse installed applications through a resident launcher | Available |
| Launcher | Grid & navigation | 6×2 responsive grid, pagination, keyboard/mouse interaction | Available |
| Launcher | Views | Access favorites, recent items, and power actions | Available |
| OSD | System feedback | Transient visual feedback for keyboard-layout changes | Available |
| Configuration | Canonical configuration | Centralized settings management through `theos-sessiond` | Available |
| Configuration | Manual mode | Standalone YAML configuration mode without sessiond | Available |
| CLI | Configuration control | Inspect, change, reset, and monitor settings via `theosctl` | Available |
| Design System | Shared UI tokens | Consistent typography, colors, radii, and spacing across UI components | Available |
| Performance | Controlled loading | Persistent UI and lazy loading to minimize activation overhead (<100ms) | Verified |

---

## 3. Design Principles

- **Modular Architecture** — Independent components communicating via clean protocols (Wayland, D-Bus, IPC, sockets).
- **Lightweight Components** — Event-driven design with no idle polling loops or unnecessary background processes.
- **Consistent Visual Language** — Unified font family (`FiraCode Nerd Font`), shared design tokens, and restrained states.
- **User-Controlled Configuration** — Clear separation between manual YAML files and canonical sessiond storage.
- **Practical Maintainability** — Readable codebase, small functions, strict verification gates, and complete documentation.

---

## 4. Project Status

theOS is **actively developed and verified**. Core desktop components (Niri integration, Quickshell topbar, resident launcher, OSD, and sessiond configuration engine) are fully implemented, tested against strict acceptance criteria, and verified complete.

---

## 5. Installation & Setup

### Prerequisites

- **Niri** compositor with `zwlr_layer_shell_v1` support.
- **Quickshell** (0.3.2+).
- **`yq`** (mikefarah v4).
- **Rust 1.80+** and Cargo (for the OSD and sessiond).
- **Wayland, Cairo, Pango, fontconfig**, and `pkg-config`.

### Arch Linux Quick Install

```sh
sudo pacman -S --needed base-devel pkgconf wayland cairo pango fontconfig \
  niri quickshell go-yq rust
```

### Build & Install

From a checkout of this repository:

```sh
make build
make test
make install
```

`make install` is idempotent and safe: it copies the OSD binary to `~/.local/bin/` and symlinks desktop configurations into `~/.config/`. Existing configuration files are never overwritten silently (use `make install FORCE=1` if replacing customized files).

To enable sessiond canonical configuration mode:

```sh
make install-sessiond
```

---

## 6. Usage

- **Application Launcher**: Press `Mod+Space` (or run `qs ipc -c launcher call -- launcher toggle`) to open the resident launcher. Type to search, use arrow keys/Tab to navigate, and `Enter` to launch.
- **Topbar**: Provides workspace switching, window titles, and system indicators at the top of the screen.
- **Keyboard Layout OSD**: Switches keyboard layouts via `Alt+Space` and displays the transient OSD overlay.

---

## 7. Configuration

Each component supports independent configuration:
- **Launcher**: `~/.config/quickshell/launcher/config.yaml` (or `LAUNCHER_CONFIG`). Set `configuration.source` to `sessiond` or `manual`.
- **Topbar**: `~/.config/quickshell/topbar/config.yaml` (or `TOPBAR_CONFIG`).
- **OSD**: `~/.config/osd/config.yaml`.

When using sessiond mode, tune settings dynamically using `theosctl`:

```sh
theosctl get config.launcher.accent_color --json
theosctl set config.launcher.accent_color string:#4ade80 --wait-durable
theosctl config flush
```

Session-wide accent and foreground colours are shared through `config.ui`:

```sh
theosctl set config.ui.accent string:#4ade80 --wait-durable
theosctl set config.ui.foreground string:#e6e8ef --wait-durable
```

See [`docs/ui-tokens.md`](docs/ui-tokens.md) for the token-to-component map,
precedence rules, live-reload behavior, and troubleshooting.

---

## 8. Documentation Navigation

- **Architecture & Design**: [`docs/architecture.md`](docs/architecture.md)
- **Developer Guide**: [`docs/developer-guide.md`](docs/developer-guide.md)
- **Session-wide UI Tokens**: [`docs/ui-tokens.md`](docs/ui-tokens.md)
- **Configuration Contracts**: [`docs/design/config-contracts.md`](docs/design/config-contracts.md)
- **IPC & Feedback Contracts**: [`docs/design/ipc-and-feedback-contracts.md`](docs/design/ipc-and-feedback-contracts.md)
- **UI Design Tokens**: [`docs/design/tokens.json`](docs/design/tokens.json)
- **OSD Documentation**: [`osd/README.md`](osd/README.md)
- **Sessiond User Guide**: [`sessiond/README.md`](sessiond/README.md)

---

## 9. License & Project Information

Refer to repository metadata and license files for licensing and contribution terms.
