# Launcher visual redesign — Phase 5 configurable grid layout

## Configuration

Phase 5 keeps the Phase 4 visual design and adds additive keys to both the
manual YAML and the canonical `config.launcher` schema.

| Manual key | Canonical key | Default | Range / meaning |
|---|---|---|---|
| `content.rows` | `rows` | `3` | 1–8 requested visible rows |
| `content.columns` | `columns` | `5` | 2–12 requested columns |
| `appearance.icon-size` | `icon_size` | `52` | 16–128 px |
| `appearance.grid-spacing` | `grid_spacing` | `5` | 0–32 px base gap |
| `appearance.horizontal-spacing` | `horizontal_spacing` | `0` | 0–32 px; `0` inherits base |
| `appearance.vertical-spacing` | `vertical_spacing` | `0` | 0–32 px; `0` inherits base |
| `appearance.cell-width` | `cell_width` | `0` | 0–512 px cap; `0` derives |
| `appearance.cell-height` | `cell_height` | `0` | 0–512 px cap; `0` derives |
| `content.max-visible` | `max_visible` | `0` | 0–500; `0` means `rows * columns` |
| `window.auto-height` | `auto_height` | `true` | derive height from row changes |

Existing `window.height` remains the base height for the default three-row
grid. With auto height enabled, the launcher computes:

```text
panelHeight = clamp(window.height + (rows - 3) * effectiveCellHeight, 360, 1080)
```

The layer-shell card then clamps that result to the output using the configured
top margin and padding. Explicit `window.height` values keep their previous
meaning when `auto-height` is disabled.

## Derived layout

`Config.qml` resolves the effective values once and the grid consumes them:

```text
horizontalSpacing = horizontal-spacing || grid-spacing
verticalSpacing   = vertical-spacing || grid-spacing
minimumCellHeight = icon-size + 2 * verticalSpacing + 34
effectiveCellHeight = max(icon-size + 52, minimumCellHeight, cell-height || 0)

minimumCellWidth = max(72, icon-size + 2 * horizontalSpacing + 16)
effectiveColumns = min(columns,
    floor((panelWidth - 2 * panelPadding) / minimumCellWidth))

availableCellWidth = gridArea.width / effectiveColumns
effectiveCellWidth = min(availableCellWidth, cell-width || availableCellWidth)

effectiveMaxVisible = min(max-visible || rows * columns, rows * columns)
```

`LauncherGrid.qml` additionally uses the measured grid height to reduce the
rendered row count when the screen clamps the popup. Its viewport capacity is
`min(effectiveMaxVisible, effectiveColumns * renderedRows)`. Delegates are
centred as a group when a cell-width cap leaves spare horizontal room, and
`gridReport()` exposes the measured grid width and right edge of the last tile
so overflow is observable.

## Invariants preserved

- One persistent `PanelWindow`; panel geometry changes do not recreate it.
- One fixed `Repeater` viewport with an offset; no delegate per catalog entry.
- All icon decoding stays in the visible `Image` with `asynchronous: true`.
- Search, keyboard navigation, automatic focus, Enter-to-launch, IPC methods,
  and sessiond/manual mode selection are unchanged.
- Out-of-range values fall back to documented defaults rather than producing
  invalid or overlapping geometry.

## Verification

`make verify-task TASK_ID=task-20261130-launcher-redesign-phase5` — **VERIFIED
COMPLETE**, 7/7 mandatory criteria with valid evidence:

- `crit-config-contract` — canonical schema, manual config, QML defaults,
  validation ranges, sessiond bridge mappings, diagnostics, and docs agree.
- `crit-row-layout` — three rows produced a 760×540 card; four rows produced a
  760×644 card with 20 bounded tiles and intact search/content/nav ordering.
- `crit-grid-metrics` — a custom configuration rendered four columns, 56px
  icons, 118×110 capped cells, 9/4px axis spacing, an 8-entry cap, and a
  centred grid with `lastTileRight=596` inside `gridWidth=720`.
- `crit-bounds` — invalid values fell back to defaults; eight rows under a 320px
  top margin clamped to a 428px card with two rendered rows; disabling
  auto-height preserved an explicit 540px card.
- `crit-lazy` — 60 entries produced an 18-tile viewport and 18 icon loads; five
  hide/show cycles added no delegates, icons, catalog initializations, or
  searches.
- `crit-visual` — native Niri PNGs and pixel analysis found 390 accent pixels
  confined to one 144px cell, with zero accent pixels in the hidden capture.
- `crit-regression` — Phase 4 and the full 14-criterion launcher task derive
  VERIFIED COMPLETE.

Phase 3 and Phase 2 were re-run after overlapping source changes and remain
passing. Sessiond tests and all 14 adversarial enforcement self-tests pass.
Screenshots and runtime logs are in
`docs/evidence/task-20261130-launcher-redesign-phase5/criteria/crit-visual/artifacts/`.

## Limits

The capturing agent cannot directly view image pixels, so subjective aesthetics
were not judged. Visual verification relies on native screenshots plus
programmatic colour, geometry, and ordering checks. Pointer hover remains
verified through its rendered style report rather than an injected pointer
event.
