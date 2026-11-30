# Launcher visual redesign — Phase 6.b keyboard and wheel UX

## Navigation contract

Phase 6.b keeps one input path: real key events, wheel events, pointer hovers,
and `qs ipc call launcher ...` all write the single authoritative
`Controller.selected` through the same functions. The derived page is computed
from that index and the bounded grid capacity; no second page cursor exists.

| Input | Behaviour |
|---|---|
| `Right` / `Left` | Move in row-major order across rows and page boundaries, clamping only at the first or last real result |
| `Down` / `Up` | Move one configured row only inside the current page; clamp at that page's real last or first row |
| `Enter` | Launch the selected entry through `Controller.launchSelected()` |
| `Escape` | If search owns focus and has text, clear the query, blur the input, keep the launcher visible; otherwise hide |
| `Tab` | Continue cycling views |
| `Home` / `End` | First / last result |
| `PageUp` / `PageDown` | Move one whole page horizontally |

`Controller.moveHorizontal()` implements row-major `±1` movement.
`Controller.moveVertical()` implements page-local `±columns` movement.
`Controller.movePage()` implements explicit horizontal paging and lands on the
first real cell of the next page or the last real cell of the previous page.
`move()` remains as the generic wrap-safe selection helper used by
`select()`-style commands.

## Escape ownership

`SearchField` publishes its actual `TextInput.activeFocus` to
`Controller.searchFocused`. `Controller.escapeSearch()` clears a non-empty
query and emits `searchBlurRequested`; `SearchField` consumes that signal and
relinquishes focus. With an empty query, or when focus is elsewhere, `Escape`
calls `hide()` immediately. This preserves the existing regression path where
`Escape` exits after the query was cleared by other means.

## Wheel integration

`LauncherView.qml` installs a transparent `MouseArea` above the content with
`acceptedButtons: Qt.NoButton`, so clicks and hover still reach the tiles and
bottom navigation underneath. Wheel events call `Controller.wheel()`:

- vertical delta moves one row inside the current page;
- `Shift` or a horizontal delta moves in row-major order and may cross a page;
- zero deltas leave selection unchanged.

The same function is exposed as `qs ipc call launcher wheel <dx> <dy> <bool>`
for deterministic verification. No wheel timer, animation, or model rebuild is
introduced.

## Paging and visual feedback

Page state is derived: `pageStart = floor(selected / capacity) * capacity`.
`LauncherGrid` reports its measured capacity upward and independently owns
`displayedPageStart`, which is the slice currently painted by its resident
delegates. During a visible horizontal page change the old slice exits to one
side and the new slice enters from the opposite side; `displayedPageStart`
changes between those two halves, never at the start of the exit. While hidden,
or for capacity/filter changes, the grid applies the derived page immediately.

Only explicit horizontal page changes emit `Controller.pageNavigated(direction)`;
vertical arrow movement never does. `pageReport()` and `gridReport()` expose
`pageStart`, `displayedPageStart`, `pagePhase`, `pageIndex`, `pageCount`, and
`firstIndex` so page feedback and the no-duplicate-tail rule are observable.
The bounded `Repeater` still creates only `capacity()` delegates; paging changes
their scalar slot roles, not their count or icon cache.

## Diagnostics and verification

New IPC methods: `wheel(deltaX, deltaY, horizontal)`, `blur()`, `hover(index)`,
`pagePrev()`, and `pageNext()`. `status()` reports `searchFocused`, `selected`,
and derived page fields. Verification is defined in
`docs/verification/tasks/task-20261130-launcher-redesign-phase6b.yaml` and the
focused UX task `docs/verification/tasks/task-20261130-launcher-ux-navigation.yaml`.
