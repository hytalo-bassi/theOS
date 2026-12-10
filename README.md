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
- **Standards-Based Desktop Integration**: Relies on established Freedesktop interfaces for application interoperability, including XDG Desktop Portals, PipeWire, D-Bus, and systemd user services, instead of reimplementing functionality already provided by the Linux desktop ecosystem.

---

## 2. Component Ecosystem & Architecture

```text
Niri (Wayland Compositor)
 ├─ window/workspace management & tiling
 ├─ startup ──> qs -n -d -c topbar (Quickshell topbar module)
 ├─ startup ──> qs -n -d -c launcher (Quickshell resident launcher, Mod+Space toggle)
 └─ keybind ──> ~/.config/niri/scripts/layout-switch-osd ──> osd (Rust Layer-Shell OSD)

sessiond (Optional D-Bus Canonical Configuration Authority & Hot-Reload Engine)

Desktop Integration
 ├─ xdg-desktop-portal
 │   ├─ GTK portal       → General desktop integration and fallback interfaces
 │   ├─ GNOME portal     → Screen casting integration for Niri
 │   └─ oo7 portal       → Secret Service integration
 ├─ PipeWire / WirePlumber → Media and screen-capture transport
 └─ Credential services
     ├─ oo7              → Secret storage and retrieval
     └─ GCR              → SSH agent integration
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
| **XDG Desktop Portals** | Standardized application access to desktop services, including file selection, notifications, and screen capture | Freedesktop ecosystem | D-Bus |
| **`oo7`** | Secret Service implementation and XDG Secret portal backend for application credentials | Upstream oo7 | Rust |
| **`gcr-ssh-agent`** | SSH agent for key discovery, passphrase prompts, and cryptographic signing | GNOME GCR | C / GLib |
| **PipeWire / WirePlumber** | Media transport and session management, including screen-capture streams | Freedesktop ecosystem | C |

### Desktop Integration and Credential Services

theOS uses existing Freedesktop-compatible services to provide application interoperability without coupling the desktop shell to a particular desktop suite.

**XDG Desktop Portals**

`xdg-desktop-portal` provides standardized D-Bus interfaces through which applications request access to desktop functionality. Backend selection is configured through desktop-specific portal configuration files.

The recommended integration is:

- **GTK portal (`xdg-desktop-portal-gtk`)** — General-purpose fallback and GTK-based desktop dialogs, including file selection and notifications where supported.
- **GNOME portal (`xdg-desktop-portal-gnome`)** — Screen-casting integration for Niri, working with its compositor capture functionality and PipeWire.
- **oo7 portal (`oo7-portal`)** — Implements the Secret portal interface, connecting applications to the Secret Service.

The portal configuration should explicitly select the intended backend for each supported interface. It must not assign interfaces to backends that do not implement them.

**Credential and SSH Integration**

Credential storage and SSH authentication are separate responsibilities:

- **oo7** provides a Secret Service implementation, allowing applications to store and retrieve credentials through the standard Secret Service API. Its XDG portal backend exposes this functionality to sandbox-aware applications.
- **GCR SSH Agent** provides SSH authentication independently of Secret Service. It integrates with SSH clients and applications through the standard SSH agent protocol, supporting key discovery, passphrase prompts, and signing operations.

These services complement each other: oo7 handles application secrets, while GCR handles SSH key operations. Neither replaces the other.

GCR is not an XDG Desktop Portal backend and does not require an entry in the portal routing configuration.

---

## 3. Setup & Installation Guide

### Prerequisites

- **Niri** Wayland compositor with layer-shell support.
- **Quickshell** (0.3.2+).
- **Rust toolchain** (1.80+) and Cargo.
- **`yq`** (mikefarah v4) and Python 3.
- Wayland client development libraries, Cairo, Pango, fontconfig, and pkg-config.
- **XDG Desktop Portal** infrastructure for standardized desktop application integration.
- **PipeWire and WirePlumber** for media and screen-capture integration.

### Arch Linux Dependencies

```sh
sudo pacman -S --needed base-devel pkgconf wayland cairo pango fontconfig \
  niri quickshell go-yq rust \
  xdg-desktop-portal xdg-desktop-portal-gtk \
  pipewire wireplumber \
  xdg-desktop-portal-gnome \
  oo7 gcr
```

The portal and credential packages provide complementary functionality:

| Package | Recommendation | Purpose |
|---|---|---|
| `xdg-desktop-portal` | Required | Portal frontend and D-Bus interfaces |
| `xdg-desktop-portal-gtk` | Recommended | General-purpose portal backend and fallback |
| `xdg-desktop-portal-gnome` | Recommended for Niri | Screen-casting portal integration |
| `pipewire` | Required for screen capture | Media transport |
| `wireplumber` | Recommended | PipeWire session and policy management |
| `oo7` | Recommended | Secret Service and Secret portal backend |
| `gcr` | Recommended | SSH agent integration |

Package names and availability may vary between distributions. The installation process should resolve the appropriate package names and dependencies for the target distribution.

### Cloning & Submodule Initialization

Because theOS uses Git submodules for independent component repositories, clone recursively:

```sh
git clone --recursive https://github.com/hytalo-bassi/theOS.git
cd theOS
```

*(If already cloned without submodules, run `git submodule update --init --recursive`.)*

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

*(Use `FORCE=1` to back up and replace conflicting configuration files.)*

### Desktop Integration Setup

TheOS installation should also configure the desktop integration layer:

1. Install the XDG Desktop Portal frontend and selected backend packages.
2. Install theOS-specific portal routing configuration under the system portal configuration directory.
3. Ensure the session exports the appropriate `XDG_CURRENT_DESKTOP` identifier so the portal frontend selects theOS configuration.
4. Ensure PipeWire and WirePlumber are available in the user session.
5. Enable the GCR SSH agent socket when GCR integration is installed.
6. Ensure `SSH_AUTH_SOCK` is correctly propagated to applications and terminal sessions.

The portal routing configuration should be maintained in the theOS repository, version-controlled, and installed as part of the desktop integration process. Backend selection should remain explicit and replaceable without requiring changes to the shell or compositor.

The GCR SSH agent and oo7 Secret Service should be integrated as independent user-session services. Their activation and lifecycle should not be coupled to portal backend selection.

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

Desktop integration should also be verified independently:

- Confirm that the intended portal configuration is selected for the theOS session.
- Confirm that each configured backend advertises the interfaces assigned to it.
- Verify file selection, notifications, and screen casting through their respective portal interfaces.
- Verify Secret Service availability through D-Bus.
- Verify SSH agent availability through `SSH_AUTH_SOCK` and an SSH authentication test.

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

- **Portal Configuration**: Desktop portal routing is managed through the theOS-specific portal configuration. It determines which installed backend handles each supported interface. It is independent of the shell's own configuration system.

- **Credential Services**:
  - **oo7** provides Secret Service access to applications.
  - **GCR** provides SSH agent functionality.
  - Both operate independently of `sessiond` and the portal routing policy.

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
4. **Standards-Based Integration**: Prefer established Freedesktop protocols and interoperable services over custom implementations when they satisfy the requirements. Keep backend choices explicit, modular, and replaceable.
