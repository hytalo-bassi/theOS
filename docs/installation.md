# Installation & System Configuration

This document describes how to install and configure theOS on a Wayland-enabled Linux system (Arch Linux recommended).

## System Prerequisites

Install required system packages (Arch Linux):
```sh
sudo pacman -S --needed base-devel pkgconf wayland cairo pango fontconfig \
  niri quickshell go-yq rust
```

## Building and Installing

1. Clone repository with submodules:
   ```sh
   git clone --recursive https://github.com/hytalo-bassi/theOS.git
   cd theOS
   ```
2. Build and install OSD, wallctl, wallctl-renderer, sessiond, wallpapers, the default wallpaper, and shell configurations:
   ```sh
   make build
   make install
   ```
3. Optionally refresh sessiond without reinstalling everything:
   ```sh
   make build-sessiond
   make install-sessiond
   ```

## Runtime Environment

- **Compositor**: Start Niri via your display manager or `niri --session`.
- **Topbar**: Automatically spawned at Niri startup via `niri/startup.kdl`.
- **Launcher**: Triggered via `Mod+Space` (configured in `niri/binds.kdl`).
- **OSD**: Invoked via keyboard layout switching script (`niri/scripts/layout-switch-osd`).
