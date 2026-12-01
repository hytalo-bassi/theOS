# theOS IPC and feedback contracts

**Status:** Phase 0 specification. This document records the current contracts and their observable status surfaces. It does not change D-Bus methods, Quickshell handlers, socket framing, retry policy, or feedback lifetime.

## 1. Scope and principles

- Each component owns its transport. There is no universal message bus wrapper and no new daemon in this specification.
- `sessiond` is optional. Launcher and topbar have manual modes that never start a sessiond bridge; Niri does not use sessiond. `osd` reads `config.ui` once per server start and uses its local YAML/defaults when sessiond is unavailable.
- A **persistent** value survives the current process lifetime: user configuration, schema defaults, and daemon-managed overrides.
- A **transient** value exists only while its owning process is alive: launcher view/selection state, topbar reveal state, Niri mirrors, and OSD content.
- **stale** is a reserved state name for data retained past its verified lifetime. It is not currently rendered as a distinct visual state. Reporting staleness is Phase 1 work, not a Phase 0 behavior change.
- Failures remain observable through a status string, stderr, or exit code. No bridge silently converts a transport failure into a valid configuration value.

## 2. Transport inventory

| Component | Transport | Endpoint / command | Lifetime | Canonical owner |
| --- | --- | --- | --- | --- |
| `theos-sessiond` | Session D-Bus | `org.theos.Session1` at `/org/theos/Session1/Manager` | On-demand daemon | Effective canonical configuration |
| Launcher bridge | `theosctl watch` + `busctl` subprocesses | `config.launcher` namespace | Only in sessiond mode | `sessiond` |
| Topbar bridge | `theosctl watch` + `busctl` subprocesses | `config.quickshell_topbar` namespace | Only in sessiond mode | `sessiond` |
| Launcher control | Quickshell IPC | `qs ipc call launcher <function> [args]` | Resident with shell | Launcher `Controller` |
| Topbar control | Quickshell IPC | `qs ipc call topbar <function> [args]` | Resident with shell | Topbar `shell.qml` / `Config` |
| Niri state | Niri IPC JSON stream | `niri msg --json event-stream` | Resident with topbar | Niri |
| Niri actions | Niri IPC commands | `niri msg action …` | One-shot | Niri |
| OSD UI tokens | Session D-Bus, client only | `org.theos.Session1` `GetSnapshot(["config.ui"])` | One bounded call per OSD server start | `sessiond` |
| OSD updates | Unix stream socket | `$XDG_RUNTIME_DIR/osd/osd.sock` | Server exits after fade | `osd` process |

## 3. sessiond D-Bus contract

### 3.1 Service identity

- Bus: session bus (`DBUS_SESSION_BUS_ADDRESS`).
- Service name: `org.theos.Session1`.
- Object path: `/org/theos/Session1/Manager`.
- Interfaces: `org.theos.Session1.Manager`, `org.theos.Session1.Config`, `org.theos.Session1.Registry`.
- Native D-Bus types are used on the wire; there is no JSON payload protocol.

### 3.2 Methods

| Interface | Method | Signature | Purpose |
| --- | --- | --- | --- |
| `org.theos.Session1.Manager` | `GetSnapshot` | `(as) → (s,t,a{st},a{sv})` | Instance ID, revision, namespace revisions, and data. Empty `as` means all namespaces. |
| `org.theos.Session1.Manager` | `Get` | `(s) → (t,v)` | One effective value plus the revision that produced it. |
| `org.theos.Session1.Manager` | `GetSchema` | `(s) → a{sv}` | Active schema for a namespace. |
| `org.theos.Session1.Manager` | `GetLayers` | `(s) → a{sv}` | Default, user, and override layers for one path. |
| `org.theos.Session1.Config` | `Set` | `(s,v,a{sv}) → (t,b)` | Validate and apply one value. |
| `org.theos.Session1.Config` | `SetMany` | `(a{sv},a{sv}) → (t,b)` | Validate and apply several values atomically. |
| `org.theos.Session1.Config` | `Reset` | `(s,a{sv}) → (t,b)` | Remove the daemon override for one path. |
| `org.theos.Session1.Config` | `Reload` | `() → ()` | Reread user YAML and shipped schemas. |
| `org.theos.Session1.Config` | `Flush` | `() → t` | Request immediate persistence and return the durable revision. |
| `org.theos.Session1.Registry` | `Register` | `(s,s,a{sv}) → t` | Register a schema from the program owning the matching bus name. |
| `org.theos.Session1.Registry` | `Unregister` | `(s) → ()` | Change namespace presence without deleting values. |

Mutation options are an `a{sv}` map with `expected_revision` (`t`) and `wait_durable` (`b`, default `false`). Unknown options are rejected. `SetMany` commits all values or none; no-op mutations create no revision.

### 3.3 Signals

| Interface | Signal | Signature / arguments |
| --- | --- | --- |
| `org.theos.Session1.Config` | `ConfigChanged` | `ConfigChanged(s,s,t,t,s,a{sv},as)`: namespace, instance ID, from-revision, to-revision, origin, changed paths, removed paths |
| `org.theos.Session1.Config` | `Persisted` | `Persisted(s,t)`: instance ID and durable revision |
| `org.theos.Session1.Config` | `ConfigReloaded` | `ConfigReloaded(t,as,as)`: revision, affected namespaces, shadowed paths |
| `org.theos.Session1.Config` | `ConfigReloadFailed` | `ConfigReloadFailed(s,s)`: stable code and message |

Origins are `set`, `reset`, `reload`, `schema`, or `system`; clients ignore unknown origins. There is no `Subscribe` method and no retained signal history. A subscriber installs a match rule such as:

```text
type='signal',interface='org.theos.Session1.Config',member='ConfigChanged',arg0='config.launcher'
```

`arg0namespace` prefix matching is also valid.

### 3.4 Synchronization and revision contract

1. Install match rules before requesting a snapshot.
2. Buffer early `ConfigChanged` events, up to 64.
3. Call `GetSnapshot` for the namespaces of interest.
4. Discard buffered events at or below the snapshot revision or from a different instance.
5. Apply remaining events in order only when `from_revision` matches the local namespace revision.
6. On mismatch, changed instance ID, malformed event, bus reconnection, or quota disconnect, resynchronize from a fresh snapshot.

`from_revision` is the target namespace's previous last-changed revision; `to_revision` is the global commit revision. Unrelated namespace commits do not create gaps for a subscriber. The daemon instance ID changes on restart; clients must not assume revision continuity across daemon lifetimes.

### 3.5 Errors and failure policy

Errors use `org.theos.Session1.Error.<Code>`. Implemented codes include `INVALID_CONFIG`, `SCHEMA_VALIDATION_FAILED`, `UNKNOWN_KEY`, `READ_ONLY_KEY`, `INVALID_VALUE`, `REVISION_CONFLICT`, `PERSISTENCE_FAILED`, `RELOAD_FAILED`, `RATE_LIMITED`, `UNSUPPORTED_PROTOCOL`, and `NAMESPACE_CONFLICT`. Future codes must be treated as operation failures, not ignored.

Configuration layering is `defaults < user < overrides`. The daemon never writes the user YAML. An invalid reload emits `ConfigReloadFailed` and leaves active configuration unchanged. Applied changes are broadcast before persistence completes; durability is reported separately.

## 4. Quickshell sessiond bridge contract

Launcher and topbar use separate, independent QML configurations. Each starts `theosctl watch <namespace> --json` before `busctl --user --json=short call … GetSnapshot …` so a match rule exists before the first snapshot. Quickshell 0.3.2 has no generic QML D-Bus client module here, so these subprocess transports are intentional.

```text
theosctl watch config.launcher --json
theosctl watch config.quickshell_topbar --json
busctl --user --json=short call org.theos.Session1 /org/theos/Session1/Manager \
  org.theos.Session1.Manager GetSnapshot as 1 <namespace>
```

Bounds are mirrored in both bridges: 64 buffered events, three consecutive recovery attempts, 1 s retry delay, and a 5 s transport timeout. Statuses exposed by `Config.status` / bridge status include:

- Lifecycle: `sessiond-initializing`, `sessiond-synchronizing`, `sessiond-connected`, `sessiond-disconnected`, `sessiond-unavailable`.
- Connection failures: `sessiond-activation-failed`, `sessiond-initial-connection-failed`, `sessiond-retry-limit`.
- Revision/instance failures: `sessiond-restarted`, `revision-gap` (reported as `sessiond-revision-gap` in the bridge status), `sessiond-config-update-failed`, `sessiond-invalid-config`.
- Recovery: `sessiond-reconnecting`.

On failure, the component uses built-in defaults; it never promotes manual YAML values in sessiond mode. A changed instance ID is an explicit restart condition, not a reason to trust retained values. A `revision-gap` likewise triggers resynchronization rather than guessing missing changes.

## 5. Launcher control contract

The launcher IPC target is declared as:

```text
IpcHandler { target: "launcher" }
```

The effective handler identity is `target: launcher`; the quoted QML form above is the source spelling. Invocation form: `qs ipc call launcher <function> [args]`.

| Group | Functions | Return / effect |
| --- | --- | --- |
| Visibility | `show()`, `hide()`, `toggle()`, `visible()` | Resident window is shown or unmapped; no core recreation. |
| State | `status()`, `stats()`, `config()`, `layout()` | Diagnostics for lifecycle, counters, source/status, geometry, and style. |
| Content | `search()`, `grid()`, `pageState()`, `bottom()`, `power()`, `catalog()` | Read-only reports of current content state. |
| Navigation | `key(value)`, `wheel(dx,dy,horizontal)`, `query(value)`, `view(name)`, `select(index)`, `pagePrev()`, `pageNext()`, `activate()` | All call the same `Controller` writers used by keys and pointer events. |
| Local state | `favorite()` | Toggles the selected result in launcher-owned favorites; it never writes to sessiond. |
| Lifecycle utilities | `blur()`, `cleanup()`, `resetStats()` | Focus blur, transient-state cleanup, counter reset. |
| Verification-only | `hover(index)`, `setDryRun(value)`, `setAnimationDuration(value)`, `freezeCatalogWatch()`, `unfreezeCatalogWatch()`, `viewInstances()`, `probe()` | Explicitly documented as test hooks; they do not add production input paths. |

`status()` reports `visible`, `rendered`, `transition`, `view`, `query`, `searchFocused`, `selected`, `selectedId`, `page`, `pageCount`, `pageStart`, `capacity`, `results`, `content`, and `config=<source>/<status>`. Launcher UI state is intentionally local to `Controller`, `Catalog`, and singletons; it is not published to sessiond.

## 6. Topbar control contract

The topbar IPC target is declared as:

```text
IpcHandler { target: "topbar" }
```

| Function | Signature | Effect |
| --- | --- | --- |
| `setForce` | `(bool) → void` | Force the bar to remain visible. |
| `toggleForce` | `() → void` | Toggle the force flag. |
| `status` | `() → string` | Reports `force`, `fullscreen`, `hidden`, and `config=<source>/<status>`. |
| `moduleStyle` | `(string) → string` | Reports resolved style values for one module. |
| `moduleReport` | `(string) → string` | Reports module-owned state; `wifi` reports `showSsid`, connection, signal, SSID, and tooltip text. |

`forceTopbarInScreen` is transient process state. It is not written back to sessiond or the manual config. The reveal strip is a separate layer-shell window shown only while the bar is hidden.

## 7. Niri IPC contract

The topbar consumes Niri's JSON event stream with `niri msg --json event-stream` and reads output geometry with `niri msg --json outputs`. Events update a local mirror of workspaces, windows, focused window/title/app id, and derived fullscreen state. Focus actions use `niri msg action focus-workspace <ref>`.

Current behavior: a parse error is logged and skipped; event-stream exit logs a warning and is not automatically retried. That means the mirror is potentially **stale** after an exit, but it is not labeled as such. Explicit stale signaling and bounded reconnect are Phase 1 candidates, not Phase 0 changes.

Wi-Fi is a separate exception: the module runs `nmcli` on a configurable interval. A process failure or empty parse currently presents the disconnected glyph and tooltip, so transport failure and real disconnection are not yet distinguishable.

## 8. OSD socket contract

`osd` owns its Unix socket. It also makes one client-side D-Bus read of `config.ui` when it becomes the server, bounded to 500 ms; it has no D-Bus service, no watcher, and no Quickshell bridge.

Producer form:

```sh
osd [--config PATH] keyboard-layout <ACRONYM> <FULL_NAME>
```

- First invocation becomes the server at `$XDG_RUNTIME_DIR/osd/osd.sock`; later invocations send one update and exit immediately.
- The socket directory is `0700`, the socket is `0600`, and a sibling `osd.lock` serializes binding/stale cleanup with `flock(2)`.
- Stale sockets are removed only after a connection attempt proves no server is alive; a running socket is never unlinked by a peer.
- Peer credentials are checked with `SO_PEERCRED`; only the current user's UID is accepted.
- Frame magic is `OSD1`, version is `1`, kind is `1` (keyboard layout), and the 10-byte header carries little-endian acronym and full-name lengths. The total message is bounded at 1024 bytes; fields must be non-empty UTF-8 and pass content validation.
- The server writes a one-byte `ACK_OK` acknowledgement. A client that does not receive it reports `Unconfirmed`; it may retry once because updates are idempotent, but it must not unlink a live socket.
- The server coalesces queued updates and normally applies the last one. Its input region is empty and keyboard interactivity is `None`.
- Lifecycle phases are `Waiting`, `Visible`, `Hiding`, and `Done`; one `timerfd` drives animation and visibility expiry. Invalid config fields warn on stderr and fall back to field defaults; unreadable custom icons fall back to the built-in keyboard glyph.
- Colour precedence is local `colors.*` (when distinct from the built-in default), then the `config.ui` token, then the default. `accent`, `foreground`, `muted`, `background`, and `border` map to `primary`, `foreground`, `secondary`, `background`, and `border`. A local `ui:` block is ignored; session-wide tokens have one source.
- A visible overlay is not repainted by a token change. `osd` is transient, so the next notification starts a server that reads the current tokens. A daemon timeout or unset namespace leaves the local/default colour layer in place and warns on stderr.

OSD content is transient: it is supplied by the caller, replaced by later updates, and expires after the configured visible duration. No retained OSD mirror is published and no value is made persistent by this contract.

## 9. Feedback and failure-isolation rules

1. **Config failures are status-visible.** Launcher and topbar report configuration source/status through Quickshell IPC; sessiond reload failures are D-Bus signals.
2. **Transport failures do not fabricate values.** sessiond mode uses built-in defaults on bridge failure; manual mode uses local YAML only.
3. **Visual state and transport state are distinct.** A disconnected glyph can mean an actual off state or an unconfirmed query until Phase 1 separates them.
4. **Reserved states remain reserved.** `stale`, `loading`, `pressed`, `warning`, and `success` are vocabulary in `states.json`; this phase does not implement new visual treatments.
5. **Failure domains stay small.** A missing topbar module warns, an OSD icon failure uses the built-in glyph, and a launcher icon failure uses a text fallback. One component's failure must not stop another component.
6. **No central UI state.** Keyboard focus, selection, page state, tooltips, reveal state, and OSD animation phase remain in their owning process.

## 10. Phase 1 review points

- Separate OSD/Niri transport failure from normal `unavailable` presentation.
- Decide whether to add bounded Niri event-stream reconnect and stale markers.
- Align launcher enum validation across manual and canonical modes without changing key names.
- Keep the optional-sessiond and OSD ownership wording aligned with the bounded `config.ui` client read.
- Decide whether any feedback state needs a visual token; do not add tokens merely for symmetry.
