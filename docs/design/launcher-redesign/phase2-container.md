# Launcher visual redesign — Phase 2 container

The launcher is now a floating, centred shell popup instead of a conventional
application menu. The resident core, IPC handler, single layer-shell surface,
catalog, lazy `Loader` stages, and keyboard/navigation paths are unchanged.

## Container

- The `PanelWindow` covers the full output but is transparent; a `Region` mask
  restricts both rendering and input to the rounded popup card, so the rest of
  the desktop stays interactive.
- The card is horizontally centred, sized by configuration, and clamped to the
  output. Its top offset, width, height, and corner radius are configurable.
- The card surface uses the configured background colour and opacity, an
  optional GPU blur (still off by default), a subtle border, and rounded
  corners.
- `LauncherView` now places the search field, application content, and bottom
  navigation inside one shared `panel-padding` inset. Two 1px dividers, drawn
  with the configured border colour, separate the three areas.
- Heading margins inside the content area were reduced from 18px to 8px because
  the shared panel padding now provides the outer inset.

## Configuration

All visual properties are resolved through the existing launcher config layers
(manual YAML, built-in defaults, and canonical `config.launcher` sessiond keys).
No visual value is hardcoded in the QML layout.

| Manual YAML | sessiond key | Default | Range |
|---|---|---|---|
| `appearance.background-color` | `background_color` | `#181b22` | string 1–64 |
| `background.opacity` | `background_opacity` | `0.92` | 0.1–1.0 |
| `background.blur` | `blur_enabled` | `false` | bool |
| `appearance.corner-radius` | `corner_radius` | `20` | 0–64 |
| `appearance.border-color` | `border_color` | `#2f3642` | string 1–64 |
| `appearance.border-width` | `border_width` | `1` | 0–8 |
| `appearance.panel-padding` | `panel_padding` | `20` | 8–48 |
| `window.width` | `panel_width` | `760` | 480–1920 |
| `window.height` | `panel_height` | `540` | 360–1080 |
| `window.top-margin` | `panel_top_margin` | `96` | 0–400 |

The six new keys (`border_color`, `border_width`, `panel_padding`,
`panel_width`, `panel_height`, `panel_top_margin`) were added additively to
`sessiond/schemas/config.launcher.json`. The existing 14 keys, validation
ranges, persistence semantics, and revision behaviour are unchanged.

## Verification

`make verify-task TASK_ID=task-20261129-launcher-redesign-phase2` — **VERIFIED
COMPLETE**, 6/6 mandatory criteria with valid evidence:

- `crit-container-geometry` — runtime `layout()` diagnostics: 760x540 card,
  x=303, y=96, radius=20, border, opacity, blur, padding, non-overlapping
  search/content/bottom regions, and two visible dividers.
- `crit-surface-config` — manual YAML hot reload without restart: initial
  700x500/80/2/16/0.88 changed live to 820x560/120/3/24/0.8.
- `crit-sessiond-visual` — real sessiond on a private bus served the new keys
  with `status=sessiond-connected`; the popup used 780x520, top 110, border
  2:#334455, padding 22, opacity 0.9.
- `crit-schema-contract` — manual YAML, launcher defaults, sessiond schema,
  bridge map, and user docs agree on keys, defaults, and ranges.
- `crit-visual` — native Niri screenshots with 44,442 differing pixels;
  artifacts and runtime diagnostics recorded in
  `docs/evidence/task-20261129-launcher-redesign-phase2/criteria/crit-visual/artifacts/`.
- `crit-regression` — the full 14-criterion `task-20261129-launcher` still
  derives `VERIFIED COMPLETE`.

Additional checks: 88 sessiond library tests and all sessiond integration test
suites pass; all 14 adversarial enforcement self-tests pass.

Pixel-level review of the captured screenshot confirms the panel occupies
screen x=303..1062 and y=132..671 (the 36px difference from the reported y=96
is the topbar layer offset), and that the extreme corner
(303,132) is unchanged from the hidden screenshot while the adjacent interior
is panel-coloured — the rounded mask is effective.

## Limits

The capturing agent cannot view image pixels directly, so subjective aesthetics
were not judged. The PNG artifacts are preserved for human review. The launcher
accent colour remains the existing configurable blue rather than being forced
to the topbar's neutral accent; Phase 2 was scoped to the container.
