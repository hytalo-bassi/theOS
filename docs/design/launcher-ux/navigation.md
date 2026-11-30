# Launcher UX refinement — spatial navigation

## Diagnosis

The previous implementation had two conflicting ideas of position:

1. `Controller.selected` was a global index into `Catalog.results`.
2. `LauncherGrid.offset` was a separately mutated page start.

`Controller.moveVertical(delta)` added `delta * columns` to the global index without
checking the current page. `LauncherGrid.ensureVisible()` then converted any index
outside the bounded viewport into a new page by computing
`floor(index / capacity) * capacity`. A Down press on the last row therefore left the
viewport and was reinterpreted as a page transition.

This was reproduced with the existing 3-column, 2-row keyboard check: from index 5,
Down produced `selected=6` and `page=6`. The check treated that as correct because it
encoded the old model.

Horizontal movement had the inverse problem: `moveHorizontal()` clamped at a row
edge instead of continuing in row-major order, so Right on the last column of a row
and Left on the first column of a page did not move at all.

Pointer state was also split: `AppDelegate` used `mouse.containsMouse` for its hover
surface but only changed `Controller.selected` on click, so keyboard navigation after
hover did not start from the hovered application.

## New model

There is one authoritative selection: `Controller.selected`, a global index into the
current `Catalog.results`. The current page is derived from that index and the bounded
page capacity:

```text
capacity = columns * visibleRows, capped by effectiveMaxVisible
pageStart = floor(selected / capacity) * capacity
pageIndex = floor(selected / capacity)
```

`LauncherGrid` reports its measured capacity to `Controller` and reads
`Controller.pageStart` as its viewport offset. It no longer stores a second page
cursor. Bounded delegates remain resident; only their scalar slot roles are updated
in place when the page changes.

## Rules

- **Right** moves to `selected + 1` inside the current page. At the final cell of a
  page it selects the first cell of the next page, if one exists.
- **Left** moves to `selected - 1` inside the current page. At the first cell of a
  page it selects the last cell of the previous page, if one exists.
- **Down** selects `selected + columns` only when that index is still inside the
  current page and result list. It never changes pages and never wraps.
- **Up** selects `selected - columns` only when that index is still inside the
  current page. It never changes pages and never wraps.
- **PageUp/PageDown** and the minimal page controls move one whole page horizontally.
- Missing cells in partially filled pages are handled against the real result count,
  never against an assumed full grid.

## Shared pointer/keyboard state

`AppDelegate.onEntered` calls `Controller.select(itemIndex, "pointer")`, and its click
handler selects the same index before launching. `Controller.selectionSource` only
changes the visual emphasis (keyboard underline versus pointer hover); it does not
create a second selection model.

## Page feedback

Page changes emit `Controller.pageNavigated(direction)`. `LauncherGrid` uses that
signal to run a single short horizontal slide of the newly displayed page. The slide
starts off-screen in the direction of travel and settles to zero. It is stopped and
reset while hidden, uses the existing `animation-duration` setting, and does not add
delegates or decode icons. `displayedPageStart` is owned visual state: it changes
between the exit and enter halves, not when the derived page first changes. The
immediate path computes its target from `Controller.selected` and the grid's own
capacity so a hidden page command cannot use a stale derived notification.

## Bottom navigation glyphs

Bottom navigation uses font-based Nerd Font glyphs from the already installed
`FiraCode Nerd Font`:

| Entry | Glyph name | Code point |
|---|---|---|
| All Applications | `nf-md-view-grid` | `U+F0570` |
| Favorites | `nf-md-star` | `U+F04CE` |
| Recent | `nf-md-history` | `U+F02DA` |
| Power | `nf-md-power` | `U+F0425` |

Page controls use `nf-md-chevron-left` (`U+F0141`) and `nf-md-chevron-right`
(`U+F0142`). A small reusable `NerdGlyph.qml` wrapper provides consistent size,
colour, alignment, and diagnostics. Theme icons remain in use for application
catalog icons only.

## Preservation

No lifecycle, IPC transport, configuration source, catalog loading, icon cache, or
topbar source is changed. The only new IPC surface is diagnostic parity for pointer
selection and page control invocation; normal input paths call the same functions.
