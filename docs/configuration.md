# Configuration Guide

theOS supports two distinct configuration modes: **Canonical Mode** (via `sessiond`) and **Manual Mode** (standalone YAML files).

## 1. Canonical Configuration (`sessiond`)

When `sessiond` is running, it acts as the centralized configuration authority for desktop components.

- **Storage**: Canonical state is persisted in `$XDG_CONFIG_HOME/theos/config.yaml`.
- **Schemas**: Validated against JSON schemas located in `sessiond/schemas/`.
- **Control**: Managed via `theosctl`.

### Common `theosctl` Commands
```sh
# Get a configuration value
theosctl get config.launcher.accent_color --json

# Set a configuration value atomically
theosctl set config.launcher.accent_color string:#4ade80 --wait-durable

# Inspect session-wide UI tokens
theosctl get config.ui.accent --json

# Flush configuration changes
theosctl config flush
```

## 2. Manual Configuration

If `sessiond` is not installed or active, components operate in manual mode using independent YAML files:
- **Launcher**: `~/.config/quickshell/launcher/config.yaml`
- **Topbar**: `~/.config/quickshell/topbar/config.yaml`
- **OSD**: `~/.config/osd/config.yaml`

In manual mode, configuration changes require editing the respective YAML files directly.
