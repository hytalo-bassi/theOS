# Launcher visual redesign — Phase 3 search field

No reusable theOS input component exists: the only `TextInput` in the tree is
the launcher's own `Shell/launcher/components/SearchField.qml`, and no input
component was removed from git history. The component was therefore improved in
place rather than duplicated or replaced.

## Visual treatment

- A declarative `QtQuick.Shapes` magnifier sits at the left edge. It needs no
  theme icon or font glyph, and changes from the foreground colour to the
  accent colour when the input has focus.
- The placeholder reads `Search applications...` and uses the same configured
  font family and size as the input at reduced opacity.
- The surface is `Qt.lighter(background-color, 1.18)` at 0.92 opacity, giving
  subtle contrast against the popup without introducing another surface style.
  Its radius is derived from `corner-radius` and capped at 16.
- The border is the neutral configured `border-color` normally and the accent
  colour on focus. A soft accent ring appears only while focused. There is no
  permanent blue entry border and no animation or timer on the focus path.
- Inner padding is derived from `panel-padding` (`0.7 ×`, 14px by default); the
  text starts after the icon plus a 10px gap.
- Height is `appearance.search-height` (52px by default), and the typeface is
  `appearance.font-family` (`FiraCode Nerd Font` by default, matching the
  topbar). Text uses `Font.Medium` at `font-size + 3`.

## Behaviour preservation

`focusInput()` still calls `input.forceActiveFocus()`. `onTextChanged` still
calls `Controller.setQuery(text)`, the `Connections` handler still synchronises
`Controller.query` back into the field, and `Keys.onPressed` still routes every
mapped key through `Controller.handleKey()`. IPC and real keystrokes therefore
share one state path. No timers were added.

## Configuration

Two additive, writable keys were added to `config.launcher` and mirrored in
manual YAML, launcher defaults, the sessiond bridge, validation, and docs:

| Manual YAML | sessiond key | Default | Range |
|---|---|---|---|
| `appearance.search-height` | `search_height` | `52` | 32–96 |
| `appearance.font-family` | `font_family` | `FiraCode Nerd Font` | string 1–64 |

Existing keys, validation ranges, persistence semantics, and revision behaviour
are unchanged.

## Verification

`make verify-task TASK_ID=task-20261129-launcher-redesign-phase3` — **VERIFIED
COMPLETE**, 6/6 mandatory criteria with valid evidence:

- `crit-search-structure` — runtime `search()` diagnostics: height 52, radius
  16, focus true, icon true, derived padding 14, font `FiraCode Nerd Font`,
  accent focus border, placeholder text, query synchronised into the field,
  Enter-to-launch, and focus restored on the next activation.
- `crit-search-config` — hot reload from 40/Monospace to 60/FiraCode Nerd Font
  without restart.
- `crit-search-sessiond` — private-bus sessiond served `search_height: 56` and
  `font_family: DejaVu Sans Mono` with `status=sessiond-connected`.
- `crit-search-schema` — all config layers and docs agree on the new keys.
- `crit-search-visual` — native Niri PNGs plus pixel analysis: a 54-row band
  of the exact configured surface colour spanning most of the 760px panel,
  absent in the hidden screenshot; 60px configured height minus rounded edges.
  The accent focus border was also observed in the captured pixels.
- `crit-regression` — the full 14-criterion launcher task remains `VERIFIED
  COMPLETE`.

Phase 2 was re-verified after these source changes and remains `VERIFIED
COMPLETE`. All sessiond tests and all 14 enforcement self-tests pass.

## Limits

The capturing agent cannot view image pixels directly, so subjective
readability was not judged; the PNGs and runtime diagnostics are preserved for
human review. The accent colour remains the existing launcher blue rather than
the topbar's neutral accent, since that global design decision was not part of
Phase 3.
