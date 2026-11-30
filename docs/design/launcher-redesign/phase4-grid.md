# Launcher visual redesign — Phase 4 application grid

## Design

`AppDelegate.qml` is the one tile used by the primary, favorites, and recent
grids, so it was redesigned in place rather than duplicated. Each tile has:

- a large `Image` at `Config.iconSize` (default raised from 44 to 52), centred
  horizontally and placed 9px from the tile top;
- a single-line name anchored 8px below the icon, centred with
  `Text.AlignHCenter`, constrained to the tile width, and using
  `Text.ElideRight` / `Text.NoWrap` so long names cannot overflow the cell;
- a neutral low-opacity rounded surface with padding-derived spacing;
- a hover surface that is slightly lifted and neutrally outlined;
- a selected state using a 0.14-opacity accent wash and a one-pixel accent
  border, with radius derived from the popup corner radius;
- a small 24×2 accent underline for keyboard navigation, so keyboard focus is
  distinguishable from pointer hover without a large bright highlight.

`Controller.selectionSource` records whether the shared selection came from a
key or a click. Keyboard paths keep the default `keyboard` source; the tile's
`MouseArea` passes `pointer` explicitly. No separate selection store was added.

In Phase 4 the metrics were derived; Phase 5 keeps those values as defaults and
makes spacing, cell dimensions, rows, and the viewport cap configurable. The
original defaults remain:

| Metric | Original derivation | Default |
|---|---|---|
| Tile spacing | `round(panel-padding / 4)`, clamped 4–10 | 5px |
| Tile radius | `round(corner-radius * 0.6)`, clamped 8–14 | 12px |
| Cell height | `icon-size + 52` | 104px |

At the default 760×540 panel this still yields three rows and 15 visible
entries, so the larger icon does not unnecessarily reduce catalog density. The
Phase 5 `docs/design/launcher-redesign/phase5-layout.md` describes the
configurable follow-up.

## Lazy/async architecture

The fixed `Repeater` viewport, window offset, and asynchronous `Image` pipeline
are unchanged. The 60-entry check records 15 delegates and 15 icon loads on
first activation, and zero additional delegates, icons, catalog scans, or
search runs across five hide/show cycles. A guarded `onHeightChanged` refresh
runs only while the launcher is visible; it corrects the initial two-row
estimate after the first layout pass without rebuilding tiles on hide.

## Verification

`make verify-task TASK_ID=task-20261130-launcher-redesign-phase4` — **VERIFIED
COMPLETE**, 5/5 mandatory criteria with valid evidence:

- `crit-grid-structure` — runtime report: 5 columns, 3 rows, 144×104 cells,
  5px spacing, 12px radius, 52px icons, 15 bounded delegates, accent selection
  background/border, keyboard underline, centered elided single-line names, and
  `iconAsync=true`.
- `crit-grid-lazy` — 60 entries produced 15 delegates and 15 icon loads;
  five hide/show cycles after `resetStats` added no delegates, icons, catalog
  initializations, or searches.
- `crit-grid-schema` — schema, manual YAML, launcher defaults, QML bindings,
  views, IPC surface, and docs agree on the new metrics and preserved async
  architecture.
- `crit-grid-visual` — native Niri PNGs plus pixel analysis: 390 accent pixels
  in the grid area, bbox `472..605 × 224..317` (134px, one 144px cell), with
  zero accent pixels in the hidden capture.
- `crit-regression` — the full 14-criterion launcher task remains passing.

Phase 3 and Phase 2 were re-run after the overlapping source changes and remain
passing. Sessiond tests and all 14 adversarial enforcement self-tests pass.

## Limits

The capturing agent cannot view image pixels directly, so subjective aesthetic
quality was not judged; PNGs and runtime diagnostics are preserved for human
review. Pointer hover is verified through its source binding and runtime style
report rather than an injected pointer event, because the private verification
instance is driven through IPC.
