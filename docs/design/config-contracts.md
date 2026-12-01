# theOS configuration contracts

**Status:** Phase 0 specification. This document records current behavior. It does not change any configuration format, key, default, validator, or runtime path.

## 1. Scope and ownership

| Concern | Canonical owner | Storage / transport | Notes |
| --- | --- | --- | --- |
| Window, workspace, output, and input state | Niri | Niri IPC and JSON event stream | The topbar keeps a local mirror; it does not own canonical state. |
| Launcher configuration | Selector in `~/.config/quickshell/launcher/config.yaml` (or `LAUNCHER_CONFIG`) | `manual`: that YAML only; `sessiond`: D-Bus namespace `config.launcher` | The same selector file is consulted in both modes, but local values are authoritative only in `manual mode`. |
| Topbar configuration | Selector in `~/.config/quickshell/topbar/config.yaml` (or `TOPBAR_CONFIG`) | `manual`: that YAML only; `sessiond`: D-Bus namespace `config.quickshell_topbar` | Module-level `options` remain owned by their QML modules. |
| OSD configuration | `~/.config/osd/config.yaml` or `osd --config PATH` | YAML read once per OSD server start; `config.ui` read from sessiond at the same point | Non-colour settings and per-component colour overrides stay local. Session-wide `accent`, `foreground`, `muted`, `background`, and `border` come from sessiond. |
| Session configuration | `theos-sessiond` | D-Bus `org.theos.Session1` | Only `config.launcher`, `config.quickshell_topbar`, and the session-wide `config.ui` token schema ship as component schemas. |
| Session-wide UI tokens | `theos-sessiond` | D-Bus namespace `config.ui` | Launcher and topbar consume `accent` and `foreground`; `osd` consumes `accent`, `foreground`, `muted`, `background`, and `border`. Unused tokens remain declared in the schema. |
| Launcher UI state | Launcher `Controller` / `Catalog` / `PersistentProperties` | In-process QML state | Never moved into sessiond. |
| Topbar UI state | Topbar `Config`, `Niri`, module items | In-process QML state | Includes reveal/fullscreen mirror, tooltips, and module options. |
| OSD lifecycle state | `osd` process | Timerfd, animation phase, socket singleton | Transient; exits after feedback fades. |

There is no global settings UI. `config.ui` is a session-wide token namespace rather than a settings file: clients read it through sessiond and apply only the tokens they support. Niri continues to own its file. `osd` keeps its local file for geometry, typography, icon, and animation, plus per-component colour overrides, but resolves session-wide colour tokens through sessiond.

## 2. Selector and precedence

Both Quickshell components use the same selector model:

1. Resolve the file path from the component environment override, then from the installed shell directory.
   - Launcher: `LAUNCHER_CONFIG` else `Quickshell.shellDir + "/config.yaml"`.
   - Topbar: `TOPBAR_CONFIG` else `Quickshell.shellDir + "/config.yaml"`.
2. Read only `configuration.source` with `yq -o=json '.configuration.source // "sessiond"'`.
   - Absent selector defaults to `sessiond`.
   - Valid values are `sessiond` and `manual`.
   - Malformed YAML/selector reports `config-parse-failed` (launcher) or an invalid-source status and resolves to `sessiond`.
   - An unsupported value reports `invalid-source` and resolves to `sessiond`.
3. `manual mode`: only the local file is parsed (`yq -o=json .`). No sessiond transport is started. Parse failure results in `manual-parse-failed` while built-in defaults remain in use.
4. `sessiond mode`: the local file is used only for the selector. Canonical values come from D-Bus. **sessiond mode never falls back to local values**, even when the daemon is unavailable or invalid; built-in defaults are used instead.

The selector file is watched (`FileView { watchChanges: true }`), so a mode change takes effect without restarting Quickshell.

## 3. sessiond layering and failure policy

The sessiond engine merges three layers in this order:

```text
defaults < user < overrides
```

- `defaults`: schema defaults shipped with the program.
- `user`: the user-edited YAML (`$XDG_CONFIG_HOME/theos/config.yaml` or `~/.config/theos/config.yaml`). The daemon never writes this file.
- `overrides`: daemon-owned state (`$XDG_STATE_HOME/theos/overrides.json` or equivalent), written with bounded retry and atomic replacement.

Invalid reloads never replace active configuration; they emit `ConfigReloadFailed` without changing revisions. Mutations are schema-validated before commit. `SetMany` is atomic; no-op mutations create no revision. Namespace ownership is stored with the schema and survives program disappearance.

Component bridges install D-Bus match rules before taking the initial snapshot, buffer early events (up to 64), detect instance changes and revision gaps, and retry up to three times at 1 s intervals with a 5 s transport timeout. Relevant statuses include `sessiond-synchronizing`, `sessiond-connected`, `sessiond-disconnected`, `sessiond-restarted`, `sessiond-revision-gap`, `sessiond-invalid-config`, `sessiond-config-update-failed`, `sessiond-activation-failed`, `sessiond-initial-connection-failed`, `sessiond-unavailable`, `sessiond-reconnecting`, and `sessiond-retry-limit`.

## 4. Naming convention

Manual configuration uses nested **kebab-case** YAML keys. Canonical sessiond configuration uses flat **snake_case** keys. This mapping is deliberate and must be preserved unless a migration is explicitly approved.

Example:

```yaml
# manual
appearance:
  accent-color: "#4ade80"
background:
  opacity: 0.90
window:
  top-margin: 96
  panel-vertical-offset: -17
```

```text
# canonical
config.launcher.accent_color
config.launcher.background_opacity
config.launcher.panel_top_margin
```

Module-level topbar options use their own kebab-case names under `modules.<name>` and are passed through `Config.optionsFor(name)` unchanged. Shared style keys are forwarded to modules as camelCase properties. Module resolution is `options[key] ?? style[key] ?? QML default`.

## 5. Launcher contract (`config.launcher`)

- **Namespace:** `config.launcher`
- **Owner:** `org.theos.launcher`
- **Schema version:** 1
- **Custom:** `true`
- **Canonical keys:** 71
- **Schema file:** `sessiond/schemas/config.launcher.json`
- **Manual file groups:** `appearance`, `background`, `window`, `content`, `features`, `visual`
- **Effective data:** `merge(builtinDefaults, sourceData)` followed by type/range coercion. Missing or invalid optional keys fall back to built-in defaults.

### 5.1 Key mapping

| Canonical key | Manual path | Type | Default | Constraint |
|---|---|---|---|---|
| `accent_color` | `appearance.accent-color` | string | `"#7fc8ff"` | len 1..64 |
| `foreground_color` | `appearance.foreground-color` | string | `"#cccccc"` | len 1..64 |
| `background_color` | `appearance.background-color` | string | `"#181b22"` | len 1..64 |
| `corner_radius` | `appearance.corner-radius` | int | `20` | 0..64 |
| `border_color` | `appearance.border-color` | string | `"#2f3642"` | len 1..64 |
| `border_width` | `appearance.border-width` | int | `1` | 0..8 |
| `panel_padding` | `appearance.panel-padding` | int | `20` | 8..48 |
| `search_height` | `appearance.search-height` | int | `52` | 32..96 |
| `font_family` | `appearance.font-family` | string | `"FiraCode Nerd Font"` | len 1..64 |
| `icon_size` | `appearance.icon-size` | int | `52` | 16..128 |
| `font_size` | `appearance.font-size` | int | `13` | 1..72 |
| `grid_spacing` | `appearance.grid-spacing` | int | `5` | 0..32 |
| `horizontal_spacing` | `appearance.horizontal-spacing` | int | `0` | 0..32 |
| `vertical_spacing` | `appearance.vertical-spacing` | int | `0` | 0..32 |
| `cell_width` | `appearance.cell-width` | int | `0` | 0..512 |
| `cell_height` | `appearance.cell-height` | int | `0` | 0..512 |
| `blur_enabled` | `background.blur` | bool | `false` | bool |
| `background_opacity` | `background.opacity` | float | `0.92` | 0.1..1.0 |
| `panel_width` | `window.width` | int | `760` | 480..1920 |
| `panel_height` | `window.height` | int | `540` | 360..1080 |
| `panel_top_margin` | `window.top-margin` | int | `96` | 0..400 |
|`panel_vertical_offset`|`window.panel-vertical-offset`int |`-17`-200..200|
| `auto_height` | `window.auto-height` | bool | `true` | bool |
| `columns` | `content.columns` | int | `5` | 2..12 |
| `rows` | `content.rows` | int | `3` | 1..8 |
| `max_visible` | `content.max-visible` | int | `0` | 0..500 |
| `max_results` | `content.max-results` | int | `60` | 1..500 |
| `views` | `content.views` | array | `["all", "favorites", "recent", "power"]` | <= 16 items |
| `bottom_actions` | `content.bottom-actions` | array | `["all", "favorites", "recent", "power"]` | <= 16 items |
| `power_enabled` | `features.power` | bool | `true` | bool |
| `power_actions` | `features.power-actions` | array | `["lock", "logout", "suspend", "reboot", "shutdown"]` | <= 16 items |
| `animation_duration` | `visual.animation-duration` | int | `180` | 0..2000 |
| `results_fade_from` | `visual.results-fade-from` | float | `0.55` | 0.0..1.0 |
| `tile_fade_from` | `visual.tile-fade-from` | float | `0.35` | 0.0..1.0 |
| `tile_selected_opacity` | `visual.tile-selected-opacity` | float | `0.14` | 0.0..1.0 |
| `input_surface_opacity` | `visual.input-surface-opacity` | float | `0.92` | 0.1..1.0 |
| `muted_opacity` | `visual.muted-opacity` | float | `0.55` | 0.0..1.0 |
| `subtle_opacity` | `visual.subtle-opacity` | float | `0.6` | 0.0..1.0 |
| `idle_opacity` | `visual.idle-opacity` | float | `0.06` | 0.0..1.0 |
| `hover_opacity` | `visual.hover-opacity` | float | `0.12` | 0.0..1.0 |
| `selected_opacity` | `visual.selected-opacity` | float | `0.18` | 0.0..1.0 |
| `focus_ring_opacity` | `visual.focus-ring-opacity` | float | `0.3` | 0.0..1.0 |
| `glyph_idle_opacity` | `visual.glyph-idle-opacity` | float | `0.7` | 0.0..1.0 |
| `inactive_glyph_opacity` | `visual.inactive-glyph-opacity` | float | `0.88` | 0.0..1.0 |
| `divider_opacity` | `visual.divider-opacity` | float | `0.55` | 0.0..1.0 |
| `focus_bar_opacity` | `visual.focus-bar-opacity` | float | `0.7` | 0.0..1.0 |
| `blur_strength` | `visual.blur-strength` | float | `0.35` | 0.0..1.0 |
| `tile_idle_surface` | `visual.tile-idle-surface` | string | `"#1a2e2b4d"` | len 1..64 |
| `tile_hover_surface` | `visual.tile-hover-surface` | string | `"#2a4a406d"` | len 1..64 |
| `tile_idle_border` | `visual.tile-idle-border` | string | `"#2d4a3f80"` | len 1..64 |
| `power_surface` | `visual.power-surface` | string | `"#1a3a2e5d"` | len 1..64 |
| `focus_border_width` | `visual.focus-border-width` | int | `1` | 0..8 |
| `focus_bar_width` | `visual.focus-bar-width` | int | `24` | 0..128 |
| `focus_bar_height` | `visual.focus-bar-height` | int | `2` | 0..16 |
| `name_gap` | `visual.name-gap` | int | `8` | 0..32 |
| `section_gap` | `visual.section-gap` | int | `8` | 0..32 |
| `section_spacing` | `visual.section-spacing` | int | `10` | 0..48 |
| `grid_heading_gap` | `visual.grid-heading-gap` | int | `6` | 0..32 |
| `nav_area_height` | `visual.nav-area-height` | int | `40` | 24..96 |
| `result_label_width` | `visual.result-label-width` | int | `96` | 32..256 |
| `nav_icon_gap` | `visual.nav-icon-gap` | int | `6` | 0..32 |
| `search_glyph_size` | `visual.search-glyph-size` | int | `18` | 8..48 |
| `search_text_gap` | `visual.search-text-gap` | int | `10` | 0..48 |
| `search_font_offset` | `visual.search-font-offset` | int | `3` | 0..16 |
| `heading_font_offset` | `visual.heading-font-offset` | int | `1` | 0..8 |
| `nav_icon_offset` | `visual.nav-icon-offset` | int | `3` | 0..8 |
| `blur_max` | `visual.blur-max` | int | `12` | 0..64 |
| `power_item_height` | `visual.power-item-height` | int | `38` | 24..96 |
| `power_item_radius` | `visual.power-item-radius` | int | `8` | 0..32 |
| `power_item_gap` | `visual.power-item-gap` | int | `8` | 0..32 |
| `power_item_inset` | `visual.power-item-inset` | int | `36` | 0..128 |
| `power_item_padding` | `visual.power-item-padding` | int | `14` | 0..48 |

### 5.2 Enumerations and special values

- `views` and `bottom_actions` use `all`, `favorites`, `recent`, `power`.
- `power_actions` uses `lock`, `logout`, `suspend`, `reboot`, `shutdown`.
- `horizontal_spacing` / `vertical_spacing` value `0` means inherit `grid_spacing`.
- `cell_width` / `cell_height` value `0` means derive from panel size, columns, icon size, and spacing.
- `max_visible` value `0` means derive from `rows * columns`.
- `blur_enabled` is `false` by default to keep blur off the sub-100 ms activation path.

### 5.3 Validation behavior

sessiond validates canonical values against the schema. The launcher bridge additionally unwraps D-Bus variants and rejects values failing its mirrored checks. `Config.qml` then merges with built-in defaults and coerces each value again, falling back to the built-in default on invalid input. Unknown canonical keys are not mapped into local paths.

## 6. Topbar contract (`config.quickshell_topbar`)

- **Namespace:** `config.quickshell_topbar`
- **Owner:** `org.theos.quickshell_topbar`
- **Schema version:** 1
- **Custom:** `true`
- **Canonical keys:** 25
- **Schema file:** `sessiond/schemas/config.quickshell_topbar.json`
- **Manual file groups:** `left`, `center`, `right`, `bar`, `modules`, `style`, `icons`
- **Effective data:** in `manual mode`, `manualData`; in `sessiond mode`, non-empty `sessionData`; otherwise `builtinDefaults`. Unlike the launcher, the topbar does not deep-merge source data over defaults; missing keys use component-level fallbacks.

### 6.1 Key mapping

| Canonical key | Manual path | Type | Default | Constraint |
|---|---|---|---|---|
| `height` | `bar.height` | int | `30` | 1..200 |
| `font` | `bar.font` | string | `"FiraCode Nerd Font"` | len 1..256 |
| `width_tolerance` | `bar.width-tolerance` | int | `0` | 0..10000 |
| `bar_background` | `style.bar-bg` | string | `"#202020"` | len 1..64 |
| `layout_left` | `left` | array | `["window-name"]` | <= 32 items |
| `layout_center` | `center` | array | `["workspaces"]` | <= 32 items |
| `layout_right` | `right` | array | `["wifi", "volume", "battery", "clock"]` | <= 32 items |
| `wifi_interval` | `modules.wifi.interval` | int | `5` | 1..3600 |
| `wifi_show_ssid` | `modules.wifi.show-ssid` | bool | `true` | bool |
| `wifi_on_click` | `modules.wifi.on-click` | array | `["foot", "-e", "nmtui"]` | <= 16 items |
| `volume_step` | `modules.volume.step` | float | `0.05` | 0.001..1.0 |
| `volume_max_volume` | `modules.volume.max-volume` | float | `1.0` | 0.0..10.0 |
| `battery_low_threshold` | `modules.battery.low-threshold` | int | `20` | 0..100 |
| `foreground` | `style.foreground` | string | `"#cccccc"` | len 1..64 |
| `accent` | `style.accent` | string | `"#d0d0d0"` | len 1..64 |
| `font_size` | `style.font-size` | int | `13` | 1..72 |
| `tooltip_background` | `style.tooltip-bg` | string | `"#202020"` | len 1..64 |
| `tooltip_foreground` | `style.tooltip-fg` | string | `"#cccccc"` | len 1..64 |
| `tooltip_margin` | `style.tooltip-margin` | int | `15` | 0..128 |
| `tooltip_edge_margin` | `style.tooltip-edge-margin` | int | `4` | 0..64 |
| `tooltip_pad_x` | `style.tooltip-pad-x` | int | `10` | 0..64 |
| `tooltip_pad_y` | `style.tooltip-pad-y` | int | `5` | 0..64 |
| `tooltip_radius` | `style.tooltip-radius` | int | `8` | 0..64 |
| `tooltip_slide` | `style.tooltip-slide` | int | `10` | 0..128 |
| `hover_delay` | `style.hover-delay` | int | `400` | 0..10000 |
| `icons` | `icons` | object | `{}` | object |

### 6.2 Enumerations and special values

- Layout arrays contain kebab-case module names. The shipped modules are `window-name`, `workspaces`, `wifi`, `volume`, `battery`, `clock`. The schema constrains these as string arrays (max 32 items), not as an enum; a missing module logs a warning rather than crashing the bar.
- `wifi.on-click` is an argv array, not a shell string.
- `hover_delay` is the tooltip delay; tooltip reveal animation is 300 ms and is a separate implementation value.
- `icons` is an object consumed by `services/Icons.qml` for glyph/text/file/theme resolution.

### 6.3 Module styling precedence

For each loaded module:

```text
module options[key] > app style override > global config.ui token > module QML default
```

Only style keys actually supplied by the parent are forwarded. Missing keys stay absent so the module's own QML default remains authoritative. This is why module defaults and canonical style keys can legitimately coexist.

`accent` and `foreground` also inherit the session-wide `config.ui` token in `sessiond` mode. Because sessiond materialises the app schema default in every snapshot, an app value equal to that default is treated as "inherit", so the global token applies until the user sets a distinct app-level override. The same resolution rule is used by the launcher.

## 7. OSD contract

`osd` keeps a small local file and inherits session-wide colour tokens:

- Config path: `$XDG_CONFIG_HOME/osd/config.yaml`, `$HOME/.config/osd/config.yaml`, or `--config PATH`.
- The YAML file owns every non-colour field and may override individual colours. It is read once when a process becomes the OSD server; there is no file watcher.
- Session-wide tokens are read from `config.ui` through one `theos-sessiond` `GetSnapshot` call, bounded to 500 ms. This happens only in the process that owns the surface. A later invocation that merely forwards an update over the Unix socket makes no D-Bus call.
- Colour precedence is: a distinct local `colors.*` value, then the `config.ui` token, then the built-in default. A local value equal to the built-in default counts as unset, because `config.example.yaml` spells out those defaults; this lets global tokens reach an unchanged local file.
- Token mapping: `colors.primary` ← `config.ui.accent`, `colors.foreground` ← `config.ui.foreground`, `colors.secondary` ← `config.ui.muted`, `colors.background` ← `config.ui.background`, `colors.border` ← `config.ui.border`.
- `ui:` inside the OSD YAML file is ignored. Session-wide tokens have exactly one source: sessiond.
- A missing daemon, an unavailable namespace, or a timeout warns on stderr and falls back to the local colour layer and defaults.
- `osd` is transient. It reads tokens once per server start, so a visible overlay is not repainted by `theosctl set`; the next notification picks up the new values without restarting any daemon.
- All fields are optional; invalid or wrong-typed values warn on stderr and fall back to that field's next layer or default.
- Defaults include colors `#20232B`, `#E6E8EF`, `#89B4FA`, `#A6ADC8`, `#313543`; font `Sans` at 30/14 px; panel 300×90 with radius 14; animation `fade` for 180 ms; visible timer 1200 ms.
- Geometry is clamped during validation (radius ≤ height/2, icon size ≤ container, animation ≤ 5000 ms, timer ≤ 60000 ms).
- `osd` has no D-Bus service, no token watcher, and no shell execution from configuration. Its only D-Bus use is the bounded client read above.

## 8. Known discrepancies (Phase 0 backlog)

These were recorded, not fixed, in Phase 0:

1. **Launcher enum parity.** Canonical `views`, `bottom_actions`, and `power_actions` accept any string array up to 16 items. Launcher `Config.list()` additionally restricts entries to the known enums and falls back to defaults if an unknown value appears. Manual and canonical modes can therefore behave differently.
2. **OSD animation key.** Documentation and `config.example.yaml` use `animation.kind`; `osd/src/config.rs` deserializes `animation.type`. A user setting `kind: slide` is silently ignored because the default remains `fade`.
3. **Launcher feature enforcement.** `power_enabled` is resolved and reported but is not used by `Controller.setView()` gating. `Catalog.toggleFavorite()` has no caller.
4. **Topbar option usage.** `modules.wifi.show-ssid` is mapped and defaulted but no longer used by the rendered Wi-Fi text or tooltip.

### Phase 1 resolved

1. `views`, `bottom_actions`, and `power_actions` now use `items: enum` with the exact known values in the canonical schema and the launcher bridge.
2. `animation.kind` is honored; legacy `animation.type` remains accepted, and an explicit `kind` wins when both are present.
3. `activeViews` and `activeBottomActions` filter the power view/action when `power_enabled` is false, and the favorite toggle has a production control path through `Controller.toggleFavorite()` and `qs ipc call launcher favorite`.
4. `modules.wifi.show-ssid` now controls the Wi-Fi tooltip while the signal glyph remains independent.
5. Sessiond documentation now names both shipped schemas and the provided daemon, activation file, systemd unit, and installer.
6. `osd` now consumes `config.ui` colours through sessiond (`GetSnapshot`, 500 ms bound) while retaining local YAML for non-colour settings and per-component colour overrides. A local `ui:` block is no longer read.

## 9. Verification notes

Phase 0 verification checks that every canonical key from both schemas is present in this document, that required mode/precedence markers exist, and that no runtime source, config, dependency, or build file changed. No configuration behavior was modified.
