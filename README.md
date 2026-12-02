# theOS

**theOS** is a modular, high-performance Linux desktop ecosystem engineered around lightweight components, consistent visual design, and explicit user control. It integrates **Niri**, **Quickshell**, and native Rust-based components into a cohesive, customizable, and resource-conscious desktop environment without the bloat of monolithic desktop suites.

---

## 1. The Vision: What is theOS and Why Does It Exist?

Most modern Linux desktop environments fall into two problematic categories:
1. **Monolithic Suites** — Heavy, rigid desktop environments that tightly couple window management, panels, configuration services, and applications into an entangled codebase with high RAM overhead and inflexible workflows.
2. **Disjointed Script Collections** — Loose assortments of third-party widgets and shell scripts that lack visual consistency, reliable configuration synchronization, and predictable lifecycles.

**theOS** solves this by adopting a **modular ecosystem architecture**. 
- **Independent Component Repositories**: Every major component (`sessiond`, `osd`, `wallctl`, `wallctl-renderer`) is an independent Git repository with its own release and test lifecycle, referenced by the main integration repository via Git submodules.
- **Strict Protocol Boundaries**: Components communicate through clean, standard protocols—Wayland protocols (`zwlr_layer_shell_v1`), D-Bus interfaces (`org.theos.Session1`), IPC sockets, and human-readable YAML/KDL configurations.
- **Resource Consciousness**: Designed for extreme performance and low overhead (<300 MB combined RAM target), avoiding idle polling loops and bloated frameworks. Target low-end hardware as a first-class citizen.
- **User Control**: Configuration is explicit, human-readable, and fully inspectable via command-line tooling (`theosctl`) or manual editing.

---

## 2. Component Ecosystem & Architecture

```text
Niri (Wayland Compositor)
 ├─ window/workspace management & tiling
 ├─ startup ──> qs -n -d -c topbar (Quickshell topbar module)
 ├─ startup ──> qs -n -d -c launcher (Quickshell resident launcher, Mod+Space toggle)
 └─ keybind ──> ~/.config/niri/scripts/layout-switch-osd ──> osd (Rust Layer-Shell OSD)
 
sessiond (Optional D-Bus Canonical Configuration Authority & Hot-Reload Engine)
```

| Component | Responsibility | Repository | Technology |
|---|---|---|---|
| **`sessiond`** | Canonical configuration authority, D-Bus API, schema validation, hot-reload | `hytalo-bassi/sessiond` (Submodule) | Rust |
| **`osd`** | Transient on-screen display for keyboard layout and system feedback | `hytalo-bassi/osd` (Submodule) | Rust, Cairo, Pango |
| **`wallctl`** | Wallpaper management and orchestration | `hytalo-bassi/wallctl` (Submodule) | Rust / Shell |
| **`wallctl-renderer`** | Hardware-accelerated wallpaper rendering engine | `hytalo-bassi/wallctl-renderer` (Submodule) | Wayland / Rendering |
| **`topbar`** | Persistent desktop top bar (workspaces, window titles, system indicators) | `shell/topbar` | Quickshell (QML) |
| **`launcher`** | Resident application search, 6×2 grid launcher, favorites, power controls | `shell/launcher` | Quickshell (QML) |
| **`niri`** | Scrollable-tiling Wayland compositor | Upstream Niri | Rust |

---

## 3. Setup & Installation Guide

### Prerequisites
- **Niri** Wayland compositor with layer-shell support.
- **Quickshell** (0.3.2+).
- **Rust toolchain** (1.80+) and Cargo.
- **`yq`** (mikefarah v4) and Python 3.
- Wayland client development libraries, Cairo, Pango, fontconfig, and pkg-config.

### Arch Linux Dependencies
```sh
sudo pacman -S --needed base-devel pkgconf wayland cairo pango fontconfig \
  niri quickshell go-yq rust
```

### Cloning & Submodule Initialization
Because theOS uses Git submodules for independent component repositories, clone recursively:
```sh
git clone --recursive https://github.com/hytalo-bassi/theOS.git
cd theOS
```
*(If already cloned without submodules, run `git submodule update --init --recursive`)*.

### Building & Installing
```sh
# Build Rust OSD and sessiond binaries
make build
make build-sessiond

# Validate YAML configurations, JSON schemas, and scripts
make check-config

# Install OSD binary and link desktop configurations into ~/.config/
make install

# Install sessiond daemon, D-Bus service, and systemd user unit
make install-sessiond
```
*(Use `FORCE=1` to back up and replace conflicting configuration files).*

---

## 4. Development Workflow

theOS is designed for decoupled, independent component development.

### Developing an Individual Component
1. Enter any component submodule directory (e.g., `sessiond/`, `osd/`, `wallctl/`, `wallctl-renderer/`):
   ```sh
   cd sessiond
   ```
2. Develop, test, and build independently:
   ```sh
   cargo test
   cargo build --release
   ```
3. Commit changes inside the component repository.
4. Return to the main theOS integration repository and update the pinned submodule reference:
   ```sh
   git add sessiond
   git commit -m "chore: update sessiond submodule reference"
   ```

### Verifying Ecosystem Integration
Run `make check-config` or `make test` in the root repository to validate configuration files, JSON schemas, and shell scripts across the ecosystem.

---

## 5. Configuration & Usage

- **Manual Mode**: Components operate independently using local YAML files:
  - Topbar: `~/.config/quickshell/topbar/config.yaml`
  - Launcher: `~/.config/quickshell/launcher/config.yaml`
  - OSD: `~/.config/osd/config.yaml`
- **Canonical Mode (`sessiond`)**: When `sessiond` is active, settings are managed centrally via `theosctl`:
  ```sh
  theosctl get config.launcher.accent_color --json
  theosctl set config.launcher.accent_color string:#4ade80 --wait-durable
  theosctl config flush
  ```

---

## 6. Documentation Navigation

- **Vision & Philosophy**: [`docs/vision.md`](docs/vision.md), [`docs/principles.md`](docs/principles.md)
- **Architecture & Components**: [`docs/architecture.md`](docs/architecture.md), [`docs/components.md`](docs/components.md)
- **Features & Roadmap**: [`docs/features.md`](docs/features.md), [`docs/roadmap.md`](docs/roadmap.md)
- **Configuration & Development**: [`docs/configuration.md`](docs/configuration.md), [`docs/development.md`](docs/development.md)
- **Installation & Integration**: [`docs/installation.md`](docs/installation.md), [`docs/integration.md`](docs/integration.md)
- **Design System**: [`docs/design-system.md`](docs/design-system.md)

---

## 7. Contributing & Improving theOS

Contributions are welcome! Please follow these guidelines:
1. **Component-Level Changes**: Make bug fixes and feature additions within the respective component repository (`sessiond`, `osd`, `wallctl`, etc.).
2. **Ecosystem Integration**: Keep the main integration repository focused on architecture, documentation, submodules, and project-level tooling.
3. **Performance & Simplicity**: Adhere to the core philosophy of minimalism and low resource usage. Avoid adding unnecessary dependencies or background polling.
