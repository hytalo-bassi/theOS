# Development Guide

This guide covers setting up your development environment, building theOS components independently, running tests, and integrating changes.

## Prerequisites

- **Rust toolchain** (1.80+) and Cargo.
- **Quickshell** (0.3.2+).
- **Niri** Wayland compositor.
- **`yq`** (mikefarah v4) and Python 3.
- Development libraries: Wayland client/cursor, Cairo, Pango, fontconfig, pkg-config.

## Cloning and Submodule Initialization

Clone the main repository and initialize all component submodules recursively:

```sh
git clone --recursive https://github.com/hytalo-bassi/theOS.git
cd theOS
```

If already cloned without submodules:
```sh
git submodule update --init --recursive
```

## Independent Component Development

Each component resides in its own Git repository and can be developed independently:

```sh
# Example: Developing sessiond
cd sessiond
cargo test
cargo build --release
```

After making changes and committing in a component submodule, update the reference in the main repository:
```sh
git add sessiond
git commit -m "chore: update sessiond submodule reference"
```

## Building and Testing the Ecosystem

Use the root `Makefile` to build and verify components:

```sh
# Build the Rust OSD
make build

# Build the session daemon
make build-sessiond

# Validate YAML configurations, JSON schemas, and shell scripts
make check-config

# Run tests
make test
```

## Installing

Install binaries and link configurations:
```sh
# Install binaries, sessiond, wallpapers, the default wallpaper, and link desktop configurations
make install

# Refresh the sessiond daemon, D-Bus service, and systemd user unit only
make install-sessiond
```
*(Use `FORCE=1` to back up and replace existing configuration files).*
