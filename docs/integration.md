# Integration Architecture

theOS integrates independent projects into a coherent desktop environment through explicit communication protocols.

## Integration Contracts

1. **Wayland & Layer Shell**:
   - Niri acts as the tiling compositor.
   - OSD and Quickshell panels utilize `zwlr_layer_shell_v1` for surface positioning and overlay rendering.

2. **D-Bus & IPC**:
   - `sessiond` exposes the `org.theos.Session1` D-Bus service for session configuration management and hot-reload signaling.
   - Quickshell panels communicate via Quickshell's internal IPC (`qs ipc`) and Niri JSON event streams (`niri msg --json event-stream`).

3. **Configuration Precedence**:
   - Components attempt to connect to `sessiond` for canonical configuration.
   - If `sessiond` is unavailable, components fall back to standalone local YAML configuration files.
