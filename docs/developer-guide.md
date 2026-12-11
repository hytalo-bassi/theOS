# Developer guide: sessiond and the system workflow

This guide is the shortest path for a developer who needs to build theOS, run
it, read or change configuration through `theos-sessiond`, or add a component
that consumes session-wide settings. Deep reference material lives in
[`sessiond/docs/`](../sessiond/docs/); this page shows how the pieces fit
together and where to start.

## 1. Mental model

theOS is a set of independent programs with one optional configuration
authority:

```text
theosctl / component client
        |
        | D-Bus (org.theos.Session1)
        v
theos-sessiond
  defaults  <  user YAML  <  daemon overrides
        |
        | GetSnapshot / ConfigChanged
        v
Quickshell launcher, Quickshell top bar, osd
```

- **Niri** owns windows, workspaces, outputs, input, and layer-shell hosting.
- **theos-sessiond** owns validated canonical configuration and persistence.
  It does not render anything and does not supervise other processes.
- **Quickshell launcher** and **Quickshell top bar** are separate resident
  Quickshell configurations. Each may read its own namespace from sessiond.
- **osd** is a transient keyboard-layout overlay. It owns its surface and IPC
  singleton; it reads `config.ui` once per server start.
- **`theosctl`** is a client for the same public D-Bus API that applications
  use. It is not a private control channel.

There is no global settings application. Session-wide colour tokens live in the
`config.ui` namespace; component-specific settings live in each component’s
namespace or local file. See
[`docs/design/config-contracts.md`](design/config-contracts.md) for the
ownership table and per-component key mappings.

## 2. Repository map

| Path | What lives there |
| --- | --- |
| `osd/` | Rust OSD crate, its tests, example config, and README |
| `sessiond/` | Configuration engine, D-Bus service, `theosctl`, schemas, installer |
| `shell/topbar/` | Quickshell top bar, modules, services, and selector config |
| `shell/launcher/` | Resident Quickshell launcher, views, services, and selector config |
| `niri/` | Niri configuration, keybinds, and the layout-switch helper |
| `docs/` | Architecture, contracts, token guide, verification tasks, evidence |
| `scripts/agent/` | Criterion checkers and the verification evidence runner |

## 3. Build, install, and run

Prerequisites and distro packages are in [`README.md`](../README.md) and
[`osd/README.md`](../osd/README.md). The OSD needs Rust 1.89 or newer because
of its D-Bus client.

```sh
# Build the Rust binaries
make build
make build-sessiond

# Install the OSD, wallctl, and wallctl-renderer binaries, sessiond, wallpapers,
# the default wallpaper, OSD example config, schemas, Niri files, and Quickshell
# trees
make install

# Refresh the daemon, theosctl, D-Bus activation, user unit, and schemas only
make install-sessiond
```

`make install` copies the release OSD, wallctl, wallctl-renderer, and sessiond
binaries to `~/.local/bin`, copies their schemas to
`~/.local/share/theos/schemas.d`, copies `osd/config.example.yaml` to
`~/.config/osd/config.yaml` when no file exists, installs the bundled wallpapers
under `~/.local/share/theOS/wallpapers`, seeds the first-run wallpaper through
sessiond, and symlinks the repository’s `niri/`, `shell/topbar/`, and
`shell/launcher/` trees into `~/.config/`. The checkout remains the source of
truth for those trees. Re-running the install is idempotent; `FORCE=1` backs up
and replaces conflicting files and resets the default wallpaper.

The wallpaper seed restarts `theos-sessiond` and sets
`config.wallpaper.source` only when no existing sessiond source or
`~/.config/wallctl/config.yaml` is present. `make install-sessiond` remains
available for refreshing `theos-sessiond`, `theosctl`, the D-Bus activation
file, the systemd user unit, and the component schemas without reinstalling
everything else. The service files pass `--system-schema-dir` so schemas are
available without root.

Start or restart the daemon:

```sh
systemctl --user daemon-reload
systemctl --user restart theos-sessiond
systemctl --user status theos-sessiond
theosctl status
```

The Niri startup file launches the shells:

```text
spawn-at-startup "qs" "-n" "-d" "-c" "topbar"
spawn-at-startup "qs" "-n" "-d" "-c" "launcher"
```

During development you can run a shell directly from the checkout:

```sh
qs --path shell/topbar/shell.qml
qs --path shell/launcher/shell.qml
```

Use `qs ipc` against the matching target to inspect or drive a running shell:

```sh
qs ipc -c topbar call topbar status
qs ipc -c topbar call topbar moduleStyle clock
qs ipc -c launcher call launcher status
qs ipc -c launcher call launcher toggle
```

## 4. Configuration layers and lifecycle

Sessiond merges three layers and validates the result before it becomes
visible:

```text
schema defaults  <  user YAML  <  daemon overrides
```

| Layer | Location | Who writes it |
| --- | --- | --- |
| Defaults | Schema files in `sessiond/schemas/` | Repository / installed system schemas |
| User | `$XDG_CONFIG_HOME/theos/config.yaml` (normally `~/.config/theos/config.yaml`) | The user or their dotfiles; the daemon never writes it |
| Overrides | `$XDG_STATE_HOME/theos/overrides.json` (normally `~/.local/state/theos/overrides.json`) | `theosctl set/reset` through the daemon |

Key properties:

- Every effective value is schema-validated. Unknown keys, wrong types, and
  out-of-range values are rejected before commit.
- Each mutation produces a global revision and a per-namespace revision.
  `--wait-durable` waits for the atomic write; `theosctl config flush` forces
  one. A no-op mutation creates no revision.
- `ConfigChanged` is broadcast before persistence completes. Persistence has a
  separate `Persisted` signal. Do not treat “applied” as “durable”.
- Invalid reloads leave the active configuration untouched and emit
  `ConfigReloadFailed`.
- The daemon watches the user config directory and reloads valid edits. The
  service can also be activated on demand by the first D-Bus request.

The complete method, signal, and error surface is in
[`docs/design/ipc-and-feedback-contracts.md`](design/ipc-and-feedback-contracts.md)
and [`sessiond/docs/dbus-daemon-guide.md`](../sessiond/docs/dbus-daemon-guide.md).

## 5. `theosctl` quick reference

```sh
theosctl get config.ui.accent                 # effective value
theosctl get config.ui.accent --json          # value + producing revision
theosctl set config.ui.accent string:#55ff55 --wait-durable
theosctl reset config.ui.accent --wait-durable
theosctl watch config.ui --json               # live ConfigChanged stream
theosctl status --json                        # daemon and namespace status
theosctl schema show config.ui                # active schema
theosctl config reload                        # reread user YAML and schemas
theosctl config flush                         # force persistence now
```

Use explicit `string:`, `int:`, `float:`, `bool:`, or `json:` prefixes in
scripts. Bare text works interactively but can be ambiguous when it looks like a
number. Paths are dotted lowercase snake_case.

Direct D-Bus is available when the CLI does not expose an operation
(`SetMany`, `Register`, `Unregister`, or an unfiltered snapshot):

```sh
busctl --user --json=short call org.theos.Session1 \
  /org/theos/Session1/Manager org.theos.Session1.Manager \
  GetSnapshot as 0

busctl --user --json=short call org.theos.Session1 \
  /org/theos/Session1/Manager org.theos.Session1.Manager \
  GetSnapshot as 1 config.ui
```

## 6. How components consume configuration

### Quickshell launcher and top bar

Both use the same bridge shape in `sessiond` mode:

```text
configuration.source in component config.yaml
  -> manual:   parse the local YAML only; no sessiond transport
  -> sessiond: SessionConfig.qml
       -> start `theosctl watch <namespace> --json`
       -> install the match rule before the first snapshot
       -> `busctl ... GetSnapshot` for the initial state
       -> buffer early events, validate revision chains
       -> on gap/restart/disconnect, resynchronize with a fresh snapshot
```

Files to read:

- `shell/topbar/services/Config.qml` and `SessionConfig.qml`
- `shell/launcher/services/Config.qml` and `SessionConfig.qml`

Important behavior:

- In `sessiond` mode, local YAML values are never used as fallback data. A
  transport failure leaves the component on built-in defaults (or its last
  known-good canonical state), with a status string visible through
  `qs ipc ... status`.
- The selector file is watched, so switching `manual`/`sessiond` takes effect
  without restarting Quickshell.
- Module-level topbar options remain owned by the modules and are passed
  through `Config.optionsFor(name)`.
- The top bar and launcher each bridge `config.ui` separately from their own
  namespace and consume only the tokens they document.

### OSD

`osd` is different because it is transient:

```text
osd invocation
  -> connect to $XDG_RUNTIME_DIR/osd/osd.sock
     -> already a server: send the update and exit (no D-Bus read)
     -> otherwise become the server:
          -> one bounded GetSnapshot(["config.ui"]) call (500 ms)
          -> read the local YAML once
          -> resolve colours: local override > config.ui token > default
          -> render, fade, exit
```

The implementation is in `osd/src/main.rs`, `osd/src/sessiond.rs`, and
`osd/src/config.rs`. A visible overlay is not repainted by `theosctl set`; the
next notification starts a new server read. The OSD never registers a D-Bus
service and never polls.

## 7. Workflow: add or change a configuration key

1. **Choose the owner.** Component-specific settings belong in the component’s
   namespace (`config.quickshell_topbar`, `config.launcher`) or its local YAML.
   Cross-component appearance tokens belong in `config.ui`.
2. **Update the schema.** Add the key, type, default, range/length/items, and
   `writable` flag in the appropriate `sessiond/schemas/*.json`. Keep defaults
   consistent with the component’s QML or Rust fallback so an unset value has
   one meaning.
3. **Install and reload.** Reinstall the schema (`make install-sessiond`) or
   copy it into the active schema directory, then run `theosctl config reload`.
   Verify with `theosctl schema show <namespace>`.
4. **Map it in the consumer.**
   - QML: add the canonical key to `SessionConfig.localPath` and read it in
     `Config.qml` or the owning module.
   - Rust: read it from the snapshot or follow it through `SessionSync`.
   - OSD: add a token to `UiTokens` only if it is genuinely session-wide; keep
     non-colour settings in the local YAML.
5. **Update the contracts and example config.** The key must appear in
   `docs/design/config-contracts.md`, the token table in
   [`docs/ui-tokens.md`](ui-tokens.md) when relevant, and the shipped example
   file.
6. **Add tests and a criterion check.** Unit-test defaults, validation, and
   precedence; add a runtime or integration check when the visible behavior
   matters. Record it in a task under `docs/verification/tasks/` and run the
   gate (section 9).

### Adding a new `config.ui` token

`config.ui` is deliberately small. Adding a token means adding a schema key,
teaching each willing consumer how to map it, and documenting the effect in
[`docs/ui-tokens.md`](ui-tokens.md). A token that no component reads should not
be added just to mirror another component’s settings.

## 8. Workflow: use sessiond from a new client

Pick the transport based on lifetime:

| Client lifetime | Recommended path | Why |
| --- | --- | --- |
| Long-lived UI or service | `SessionSync` (Rust) or the QML bridge pattern | Match rules before snapshot, ordered revisions, automatic recovery |
| Short-lived command or overlay | One `GetSnapshot` with a short timeout | No watcher or subscription left behind |
| One-off scripting | `theosctl get/watch` or direct D-Bus | No library dependency |

Rules that apply to every client:

- Install the signal match rule **before** taking the initial snapshot. Do not
  rely on retained history; there is none.
- Treat the daemon as the only source of effective values. Do not parse the
  user YAML, schema files, or overrides from a client.
- Validate `from_revision → to_revision` chains per namespace. On a gap, a new
  instance ID, or a reconnect, take a fresh snapshot instead of guessing.
- Bound queue sizes, timeouts, and retries. The shipped bridges use 64 buffered
  events, a 1 s retry delay, three recovery attempts, and a 5 s transport
  timeout.
- Never poll. Subscribe, or read once when the process starts.
- Treat unknown errors, origins, and added fields as forward-compatible.
- Use `expected_revision` for conditional writes and `wait_durable` only when
  disk confirmation is required.

Registry note: a program that owns a well-known D-Bus name can register its own
namespace with `Register`. `theosctl` does not expose registration because the
daemon verifies the caller’s bus identity. Shipped component schemas are loaded
from the configured schema directories instead.

## 9. Testing and verification

Fast checks while developing:

```sh
make test                                  # OSD tests + config syntax
cargo test --offline --manifest-path osd/Cargo.toml
cargo test --offline --manifest-path sessiond/Cargo.toml
```

Criterion-level verification is required for behavior changes. The repository
policy is in [`AGENTS.md`](../AGENTS.md); the task schema is in
[`docs/verification/tasks/TASK_SCHEMA.md`](verification/tasks/TASK_SCHEMA.md).

```sh
# Run every criterion, record evidence, and derive the status
make verify-task TASK_ID=<task-id>

# Or invoke the gate directly
sh scripts/agent/verify.sh task <task-id>

# Report the recorded status without rerunning checks
make verify-status TASK_ID=<task-id>
```

Evidence is written under `docs/evidence/<task-id>/`. A criterion is only
satisfied when its own command ran, exited successfully, produced the expected
output, and left usable artifacts. Generic `make verify` profiles do not
replace a task-specific runtime check.

For UI work, exercise the real session (Wayland, Niri, D-Bus, Quickshell), not a
mock. Useful diagnostics:

```sh
journalctl --user -u theos-sessiond -n 100 --no-pager
theosctl status --json
theosctl watch config.ui --json
qs ipc -c topbar call topbar config
qs -vv --path shell/topbar/shell.qml
OSD_DEBUG=1 ~/.local/bin/osd keyboard-layout US "English (United States)"
```

## 10. Where to read next

- [`docs/architecture.md`](architecture.md) — data flow, ownership, install
  layout, failure policy, known limitations
- [`docs/ui-tokens.md`](ui-tokens.md) — changing `config.ui` and what each
  component does with it
- [`docs/design/config-contracts.md`](design/config-contracts.md) — canonical
  keys, manual paths, defaults, and constraints
- [`docs/design/ipc-and-feedback-contracts.md`](design/ipc-and-feedback-contracts.md)
  — D-Bus, Quickshell IPC, OSD socket, and synchronization bounds
- [`sessiond/README.md`](../sessiond/README.md) — daemon capabilities and limits
- [`sessiond/docs/dbus-daemon-guide.md`](../sessiond/docs/dbus-daemon-guide.md)
  — D-Bus methods, signals, integration examples, and smoke checks
- [`sessiond/docs/cli.md`](../sessiond/docs/cli.md) — complete `theosctl` manual
- [`osd/README.md`](../osd/README.md) — OSD configuration, lifecycle, security,
  and measured performance
