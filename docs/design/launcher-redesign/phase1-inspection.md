# Launcher visual redesign — Phase 1 inspection

Status: **inspection only; no application source was changed.** This report is
the Phase 1 deliverable for the launcher visual redesign. It records the
current implementation, the reusable theOS design components, the visual
language mismatch between the topbar and the launcher, and the constraints
that any later phase must preserve.

All findings below came from reading the current worktree at HEAD
`814b2e0913bfdf4ee6460c3fb77cee6d54d114b2` and from observing the live Niri
session. Prior evidence and completion claims were treated as untrusted.

## 1. Scope and method

Inspected areas, in the order requested:

| # | Requested area | Primary source |
|---|---|---|
| 1 | Launcher root and window | `shell/launcher/shell.qml` |
| 2 | Search field | `shell/launcher/components/SearchField.qml` |
| 3 | Application grid and delegates | `shell/launcher/components/LauncherGrid.qml`, `shell/launcher/components/AppDelegate.qml` |
| 4 | Bottom navigation | `shell/launcher/components/BottomBar.qml` |
| 5 | Favorites, Recent, Power views | `shell/launcher/views/FavoritesView.qml`, `shell/launcher/views/RecentView.qml`, `shell/launcher/views/PowerView.qml` |
| 6 | Launcher configuration | `shell/launcher/config.yaml`, `shell/launcher/services/{Config,SessionConfig,Catalog,Controller,Stats}.qml`, `sessiond/schemas/config.launcher.json` |
| 7 | Topbar implementation | `shell/topbar/shell.qml`, `shell/topbar/components/*`, `shell/topbar/modules/*`, `shell/topbar/services/*`, `shell/topbar/config.yaml` |
| 8 | Existing theOS design language | `README.md:528-552`, `docs/architecture.md:272-310`, QML token definitions, `osd/config.example.yaml`, `niri/layout.kdl` |
| 9 | Shared/reusable components | `shell/topbar/components/*`, `shell/topbar/services/Icons.qml`, git history for the removed `IconItem.qml` |

Runtime observation used the live Niri/Quickshell session. Baseline PNGs and IPC
diagnostics are under `docs/design/launcher-redesign/baseline/`; they are also
copied into the Phase 1 evidence artifacts by the verification helper.

## 2. Launcher implementation inventory

### 2.1 Root, window, and lifecycle

`shell/launcher/shell.qml` is the single entry point (144 lines). A `ShellRoot`
owns one `IpcHandler { target: "launcher" }` (lines 24-61) and one persistent
`PanelWindow` (lines 63-81). The window is a full-width, top-anchored,
transparent layer-shell surface (`WlrLayer.Overlay`, namespace `launcher`,
`exclusiveZone: 0`, `implicitHeight: 520`). The visible card is centred inside
it: `Math.min(720, parent.width - 48)` × 460, `topMargin: 28`,
`radius: Config.cornerRadius`, `clip: true` (lines 83-91).

The card contains a rounded backdrop (`Config.backgroundColor` at
`Config.backgroundOpacity`), an optional `MultiEffect` blur `Loader` that is
inactive by default (lines 101-116), and a lazy content `Loader` gated by
`Controller.contentLoaded` (lines 118-124). Focus delivery uses a zero-delay
`Timer` after `Controller.focusRequested` (lines 128-143).

Lifecycle stages are deliberately ordered and must not be rewritten:

- Stage 0: core + IPC target + one window at startup; `LAUNCHER_CORE_READY`
  logged once (`shell.qml:16-22`).
- Stage 1: `Controller.show/hide/toggle` only change `window.visible`
  (`services/Controller.qml:64-89`, `101-106`).
- Stage 2: first activation creates `LauncherView`, calls
  `Catalog.initialize()`, initializes desktop entries and decodes icons only in
  visible delegates (`components/LauncherView.qml:13-17`).
- Stage 3: `favorites`, `recent`, and `power` `Loader`s instantiate on first
  access and stay resident (`components/LauncherView.qml:49-68`,
  `services/Controller.qml:108-124`).
- Stage 4: `cleanup()` only clears transient query/selection/view state and is
  refused while visible (`services/Controller.qml:48-62`).

### 2.2 Search field

`components/SearchField.qml` (58 lines) is a `FocusScope` with a rounded
surface (`radius: 10`, fill `Qt.rgba(0.08,0.09,0.11,0.82)`, 1px border
`Qt.rgba(0.50,0.78,1.0,0.35)`, lines 11-17), a `TextInput` with 14px margins,
`font.pixelSize: Config.fontSize + 3`, and a placeholder `Text` at lines 49-56.
Real key events are converted by `Controller.keyFromQt()` and routed through
`Controller.handleKey()`, the same path used by IPC (`shell.qml:41-42`). This
single control path must be retained.

### 2.3 Application grid and delegates

`components/LauncherGrid.qml` (108 lines) intentionally does **not** use
`GridView`. It maintains a fixed-capacity viewport of delegates for the
process lifetime and advances a window `offset` for keyboard navigation
(lines 15-49). `capacity()` is derived from `Config.columns`,
`Config.iconSize`, and the available height. A heading is drawn at lines 51-61
("All applications", `Config.accentColor`, bold, `fontSize + 1`); the bounded
`Repeater` occupies a clipped `gridArea` at lines 63-89.

`components/AppDelegate.qml` (88 lines) is the application cell: an
`asynchronous`, cached `Image` resolved through `Quickshell.iconPath()` and
visible only when `Image.Ready` (lines 36-46), a first-letter fallback badge
(lines 56-64), a rounded selection surface with an accent border (lines 18-27),
an elided label, and a `MouseArea` that selects and activates. Icon loads and
delegate creations are counted through `Stats` (lines 46-50, 87).

`services/Catalog.qml` (121 lines) reads `DesktopEntries.applications` only in
`initialize()` (lines 26-42), filters/sorts/slices into `results` and a stable
`ListModel` (lines 44-84), and persists favorites/recent through
`PersistentProperties { reloadableId: "launcher-catalog-state" }` (lines
86-120). The `DesktopEntries` watcher is short-circuited until initialization
(line 116).

### 2.4 Bottom navigation

`components/BottomBar.qml` (54 lines) renders `Config.bottomActions` as a
`Row` of pills: width `label.implicitWidth + 20`, height 28, `radius: 6`,
active fill `Qt.rgba(0.50,0.78,1.0,0.24)`, idle fill
`Qt.rgba(0.20,0.21,0.24,0.65)` (lines 9-44). A right-aligned result counter
uses `Qt.rgba(0.60,0.62,0.66,0.9)` (lines 46-52). It is 40px high in
`components/LauncherView.qml:71-77`. `Controller.setView()` validates against
`Config.views`, marks the view as accessed, and resets selection
(`services/Controller.qml:108-130`); `Tab` cycles views (lines 212-213).

### 2.5 Favorites, Recent, Power

- `views/FavoritesView.qml` (37 lines) and `views/RecentView.qml` (37 lines)
  are structurally identical: accent heading, then a `GridView` with
  `cacheBuffer: 0`, `clip: true`, `cellWidth: width / Config.columns`,
  `cellHeight: Config.iconSize + 56`, using `Catalog.resultModel` and
  `AppDelegate`. Each counts one instantiation through `Stats.noteView()`.
- `views/PowerView.qml` (84 lines) maps action names to validated commands
  (lines 11-33) and renders `Config.powerActions` as 38px rows with
  `radius: 8` and fill `Qt.rgba(0.20,0.21,0.24,0.75)` (lines 47-83). Dry-run
  mode records the command without executing it. `Config.powerEnabled` is
  currently **diagnostic only** — it is reported by `Config.report()` but not
  used to gate the power view. This behavior is preserved unless a later
  phase explicitly changes it and verifies the consequence.

### 2.6 Launcher configuration

`shell/launcher/config.yaml` (30 lines) is the selector and manual source.
`shell/launcher/services/Config.qml` (284 lines) resolves `LAUNCHER_CONFIG` or
`Quickshell.shellDir + "/config.yaml"` (lines 15-27), merges validated values
over `builtinDefaults` (lines 29-54, 56-136), exposes camelCase style
properties (lines 148-161), and watches the selector with `FileView` plus
`yq -o=json` parsers (lines 223-283). Source failures map to
`config-parse-failed`, `invalid-source`, and `manual-parse-failed` with safe
sessiond defaults (`applySelector`, lines 187-221; `status`, lines 138-146).

In sessiond mode, `shell/launcher/services/SessionConfig.qml` (494 lines) mirrors the topbar
bridge: a watcher is started before the initial `busctl GetSnapshot`, events are
buffered and replayed, revision gaps and invalid values are rejected, and
bounded retries produce explicit statuses. The canonical namespace is
`config.launcher`; its 14 writable keys and ranges are defined in
`sessiond/schemas/config.launcher.json` and mapped to local paths at
`services/SessionConfig.qml:45-62`. Sessiond mode never falls back to local
YAML values.

### 2.7 Topbar implementation and visual language

`shell/topbar/shell.qml` owns a full-width `PanelWindow` with a `#202020`
content rectangle (lines 73-102), a 3px hover trigger strip used when hidden
(lines 125-138), and left/center/right `Section` rows with 12px margins
(lines 104-120). Modules are loaded dynamically by `components/Slot.qml`
(lines 4-32), which injects `options` and a shared `style` map.

Topbar tokens (`shell/topbar/services/Config.qml:26-81`) are foreground
`#cccccc`, accent `#d0d0d0`, font `"FiraCode Nerd Font"`, font size 13,
tooltip background `#202020`, tooltip foreground `#cccccc`, tooltip radius 8,
margins 15/4, padding 10/5, slide 10, hover delay 400. `components/StyledText.qml`
is the single text component that applies `Config.font`. `components/Tooltip.qml`
(lines 1-95) is a lazy, animated, input-transparent `PopupWindow` with edge
clamping. `services/Icons.qml` (52 lines) resolves file, glyph, text, and theme
icon candidates but currently has **no consumer**; the historical
`components/IconItem.qml` that used it was deleted in commit `0689265` and can
be recovered from `70623aa`.

### 2.8 Existing design-system gaps

The two shells are not currently one visual language:

| Concern | Topbar | Launcher | Consequence |
|---|---|---|---|
| Font family | `FiraCode Nerd Font` through `StyledText.qml` | no `font.family` anywhere | launcher uses Qt's default font |
| Accent | `#d0d0d0` | `#7fc8ff` | topbar neutral, launcher blue (blue matches Niri focus ring) |
| Surface | solid `#202020` bar, `#202020` tooltips | `#16181c` at 0.94, translucent rgba fills | different perceived material |
| Radius | 3 (workspace tile), 8 (tooltip) | 14 (card), 10 (search/tile), 8 (power row), 6 (pill) | no shared radius scale |
| Spacing | 12 outer, 8 between items | 14 search margins, 18 heading, 8 gaps | close but not identical |
| Motion | 160 ms `OutCubic` hide animation, 300 ms tooltip animation | no animation | launcher is intentionally static for activation budget |
| Icons | `Icons.qml` resolver plus `Quickshell.iconPath` | `Quickshell.iconPath` plus letter badge | duplicate fallback logic |
| Shared tokens | `style:` map with option → style → default precedence | flat appearance/background/content maps | two token vocabularies |

There is no shared QML module directory and no `qmldir`: Quickshell synthesizes
`qs.services` / `qs.components` from directories inside each config root. Any
truly shared component must therefore be installed into **both** config roots
by `Makefile`, or deliberately duplicated. The documentation states there is
no shared icon store or unified theme engine (`README.md:64-67`, `394-401`,
`docs/architecture.md:301-303`).

## 3. Reuse decisions for the redesign

Direct reuse candidates (already implemented, no equivalent in the launcher):

1. **`shell/topbar/components/StyledText.qml`** — use for all launcher text so
   both shells share `Config.font`. Requires the launcher's config to expose a
   `font`/`font-family` value (new key) and the component to be visible to the
   launcher import path.
2. **`shell/topbar/components/Tooltip.qml`** — use for app-tile hover context
   and bottom-bar actions instead of inventing another popup. Its lazy
   `PopupWindow` keeps it off the activation path.
3. **`shell/topbar/services/Icons.qml`** plus the historical **`IconItem.qml`**
   — restore/adapt as a shared icon primitive to unify icon fallback handling.
   This must not regress `Stats.iconLoads`/`iconFailures` or the bounded
   viewport: any new icon item must keep `Image.asynchronous` and only exist
   inside visible delegates.
4. **`shell/topbar/components/Section.qml`** — suitable for the bottom action
   row and power action rows; its `spacing: 8` already matches the launcher.

Adapt rather than replace:

5. **`shell/topbar/components/Slot.qml` style-forwarding contract** — extend
   the launcher's `Config` to accept shared `foreground`/`accent`/`font-size`
   keys without removing the existing canonical `config.launcher` keys. A
   launcher-specific `font-family` addition must be mirrored in
   `sessiond/schemas/config.launcher.json` and `SessionConfig.localPath`.
6. **`shell/topbar/modules/Workspaces.qml`** rounded tile and
   **`WindowName.qml`** icon-plus-badge pattern — visual references for the
   launcher's bottom pills and app delegate; do not duplicate them as new
   topbar modules.

Keep launcher-specific (no equivalent, or sharing would be harmful):

7. **LauncherGrid.qml fixed viewport**, `Controller.qml`, `Catalog.qml`,
   `Stats.qml`, and the lazy `Loader` stages. These are the performance and
   lifecycle contract, not visual styling.
8. **`shell/launcher/services/SessionConfig.qml`** remains separate from the
   topbar bridge despite the duplication: the two shells must stay isolated.
   Deduplicating transport is out of scope for a visual redesign.
9. The optional blur `Loader` stays off the default activation path.

## 4. Constraints for later phases

- Do not rewrite lifecycle, IPC, catalog, or lazy-loading architecture.
- Preserve `core=1`, `windows=1`, hidden `content=0` on a fresh shell, one
  `LAUNCHER_CORE_READY`, bounded delegate/icon counts, no hidden timers, and
  median activation under 100 ms (`scripts/agent/check-launcher.sh`).
- Preserve all 14 canonical config keys and their ranges; any added visual key
  must be supported in manual YAML, the schema, the bridge map, and docs.
- A shared component installed into both config roots must not break the
  topbar's existing IPC/style checks or the launcher install contract.
- Visual changes require runtime and screenshot evidence under
  `docs/evidence/<TASK_ID>/`, not just `make check-config`.

## 5. Baseline evidence and its limits

- `docs/design/launcher-redesign/baseline/hidden.png` — 1366×768 native Niri
  screenshot with the launcher unmapped.
- `docs/design/launcher-redesign/baseline/visible.png` — 1366×768 native Niri
  screenshot with the launcher mapped.
- `docs/design/launcher-redesign/baseline/runtime.log` — `probe`, `status`,
  `config`, `stats`, `catalog`, `niri msg layers`, and show/hide transitions.
- The observed launcher was already resident and had loaded content before
  capture (`content=1`, 36 catalog entries), so these PNGs are a **visual
  baseline**, not evidence of first-activation laziness. Laziness is covered
  by the existing `task-20261129-launcher` criteria.
- The observed instance reported `config=sessiond/sessiond-invalid-config`; the
  rendered values therefore came from built-in defaults. This is recorded
  honestly rather than treated as a canonical themed appearance.
- The capturing agent cannot view image pixels directly. The screenshots are
  preserved as artifacts for human review and are checked programmatically for
  dimensions, PNG validity, and a measurable difference between hidden and
  visible states. No claim about subjective beauty is made from them.

## 6. Phase 1 acceptance criteria mapping

`docs/verification/tasks/task-20261129-launcher-redesign-phase1.yaml` defines:

- `crit-inspection-report` — this report exists and documents every requested
  area (config/doc criterion).
- `crit-reuse-map` — concrete reuse decisions with paths and preservation
  constraints are present (config/doc criterion).
- `crit-source-immutable` — no launcher or topbar source QML changed during
  Phase 1 (runtime/git criterion).
- `crit-visual-baseline` — native screenshots and IPC diagnostics exist,
  are valid PNGs, and show a measurable hidden/visible difference; artifacts
  are copied into the evidence directory (visual criterion).
