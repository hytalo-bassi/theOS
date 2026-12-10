
install-oo7:
	@command -v pacman >/dev/null 2>&1 || { \
		echo "error: install-oo7 currently supports Arch Linux (pacman) only" >&2; \
		exit 1; \
	}
	@command -v sudo >/dev/null 2>&1 || { \
		echo "error: sudo is required to install the system package 'oo7'" >&2; \
		exit 1; \
	}
	sudo pacman -S --needed oo7

install-icons:
	@target_dir="$(DESTDIR)$(ICON_DIR)/theos-default"; \
	parent_dir="$$(dirname "$$target_dir")"; \
	mkdir -p "$$parent_dir" 2>/dev/null || true; \
	if [ -w "$$parent_dir" ] || [ "$(shell id -u)" -eq 0 ]; then \
		mkdir -p "$$target_dir"; \
		set -e; tmp=$$(mktemp); trap 'rm -f "$$tmp"' 0; \
		find icons/theos-default -type f -print > "$$tmp"; \
		while IFS= read -r src; do \
			rel=$${src#icons/theos-default/}; \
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
		'  test          Run Rust tests and validate configuration/scripts' \
		'  install       Install the OSD binary, link configuration, and install icon theme' \
		'  install-icons Install or update default icon theme under /usr/share or local share' \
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
		'  FORCE=1       Back up conflicting configuration files and replace them' \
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
