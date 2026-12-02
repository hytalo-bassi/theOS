# Components

theOS is organized into a modular ecosystem of independent components. Each repository maintains its own development lifecycle and release versioning.

| Component | Repository | Responsibility | Technology |
|---|---|---|---|
| **`sessiond`** | `hytalo-bassi/sessiond` | Canonical configuration authority, schema validation, D-Bus API, hot-reload, and JSONL events | Rust |
| **`osd`** | `hytalo-bassi/osd` | Transient on-screen display for keyboard-layout and system feedback | Rust, Cairo, Pango, Wayland (layer-shell) |
| **`wallctl`** | `hytalo-bassi/wallctl` | Wallpaper management, configuration validation, and renderer orchestration | Rust / Shell |
| **`wallctl-renderer`** | `hytalo-bassi/wallctl-renderer` | Hardware-accelerated wallpaper rendering engine (static & animated media) | Wayland / Rendering |
| **`topbar`** *(Quickshell)* | Maintained in `theOS` / Quickshell | Persistent desktop top bar: workspace context, window titles, and system indicators | Quickshell, QML |
| **`launcher`** *(Quickshell)* | Maintained in `theOS` / Quickshell | Resident application search, grid launcher, favorites, and power controls | Quickshell, QML |
| **`niri`** *(Compositor)* | Upstream Niri project | Scrollable-tiling Wayland compositor | Rust (Niri) |

## Component Details

### `sessiond`
- **Role**: Canonical configuration engine and D-Bus service (`org.theos.Session1`).
- **Features**: Schema-validated configuration storage, atomic writes, revision tracking, hot-reload notifications, and the `theosctl` command-line utility.
- **Independence**: Operates independently; desktop components fall back to manual YAML configuration if `sessiond` is absent.

### `osd`
- **Role**: Transient visual feedback overlay.
- **Features**: Layer-shell window creation, Cairo/Pango text and icon rendering, fade-in/fade-out animations, and automatic self-termination on timeout.
- **Independence**: Invoked directly via CLI (e.g. from compositor keybind scripts).

### `wallctl` & `wallctl-renderer`
- **Role**: Wallpaper management and rendering.
- **Features**: Image and animated wallpaper decoding, frame scheduling, region management, and surface lifecycle coordination under Wayland.

### Quickshell Shell Modules (`topbar` & `launcher`)
- **Role**: Desktop shell interface.
- **Features**: High-performance QML shell integration, reactive data binding via Niri event streams, accessibility, keyboard navigation, and design token adherence.
