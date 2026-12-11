# theOS

**theOS** is a modular, high-performance Linux desktop ecosystem built around lightweight components, consistent visual design, and explicit user control. It combines **Niri** (tiling Wayland compositor), **Quickshell** (QML shell panels), and native Rust components into a cohesive desktop without the bloat of monolithic suites.

## Features

- **Scrollable-tiling window management** via Niri with keyboard-driven workspaces.
- **Resident application launcher** (`Mod+Space`) with grid, search, favorites, and power views.
- **Persistent top bar** with workspaces, window titles, and system indicators.
- **Transient on-screen display** for keyboard-layout changes via Cairo/Pango rendering.
- **Optional canonical configuration** via `sessiond` and `theosctl`, with manual YAML fallback.
- **Freedesktop integration**: XDG Desktop Portals, PipeWire, D-Bus, and systemd user services.

## Installation

### Prerequisites

Niri, Quickshell (0.3.2+), Rust toolchain (1.80+), `yq`, Python 3, Wayland/Cairo/Pango/fontconfig development libraries, and XDG Desktop Portal plus PipeWire/WirePlumber for desktop integration.

### Arch Linux

```sh
sudo pacman -S --needed base-devel pkgconf wayland cairo pango fontconfig \
  niri quickshell go-yq rust \
  xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-gnome 
  pipewire wireplumber

cd theOS
make install                        # installs OSD, wallctl, wallctl-renderer, sessiond, wallpapers, default wallpaper, DIP icon theme, Niri and Quickshell configuration
# make install-sessiond             # optional: refresh the sessiond daemon only
# make install-oo7                  # (Recommended) for installing the Secrets Service expected by the oo7
#
# systemctl --user --now enable \   # for enabling the sessiond daemon
#   theos-sessiond
#
# systemctl --user --now enable \   # for enabling the oo7 and GCR SSH Secrets GUI
#   oo7-daemon gcr-ssh-agent.socket
```

### Clone and build

```sh
git clone --recursive https://github.com/hytalo-bassi/theOS.git
cd theOS
make build
make build-sessiond
make check-config
make install
# make install-sessiond  # optional: refresh sessiond without reinstalling everything
```

Use `FORCE=1` to back up and replace conflicting configuration files. See [`docs/installation.md`](docs/installation.md) for distribution variants and advanced configuration.

## Quick start

Start Niri, then open the launcher with `Mod+Space` and view workspaces on the top bar. Inspect configuration with `theosctl`:

```sh
theosctl get config.launcher.accent_color --json
```

Full configuration reference is in [`docs/configuration.md`](docs/configuration.md).

## Documentation

- [`docs/vision.md`](docs/vision.md) — Project philosophy
- [`docs/features.md`](docs/features.md) — Features & capabilities
- [`docs/architecture.md`](docs/architecture.md) — Component architecture
- [`docs/configuration.md`](docs/configuration.md) — Configuration guide
- [`docs/development.md`](docs/development.md) — Development setup
- [`docs/integration.md`](docs/integration.md) — Desktop integration
- [`docs/roadmap.md`](docs/roadmap.md) — Planned features
