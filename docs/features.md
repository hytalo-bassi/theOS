# Features & Capabilities

theOS provides a robust set of features across its modular ecosystem.

## Implemented Features

### 1. Window & Workspace Management (Niri Integration)
- Scrollable-tiling layout engine.
- Keyboard-driven workspace switching and window manipulation.
- Declarative KDL configuration (`niri/config.kdl`).

### 2. Desktop Shell (`topbar`)
- Workspace indicator and active window title tracking.
- System status widgets (Clock, Volume, Wifi, Battery).
- Reactive binding to Niri JSON event streams.

### 3. Application Launcher (`launcher`)
- Resident background service with instant show/hide toggle (`Mod+Space`).
- 6×2 responsive application grid with pagination.
- Search filtering, categorization, favorites, recent history, and power management view.

### 4. On-Screen Display (`osd`)
- Transient native Wayland layer-shell overlay.
- Cairo & Pango accelerated rendering for keyboard layout changes.
- Automatic fade and self-termination.

### 5. Configuration Architecture (`sessiond` & `theosctl`)
- Canonical schema validation (`config.launcher.json`, `config.quickshell_topbar.json`, `config.ui.json`).
- D-Bus API (`org.theos.Session1`) for runtime snapshot retrieval and change observation.
- `theosctl` command-line utility for inspecting, setting, flushing, and resetting configuration values.
- Seamless fallback to manual YAML files (`config.yaml`).

### 6. Design System & Visual Tokens
- Unified design tokens (`docs/design/tokens.json`) covering typography (`FiraCode Nerd Font`), spacing, border radii, and color palettes.
- Session-wide accent and foreground color synchronization (`config.ui`).

## Planned & Proposed Features
- Extended wallpaper transition animations and multi-monitor scheduling (`wallctl-renderer`).
- Advanced audio/media control widgets in the topbar.
- Comprehensive accessibility enhancements (screen reader integration, high-contrast themes).
