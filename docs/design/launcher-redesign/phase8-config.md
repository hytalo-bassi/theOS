# Launcher visual redesign — Phase 8 configurable visual language

## Scope

Phase 8 promotes the visual tokens introduced in Phase 7, the one-shot
transition values from Phase 6.c, the optional blur strength, and the secondary
view surfaces into ordinary launcher settings. No new configuration system is
introduced: manual mode reads them from the existing `config.yaml`, and sessiond
mode reads the same values from `config.launcher` through the existing
`SessionConfig` bridge.

Structural catalog data, text content, and geometry derived from panel size or
icon count remain computed by QML. The keys below are the values an operator
would reasonably tune to change the launcher's visual language.

## Key groups

| Group | Canonical prefix | Manual path | Examples |
|---|---|---|---|
| Transitions | `animation_duration`, `results_fade_from`, `tile_fade_from` | `visual.*` | One-shot durations and fade start opacities |
| State opacity | `input_surface_opacity`, `idle_opacity`, `hover_opacity`, `selected_opacity`, `focus_ring_opacity`, `glyph_idle_opacity`, `inactive_glyph_opacity`, `divider_opacity`, `focus_bar_opacity`, `tile_selected_opacity`, `muted_opacity`, `subtle_opacity` | `visual.*` | Search, tile, navigation, and divider states |
| Surfaces | `tile_idle_surface`, `tile_hover_surface`, `tile_idle_border`, `power_surface` | `visual.*` | Alpha-prefixed `#AARRGGBB` colours |
| Geometry | `focus_border_width`, `focus_bar_width`, `focus_bar_height`, `name_gap`, `section_gap`, `section_spacing`, `grid_heading_gap`, `nav_area_height`, `result_label_width`, `nav_icon_gap`, `search_glyph_size`, `search_text_gap`, `search_font_offset`, `heading_font_offset`, `nav_icon_offset` | `visual.*` | Hairlines, gaps, bar sizes, and search metrics |
| Blur | `blur_strength`, `blur_max` | `visual.*` | Optional GPU blur tuning, off the default activation path |
| Secondary views | `power_item_height`, `power_item_radius`, `power_item_gap`, `power_item_inset` | `visual.*` | Power row metrics shared with the token spacing scale |

The shipped `shell/launcher/config.yaml` contains a `visual:` block with one
kebab-case key per canonical key. `theosctl set config.launcher.<key> <typed
value>` writes the same setting in sessiond mode. Defaults are identical in the
QML built-ins, the manual sample, and `sessiond/schemas/config.launcher.json`.

## Resolution and reload

`Config.qml` merges defaults with either `manualData` or `sessionData`, then
coerces every visual leaf to its documented type and range. All component
bindings read the resulting `Config.*` properties; no component keeps a private
copy of a token. `animationDurationOverride` remains a verification-only hook
and takes precedence over `animation_duration`, which defaults to 180 ms and
accepts `0` to disable transitions. The launcher grid uses fixed, in-place
updated viewport slots so a geometry-only reload repositions delegates without
replacing their entries or reloading icons. A second verification-only hook,
`freezeCatalogWatch`, suspends the `DesktopEntries` watcher while lifecycle
counters are compared across a reload; it is never used by normal UI paths.

Manual mode already watches `config.yaml`; sessiond mode already watches
`ConfigChanged` and resynchronises through a snapshot. Adding keys therefore
requires no new transport, timer, window, loader, or catalog path. A reload
only changes reactive property bindings, so the single `PanelWindow`, stage-2
content, catalog, delegates, icons, query, and active view are preserved.

## Invariants

- `config.launcher` remains a `custom: true`, schema-validated sessiond namespace;
  declared visual keys are validated like every existing key.
- Manual mode still starts no sessiond watch, and sessiond mode never reads local
  visual values from the selector file.
- Invalid manual values fall back to built-in defaults. Invalid canonical writes
  are rejected by sessiond before the launcher sees them, leaving the last
  known-good configuration active.
- Topbar source, module-style precedence, and topbar IPC are unchanged.
- No animation repeats, and blur remains optional and lazy.

## Verification

`make verify-task TASK_ID=task-20261130-launcher-redesign-phase8` records
criterion-level evidence for the source contract, manual hot reload, canonical
hot reload, invalid inputs, and regressions.
