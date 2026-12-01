# theOS icon conventions

**Status:** Phase 0 specification. This document records current icon roles, glyph values, fallback behavior, and ownership boundaries. It does not add an icon library, icon daemon, shared icon store, or runtime dependency.

## 1. Principles

- There is **no shared icon store and no icon service**. Each renderer resolves what it can and keeps a local fallback.
- A semantic role may be rendered as a Nerd Font glyph, a freedesktop theme icon, a local file, a vector drawing, or a text initial. The role is more stable than the rendering mechanism.
- Icons are resolved lazily or bounded. The launcher does not eagerly preload application icons; OSD loads at most one configured icon file at startup.
- Missing or invalid icons degrade locally. They never make a component fail as a whole.
- Component-specific defaults are intentional. A shared token name does not force launcher, topbar, and OSD icons to look identical.

## 2. Role inventory

| Role | Component | Current rendering | Config surface | Fallback |
| --- | --- | --- | --- | --- |
| Navigation: all applications | Launcher | Direct Nerd Font glyph `nf-md-view-grid` (`U+F0570`) | `content.bottom-actions` / `bottom_actions`; glyph is fixed by action | Empty string for unknown action |
| Navigation: favorites | Launcher | Direct Nerd Font glyph `nf-md-star` (`U+F04CE`) | Same action list | Empty string |
| Navigation: recent | Launcher | Direct Nerd Font glyph `nf-md-history` (`U+F02DA`) | Same action list | Empty string |
| Navigation: power | Launcher | Direct Nerd Font glyph `nf-md-power` (`U+F0425`) | Same action list | Empty string |
| Page navigation | Launcher | Direct Nerd Font glyphs `nf-md-chevron-left` (`U+F0141`) and `nf-md-chevron-right` (`U+F0142`) | Fixed control glyphs | Hidden when the page action is unavailable |
| Search input | Launcher | Vector magnifier drawn with `ShapePath`, not a font glyph | `visual.search-glyph-size` / `search_glyph_size` | Shape is always available |
| Application icon | Launcher | `Quickshell.iconPath(entry.icon)` in an asynchronous `Image` | Desktop entry `Icon` field | First uppercase character of entry name or id |
| Focused application icon | Topbar | `Quickshell.iconPath(Niri.focusedAppId, true)` when an app id exists | Niri focus state | Glyph `▣` (`U+25A3`) |
| Volume state | Topbar | Direct Nerd Font glyphs rendered by `StyledText` | `modules.volume.icons-*` options | Built-in per-module literals |
| Wi-Fi state | Topbar | Direct Nerd Font glyphs rendered by `StyledText` | `modules.wifi.icons-*` options | Built-in per-module literals |
| Battery level/state | Topbar | Direct Nerd Font glyph arrays rendered by `StyledText` | `modules.battery.icons-*` options | Built-in per-module arrays |
| Keyboard layout | OSD | `built-in keyboard` drawing in Cairo, or a configured PNG/SVG | `icon.path` | Always falls back to built-in drawing |

## 3. Launcher conventions

### 3.1 Chrome glyphs

Launcher chrome uses direct Nerd Font glyph strings through `NerdGlyph`. The font is `appearance.font-family` / `font_family` (default `FiraCode Nerd Font`), weight `Font.Medium`, and size derived from the base font size or the configured search-glyph size. `NerdGlyph.codePoint()` decodes surrogate pairs for diagnostics; production rendering is a plain `Text` item.

`BottomBar.glyphFor()` selects the four navigation glyphs above. `iconFor()` keeps freedesktop-style names (`view-grid`, `star`, `view-history`, `system-shutdown`) only as diagnostic semantic names; `NavButton` renders `glyph`, not `iconName`.

`LauncherGrid` uses the chevron glyphs above for page changes. Page movement is horizontal-only; no glyph is rendered for vertical selection changes.

### 3.2 Application icons

`AppDelegate` resolves the desktop entry icon with `Quickshell.iconPath(name)` and creates an asynchronous, cached `Image` only in the fixed visible delegate. `Stats.noteIcon()` records ready/error outcomes. If no icon source is ready, a one-character text fallback is shown in the accent color.

This is a lazy, bounded path: no icon scan is performed at launcher startup, and icon loading does not block activation or query handling.

## 4. Topbar conventions

### 4.1 Module glyphs

Module icons are direct strings in their QML defaults, rendered by `StyledText` using `bar.font` / `font` (default `FiraCode Nerd Font`). Current defaults are:

| Module | State | Glyph code points |
| --- | --- | --- |
| Volume | muted / zero | `U+F0581` |
| Volume | low (1–20%) | `U+F057F` |
| Volume | medium (21–50%) | `U+F0580` |
| Volume | high (>50%) | `U+F057E` |
| Wi-Fi | disconnected or no signal | `U+F092F` |
| Wi-Fi | signal buckets | `U+F091F`, `U+F0922`, `U+F0925`, `U+F0928` |
| Battery | charging buckets | `U+F089C`, `U+F0086`, `U+F0087`, `U+F0088`, `U+F089D`, `U+F0089`, `U+F089E`, `U+F008A`, `U+F008B`, `U+F0085` |
| Battery | discharging buckets | `U+F007A`, `U+F007B`, `U+F007C`, `U+F007D`, `U+F007E`, `U+F007F`, `U+F0080`, `U+F0081`, `U+F0082`, `U+F0079` |

These are per-module defaults and can be overridden by module `options`. They are not centralized in sessiond. Module resolution remains `options[key] ?? parent style[key] ?? QML default`.

### 4.2 Window icon and resolver service

`WindowName` renders the focused application icon through `Quickshell.iconPath(Niri.focusedAppId, true)` when an app id is present; otherwise it uses `▣` (`U+25A3`). The icon is informational and does not own interaction state.

`services/Icons.qml` defines a config-driven resolver for names mapped to `glyph:`, `text:`, `file:`, or `theme:` candidates, with convention fallbacks for local files (`svg`, `png`, `webp`, `gif`) and `Quickshell.iconPath(name, true)`. Its font family comes from an optional configured `font-file` or `cfg.font` (default `Symbols Nerd Font`). No shipped module currently calls this resolver, and it is not a service other components depend on.

### 4.3 State semantics

- **muted** volume uses `color.fg.muted` and the muted glyph; it is distinct from zero volume only by the module's own state data.
- **unavailable** Wi-Fi uses the disconnected glyph; current behavior does not distinguish a genuinely absent network from a failed `nmcli` query.
- Low battery uses the error color token; there is no separate warning glyph series.
- Active/focused workspaces use color and fill, not a different icon set.

## 5. OSD conventions

The OSD has one content role: keyboard-layout notification. Its primary icon is a **built-in keyboard** drawn by Cairo from a rounded body, keys, and space bar, tinted by the configured accent and background colors. It is not a Nerd Font glyph and does not consult the system theme.

Optional `icon.path` may point to a local PNG or SVG. The loader:

- accepts regular files only;
- bounds input at 8 MiB and dimensions at 8192 px;
- rasterizes once at startup into the configured icon size;
- centers and preserves aspect ratio on a transparent surface;
- warns and falls back to the built-in drawing on any read, decode, size, or rasterization failure.

The OSD does not execute commands from icon configuration. It reads session-wide colour tokens from sessiond, but icon resolution remains local and independent of that transport.

## 6. Boundaries and Phase 1 review points

- Do not introduce a shared icon runtime or make sessiond part of icon resolution; it supplies colour tokens only.
- Do not require OSD to resolve freedesktop theme names; its local file-or-built-in contract is deliberately small.
- Keep launcher and topbar icon defaults independent even where both use FiraCode Nerd Font.
- Decide in Phase 1 whether the unused topbar `Icons` resolver should be wired to modules, simplified, or left as an optional extension point.
- Decide in Phase 1 how to distinguish unavailable service state from query failure without changing the current visual fallback silently.
