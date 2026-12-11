# theOS — build, test, install
#
# Targets:
#   make build          Build the Rust OSD in release mode
#   make build-sessiond Build the standalone session daemon in release mode
#   make build-wallctl  Build the wallctl CLI in release mode
#   make build-wallctl-renderer Build the wallpaper renderer in release mode
#   make test           Run Rust tests and validate configuration/scripts
#   make install        Install core theOS (OSD, wallctl, renderer, sessiond, wallpapers, configuration, icons)
#   make install-osd    Install the OSD binary and its schema
#   make install-wallctl Install the wallctl CLI and wallpaper schema
#   make install-wallctl-renderer Install the resident wallpaper renderer
#   make install-config Install the default OSD, Niri, and Quickshell configuration
#   make install-icons  Install or update the default icon theme
#   make install-wallpapers Install the bundled wallpapers (system or per-user data dir)
#   make install-default-wallpaper Install wallpapers and seed the first-run wallpaper in sessiond
#   make install-oo7    Install oo7 Secret Service and its XDG Secret portal backend (Arch Linux)
#   make install-sessiond Install the daemon, D-Bus activation file, and user unit
#   make clean          Remove generated Rust build artifacts
#   make check-config   Validate YAML, scripts, and Niri configuration only
#   make help           Show this help
#   make verify         Run full verification gate (generic profiles)
#   make verify-task    Criterion-level verification for a task (TASK_ID=...)
#   make verify-status  Report recorded completion status for a task (TASK_ID=...)
#   make verify-enforcement  Run adversarial enforcement self-test
#
# Overrides:
#   PREFIX=~/.local     Install prefix for binaries (default: $(HOME)/.local)
#   BINDIR=...          Binary directory (default: $(PREFIX)/bin)
#   CONFIG_HOME=...     Configuration root (default: $XDG_CONFIG_HOME or ~/.config)
#   DBUS_SERVICES_DIR   D-Bus session service directory (default: $XDG_DATA_HOME/dbus-1/services)
#   SYSTEMD_USER_DIR    systemd user unit directory (default: $XDG_DATA_HOME/systemd/user)
#   SCHEMA_DIR          shipped schema directory (default: $XDG_DATA_HOME/theos/schemas.d)
#   FORCE=1             Back up conflicting configuration files and replace them
#   CARGO=cargo         Cargo executable
#   TASK_ID=...         Task ID for verify-task / verify-status targets

SHELL := /bin/sh

CARGO ?= cargo
DESTDIR ?=
PREFIX ?= $(HOME)/.local
BINDIR ?= $(PREFIX)/bin
CONFIG_HOME ?= $(if $(XDG_CONFIG_HOME),$(XDG_CONFIG_HOME),$(HOME)/.config)
FORCE ?= 0

OSD_MANIFEST := osd/Cargo.toml
OSD_BIN := osd/target/release/osd
OSD_EXAMPLE := osd/config.example.yaml

WALLCTL_MANIFEST := wallctl/Cargo.toml
WALLCTL_BIN := wallctl/target/release/wallctl
WALLCTL_SCHEMA := wallctl/schemas/config.wallpaper.json

WALLCTL_RENDERER_MANIFEST := wallctl-renderer/Cargo.toml
WALLCTL_RENDERER_BIN := wallctl-renderer/target/release/wallctl-renderer

SESSIOND_MANIFEST := sessiond/Cargo.toml
SESSIOND_INSTALL := sessiond/scripts/install.sh
DATA_HOME ?= $(if $(XDG_DATA_HOME),$(XDG_DATA_HOME),$(PREFIX)/share)
ICON_DIR ?= $(DATA_HOME)/theos/icons
WALLPAPERS_SRC := assets/wallpapers
# Root installs belong to the system; regular users get a per-user copy.
WALLPAPER_DIR ?= $(if $(filter 0,$(shell id -u)),/usr/share/theOS/wallpapers,$(HOME)/.local/share/theOS/wallpapers)
DEFAULT_WALLPAPER ?= $(WALLPAPER_DIR)/meeting_poing.png
# Capture the pre-install state at parse time so the first-run wallpaper seed
# can distinguish a fresh install from an upgrade/re-run.
WALLCTL_PREINSTALLED := $(if $(and $(wildcard $(DESTDIR)$(BINDIR)/wallctl),$(wildcard $(DESTDIR)$(BINDIR)/wallctl-renderer)),1,0)
DBUS_SERVICES_DIR ?= $(DATA_HOME)/dbus-1/services
SYSTEMD_USER_DIR ?= $(DATA_HOME)/systemd/user
SCHEMA_DIR ?= $(DATA_HOME)/theos/schemas.d
SESSIOND_SCHEMA := sessiond/schemas/config.launcher.json
OSD_SCHEMA := osd/schemas/config.osd.json

NIRI_SRC := niri
QS_SRC := shell/topbar
QS_DEST := $(CONFIG_HOME)/quickshell/topbar
QS_LAUNCHER_SRC := shell/launcher
QS_LAUNCHER_DEST := $(CONFIG_HOME)/quickshell/launcher

INSTALL_FILE := $(CURDIR)/scripts/install-file.sh

.PHONY: all build build-sessiond build-wallctl build-wallctl-renderer test check-config \
	install install-osd install-wallctl install-wallctl-renderer \
	install-osd-config install-niri-config install-quickshell-config install-config \
	install-sessiond install-icons install-wallpapers install-default-wallpaper install-oo7 clean help

all: build

build:
	@if [ "$$({ id -u; } 2>/dev/null || echo 1)" -eq 0 ]; then \
		echo "error: do not run 'make build' under root / sudo." >&2; \
		echo "Run 'make build' as your regular user." >&2; \
		exit 1; \
	fi
	$(CARGO) build --release --locked --manifest-path "$(OSD_MANIFEST)"

build-sessiond:
	@if [ "$$({ id -u; } 2>/dev/null || echo 1)" -eq 0 ]; then \
		echo "error: do not run 'make build-sessiond' under root / sudo." >&2; \
		echo "Run 'make build-sessiond' as your regular user." >&2; \
		exit 1; \
	fi
	$(CARGO) build --release --locked --manifest-path "$(SESSIOND_MANIFEST)"

build-wallctl:
	@if [ "$$({ id -u; } 2>/dev/null || echo 1)" -eq 0 ]; then \
		echo "error: do not run 'make build-wallctl' under root / sudo." >&2; \
		echo "Run 'make build-wallctl' as your regular user." >&2; \
		exit 1; \
	fi
	$(CARGO) build --release --locked --manifest-path "$(WALLCTL_MANIFEST)"

build-wallctl-renderer:
	@if [ "$$({ id -u; } 2>/dev/null || echo 1)" -eq 0 ]; then \
		echo "error: do not run 'make build-wallctl-renderer' under root / sudo." >&2; \
		echo "Run 'make build-wallctl-renderer' as your regular user." >&2; \
		exit 1; \
	fi
	$(CARGO) build --release --locked --manifest-path "$(WALLCTL_RENDERER_MANIFEST)"

test: check-config
	$(CARGO) test --locked --manifest-path "$(OSD_MANIFEST)"

check-config:
	@command -v yq >/dev/null 2>&1 || { \
		echo "error: yq (mikefarah v4) is required to validate YAML configuration" >&2; \
		exit 1; \
	}
	@yq -e '.' "$(OSD_EXAMPLE)" >/dev/null && echo "ok: $(OSD_EXAMPLE)"
	@yq -e '.' "$(QS_SRC)/config.yaml" >/dev/null && echo "ok: $(QS_SRC)/config.yaml"
	@yq -e '.' "$(QS_LAUNCHER_SRC)/config.yaml" >/dev/null && echo "ok: $(QS_LAUNCHER_SRC)/config.yaml"
	@set -e; for schema in "$(SESSIOND_SCHEMA)" \
		sessiond/schemas/config.quickshell_topbar.json \
		sessiond/schemas/config.ui.json \
		"$(OSD_SCHEMA)" \
		"$(WALLCTL_SCHEMA)"; do \
		python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$$schema" >/dev/null; \
		echo "ok: $$schema"; \
	done
	@sh -n "$(INSTALL_FILE)" && echo "ok: $(INSTALL_FILE)"
	@sh -n scripts/migrate-topbar-config.sh && echo "ok: scripts/migrate-topbar-config.sh"
	@sh -n scripts/agent/check-topbar-sessiond.sh && echo "ok: scripts/agent/check-topbar-sessiond.sh"
	@sh -n scripts/agent/check-topbar-module-style.sh && echo "ok: scripts/agent/check-topbar-module-style.sh"
	@sh -n scripts/agent/check-launcher.sh && echo "ok: scripts/agent/check-launcher.sh"
	@sh -n scripts/agent/check-osd-global-ui.sh && echo "ok: scripts/agent/check-osd-global-ui.sh"
	@sh -n scripts/agent/check-session-ui-docs.sh && echo "ok: scripts/agent/check-session-ui-docs.sh"
	@sh -n scripts/agent/check-install-default-wallpaper.sh && echo "ok: scripts/agent/check-install-default-wallpaper.sh"
	@if command -v bash >/dev/null 2>&1; then \
		bash -n "$(NIRI_SRC)/scripts/layout-switch-osd" \
			&& echo "ok: $(NIRI_SRC)/scripts/layout-switch-osd"; \
	else \
		echo "note: bash not found; skipped layout helper syntax check"; \
	fi
	@if command -v niri >/dev/null 2>&1; then \
		if niri validate -c "$(NIRI_SRC)/config.kdl" >/dev/null 2>&1; then \
			echo "ok: $(NIRI_SRC)/config.kdl"; \
		else \
			echo "error: invalid Niri configuration" >&2; \
			niri validate -c "$(NIRI_SRC)/config.kdl"; \
			exit 1; \
		fi; \
	else \
		echo "note: niri not found; skipped Niri configuration validation"; \
	fi

# Install the OSD executable and the schema consumed by its configuration tooling.
install-osd: build
	install -Dm644 "$(OSD_SCHEMA)" "$(DESTDIR)$(SCHEMA_DIR)/config.osd.json"
	@echo "ok: $(DESTDIR)$(SCHEMA_DIR)/config.osd.json"
	install -Dm755 "$(OSD_BIN)" "$(DESTDIR)$(BINDIR)/osd"
	@echo "ok: $(DESTDIR)$(BINDIR)/osd"

# Install the wallpaper control CLI and the schema consumed by sessiond.
install-wallctl: build-wallctl
	install -Dm644 "$(WALLCTL_SCHEMA)" "$(DESTDIR)$(SCHEMA_DIR)/config.wallpaper.json"
	@echo "ok: $(DESTDIR)$(SCHEMA_DIR)/config.wallpaper.json"
	install -Dm755 "$(WALLCTL_BIN)" "$(DESTDIR)$(BINDIR)/wallctl"
	@echo "ok: $(DESTDIR)$(BINDIR)/wallctl"

# Install the resident wallpaper renderer launched on demand by wallctl.
install-wallctl-renderer: build-wallctl-renderer
	install -Dm755 "$(WALLCTL_RENDERER_BIN)" "$(DESTDIR)$(BINDIR)/wallctl-renderer"
	@echo "ok: $(DESTDIR)$(BINDIR)/wallctl-renderer"

# Install the example OSD configuration without replacing user changes by default.
install-osd-config:
	@if [ -e "$(CONFIG_HOME)/osd/config.yaml" ]; then \
		if [ "$(FORCE)" = "1" ]; then \
			backup="$(CONFIG_HOME)/osd/config.yaml.bak.$$(date +%Y%m%d-%H%M%S)"; \
			mv "$(CONFIG_HOME)/osd/config.yaml" "$$backup"; \
			install -Dm644 "$(OSD_EXAMPLE)" "$(CONFIG_HOME)/osd/config.yaml"; \
			echo "backup: $$backup"; \
			echo "copy: $(CONFIG_HOME)/osd/config.yaml"; \
		else \
			echo "keep: $(CONFIG_HOME)/osd/config.yaml (set FORCE=1 to back up and replace)"; \
		fi; \
	else \
		install -Dm644 "$(OSD_EXAMPLE)" "$(CONFIG_HOME)/osd/config.yaml"; \
		echo "copy: $(CONFIG_HOME)/osd/config.yaml"; \
	fi

# Install the Niri configuration tree.
install-niri-config:
	@set -e; tmp=$$(mktemp); trap 'rm -f "$$tmp"' 0; \
	find "$(NIRI_SRC)" -type f -print > "$$tmp"; \
	while IFS= read -r src; do \
		rel=$${src#$(NIRI_SRC)/}; \
		FORCE=$(FORCE) "$(INSTALL_FILE)" "$$src" "$(CONFIG_HOME)/niri/$$rel"; \
	done < "$$tmp"

# Install Quickshell topbar and launcher configuration trees.
install-quickshell-config:
	@set -e; tmp=$$(mktemp); trap 'rm -f "$$tmp"' 0; \
	find "$(QS_SRC)" -type f -print > "$$tmp"; \
	while IFS= read -r src; do \
		rel=$${src#$(QS_SRC)/}; \
		FORCE=$(FORCE) "$(INSTALL_FILE)" "$$src" "$(QS_DEST)/$$rel"; \
	done < "$$tmp"
	@set -e; tmp=$$(mktemp); trap 'rm -f "$$tmp"' 0; \
	find "$(QS_LAUNCHER_SRC)" -type f -print > "$$tmp"; \
	while IFS= read -r src; do \
		rel=$${src#$(QS_LAUNCHER_SRC)/}; \
		FORCE=$(FORCE) "$(INSTALL_FILE)" "$$src" "$(QS_LAUNCHER_DEST)/$$rel"; \
	done < "$$tmp"

# Group all user configuration installation under one reusable target.
install-config: install-osd-config install-niri-config install-quickshell-config

# Main entry point: install the core theOS userland, including sessiond, the
# bundled wallpapers, and the first-run wallpaper seed. oo7 remains separate.
install: install-osd install-wallctl install-wallctl-renderer install-config install-icons install-default-wallpaper
	@echo "theOS core installation completed."

install-oo7:
	@command -v pacman >/dev/null 2>&1 || { \
		echo "error: install-oo7 currently supports Arch Linux (pacman) only" >&2; \
		exit 1; \
	}
	@command -v sudo >/dev/null 2>&1 || { \
		echo "error: sudo is required to install the system package 'oo7'" >&2; \
		exit 1; \
	}
	sudo pacman -S --needed oo7 gcr libsecrets

install-icons:
	@target_dir="$(DESTDIR)$(ICON_DIR)/theos-default"; \
	parent_dir="$$(dirname "$$target_dir")"; \
	mkdir -p "$$parent_dir" 2>/dev/null || true; \
	if [ -w "$$parent_dir" ] || [ "$(shell id -u)" -eq 0 ]; then \
		mkdir -p "$$target_dir"; \
		set -e; tmp=$$(mktemp); trap 'rm -f "$$tmp"' 0; \
		find assets/icons/theos-default -type f -print > "$$tmp"; \
		while IFS= read -r src; do \
			rel=$${src#assets/icons/theos-default/}; \
			install -Dm644 "$$src" "$$target_dir/$$rel"; \
			echo "install: $$target_dir/$$rel"; \
		done < "$$tmp"; \
	elif command -v sudo >/dev/null 2>&1; then \
		echo "Elevation required to install icons to $(ICON_DIR) (using sudo)..."; \
		sudo $(MAKE) install-icons DESTDIR="$(DESTDIR)" ICON_DIR="$(ICON_DIR)" DATA_HOME="$(DATA_HOME)"; \
	elif command -v doas >/dev/null 2>&1; then \
		echo "Elevation required to install icons to $(ICON_DIR) (using doas)..."; \
		doas $(MAKE) install-icons DESTDIR="$(DESTDIR)" ICON_DIR="$(ICON_DIR)" DATA_HOME="$(DATA_HOME)"; \
	else \
		echo "error: root privileges required to write to $$parent_dir" >&2; \
		exit 1; \
	fi

# Install the bundled wallpapers. Elevated installs (sudo / root) go to the
# system data directory; regular users install into their own data directory.
install-wallpapers:
	@target_dir="$(DESTDIR)$(WALLPAPER_DIR)"; \
	mkdir -p "$$target_dir"; \
	set -e; tmp=$$(mktemp); trap 'rm -f "$$tmp"' 0; \
	find "$(WALLPAPERS_SRC)" -type f -print > "$$tmp"; \
	while IFS= read -r src; do \
		rel=$${src#$(WALLPAPERS_SRC)/}; \
		install -Dm644 "$$src" "$$target_dir/$$rel"; \
		echo "install: $$target_dir/$$rel"; \
	done < "$$tmp"
	@echo "wallpapers installed to $(DESTDIR)$(WALLPAPER_DIR)"

# Seed the first-run wallpaper through sessiond. The wallctl schema is installed
# before the daemon is restarted so the namespace is available to theosctl.
# Existing wallctl/renderer installations with an existing sessiond source or
# wallctl config are left untouched unless FORCE=1 is set.
install-default-wallpaper: install-wallctl install-wallctl-renderer install-sessiond install-wallpapers
	@if [ -n "$(DESTDIR)" ]; then \
		echo "skip: staged install; not restarting sessiond or setting the wallpaper"; \
		exit 0; \
	fi
	@if [ "$(shell id -u)" -eq 0 ]; then \
		echo "skip: run the wallpaper setup as the desktop user, not root"; \
		exit 0; \
	fi
	@set -e; \
	theosctl_bin="$(BINDIR)/theosctl"; \
	if [ ! -x "$$theosctl_bin" ]; then \
		theosctl_bin=$$(command -v theosctl || true); \
	fi; \
	if [ -z "$$theosctl_bin" ]; then \
		echo "error: theosctl not found; cannot set the default wallpaper" >&2; \
		exit 1; \
	fi; \
	if [ ! -f "$(abspath $(DEFAULT_WALLPAPER))" ]; then \
		echo "error: default wallpaper not found: $(abspath $(DEFAULT_WALLPAPER))" >&2; \
		exit 1; \
	fi; \
	if ! command -v systemctl >/dev/null 2>&1; then \
		echo "error: systemctl is required to restart theos-sessiond" >&2; \
		exit 1; \
	fi; \
	systemctl --user daemon-reload; \
	systemctl --user restart theos-sessiond; \
	if ! "$$theosctl_bin" schema show config.wallpaper >/dev/null 2>&1; then \
		echo "error: theos-sessiond did not load the config.wallpaper schema" >&2; \
		exit 1; \
	fi; \
	wallpaper_source="$$("$$theosctl_bin" get config.wallpaper.source 2>/dev/null || true)"; \
	wallctl_config="$${WALLCTL_CONFIG:-$(CONFIG_HOME)/wallctl/config.yaml}"; \
	if [ "$(WALLCTL_PREINSTALLED)" = "1" ] && [ "$(FORCE)" != "1" ] && \
	   { { [ -n "$$wallpaper_source" ] && [ "$$wallpaper_source" != '""' ]; } || [ -f "$$wallctl_config" ]; }; then \
		echo "keep: existing wallpaper configuration (theosctl source=$$wallpaper_source)"; \
		exit 0; \
	fi; \
	"$$theosctl_bin" set config.wallpaper.source "$(abspath $(DEFAULT_WALLPAPER))" --wait-durable; \
	echo "default wallpaper: $(abspath $(DEFAULT_WALLPAPER))"

install-sessiond: build-sessiond
	BIN_SOURCE=sessiond/target/release \
	DESTDIR="$(DESTDIR)" \
	PREFIX="$(PREFIX)" \
	BINDIR="$(BINDIR)" \
	XDG_DATA_HOME="$(XDG_DATA_HOME)" \
	DBUS_SERVICES_DIR="$(DBUS_SERVICES_DIR)" \
	SYSTEMD_USER_DIR="$(SYSTEMD_USER_DIR)" \
	SCHEMA_DIR="$(SCHEMA_DIR)" \
	sh "$(SESSIOND_INSTALL)"

clean:
	$(CARGO) clean --manifest-path "$(OSD_MANIFEST)"

help:
	@printf '%s\n' \
		'theOS' \
		'' \
		'Usage: make <target> [VARIABLE=value]' \
		'' \
		'Targets:' \
		'  build         Build the Rust OSD in release mode' \
		'  build-sessiond Build the standalone session daemon in release mode' \
		'  build-wallctl Build the wallpaper control CLI in release mode' \
		'  build-wallctl-renderer Build the resident wallpaper renderer in release mode' \
		'  test          Run Rust tests and validate configuration/scripts' \
		'  install       Install core theOS: OSD, wallctl, renderer, sessiond, wallpapers, config, and icons' \
		'  install-osd   Install the OSD binary and schema' \
		'  install-wallctl Install the wallctl CLI and wallpaper schema' \
		'  install-wallctl-renderer Install the resident wallpaper renderer' \
		'  install-config Install default OSD, Niri, and Quickshell configuration' \
		'  install-icons Install or update the default icon theme' \
		'  install-wallpapers Install bundled wallpapers (system or per-user data dir)' \
		'  install-default-wallpaper Restart sessiond and seed the first-run wallpaper' \
		'  install-oo7   Install oo7 Secret Service and XDG Secret portal backend (Arch Linux)' \
		'  install-sessiond Install daemon, D-Bus activation file, and user unit' \
		'  clean         Remove generated Rust build artifacts' \
		'  check-config  Validate YAML, scripts, and Niri configuration only' \
		'  help          Show this help' \
		'  verify        Run full verification gate (generic profiles)' \
		'  verify-task   Criterion-level verification for a task (TASK_ID=...)' \
		'  verify-status Report recorded completion status for a task (TASK_ID=...)' \
		'  verify-enforcement Run adversarial enforcement self-test' \
		'' \
		'Variables:' \
		'  PREFIX        Install prefix for binaries (default: $$HOME/.local)' \
		'  BINDIR        Binary directory (default: $$PREFIX/bin)' \
		'  CONFIG_HOME   Configuration root (default: $$XDG_CONFIG_HOME or $$HOME/.config)' \
		'  DBUS_SERVICES_DIR D-Bus session service directory' \
		'  SYSTEMD_USER_DIR  systemd user unit directory' \
		'  SCHEMA_DIR    Shipped schema directory' \
		'  WALLPAPER_DIR Wallpaper destination (default: system when root, else ~/.local/share/theOS/wallpapers)' \
		'  DEFAULT_WALLPAPER First-run wallpaper (default: $$WALLPAPER_DIR/meeting_poing.png)' \
		'  FORCE=1       Back up/replace conflicting config and reset the default wallpaper' \
		'  DESTDIR       Stage installation under this prefix' \
		'  CARGO         Cargo executable (default: cargo)' \
		'  TASK_ID       Task ID for verify-task / verify-status targets'

# --- Enforcement System & Verification Gate Targets ---
.PHONY: verify verify-test verify-config verify-install verify-task verify-status verify-enforcement

verify:
	@sh scripts/agent/verify.sh all

verify-test:
	@sh scripts/agent/verify.sh test

verify-config:
	@sh scripts/agent/verify.sh config

verify-install:
	@sh scripts/agent/verify.sh install

verify-task:
	@if [ -z "$(TASK_ID)" ]; then \
		echo "error: TASK_ID is required (e.g. make verify-task TASK_ID=task-...)" >&2; \
		exit 1; \
	fi
	@sh scripts/agent/verify.sh task "$(TASK_ID)"

verify-status:
	@if [ -z "$(TASK_ID)" ]; then \
		echo "error: TASK_ID is required (e.g. make verify-status TASK_ID=task-...)" >&2; \
		exit 1; \
	fi
	@sh scripts/agent/verify.sh status "$(TASK_ID)"

verify-enforcement:
	@python3 scripts/agent/test_enforcement.py
