# Roadmap

The theOS roadmap outlines the planned evolution of the desktop ecosystem, emphasizing stability, modularity, and performance.

## Status Categories
- **Implemented**: Fully built, tested, and verified in production.
- **In Progress**: Actively under development and refinement.
- **Planned**: Architecturally defined and scheduled for upcoming releases.
- **Proposed**: Ideas under evaluation for future feasibility.

---

## Roadmap Milestones

### Phase 1: Foundation & Core Components (Implemented)
- Niri compositor integration and window rules.
- Rust OSD binary with Cairo/Pango rendering and Wayland layer-shell support.
- Quickshell topbar with reactive Niri event stream integration.

### Phase 2: Configuration Authority & Launcher Redesign (Implemented)
- `sessiond` D-Bus daemon and JSON schema validation engine.
- `theosctl` CLI utility for property management and hot-reload.
- Resident Quickshell application launcher with grid navigation, search, and views.
- Shared design tokens and UI state foundation.

### Phase 3: Wallpaper Ecosystem Integration (In Progress)
- `wallctl` management orchestrator.
- `wallctl-renderer` Wayland wallpaper rendering engine for static and animated media.

### Phase 4: Extended Ecosystem Features (Planned)
- Enhanced media controls and notification daemons.
- Multi-monitor wallpaper profiling and advanced display settings.
- Comprehensive accessibility audits and input device customization.
