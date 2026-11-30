# Launcher visual redesign — Phase 6.a bottom navigation

## Scope

Phase 6.a replaces the small text-only bottom pills with uniform icon-and-label
navigation while keeping the existing view state, IPC, and lazy view lifecycle.
The bottom bar still consumes `content.bottom-actions`; no action is hardcoded
into the application grid.

## Reuse decision

The current topbar does not expose `IconButton`, `RoundedButton`, `Divider`, or
`PopupSurface` components. Its closest historical patterns are:

- `shell/topbar/components/Section.qml` — a spaced row of uniform slots;
- `shell/topbar/modules/Workspaces.qml` — a subtle active tile using the
  configured accent without a bright border;
- the historical `IconItem.qml` fallback chain, which showed that one small
  local component is preferable to copying a full style system;
- `shell/topbar/components/Tooltip.qml` — token-driven radius and motion, not
  copied here because this phase adds no bottom-bar animation.

Quickshell resolves `qs.components` relative to each config root, so the
launcher cannot import topbar-local components directly. This phase keeps the
narrow extraction in `shell/launcher/components/NavButton.qml` and adds
`shell/launcher/components/NerdGlyph.qml` for the actual glyph rendering. The
tile follows the same row and active-surface patterns and reads launcher design
tokens: `Config.accentColor`, `Config.foregroundColor`, `Config.fontFamily`,
`Config.fontSize`, and `Config.navRadius`.

This phase does not alter any topbar source file.

## Navigation contract

| Action | Label | Glyph name | Code point |
|---|---|---|---|
| `all` | All Applications | `nf-md-view-grid` | `U+F0570` |
| `favorites` | Favorites | `nf-md-star` | `U+F04CE` |
| `recent` | Recent | `nf-md-history` | `U+F02DA` |
| `power` | Power | `nf-md-power` | `U+F0425` |

The four glyphs are direct supplementary-plane code points from the installed
`FiraCode Nerd Font`, encoded in QML as surrogate pairs. The semantic icon names
remain in diagnostics for continuity, but no theme-image lookup is used for the
bottom buttons. Every button has uniform width and height, one shared gap, a
borderless rounded surface, and a single click path to `Controller.setView`.
The active entry uses a low-opacity accent wash with accent glyph and label;
hover uses a stronger neutral wash and idle uses a subtle one. The result count
stays right-aligned and muted.

Power remains independent: selecting it sets `Controller.view` and activates the
already-lazy `PowerView` loader. Power actions are not added to `Catalog`,
`LauncherGrid`, or any application delegate. Switching back to `all` restores
the grid without recreating the Power view.

## Diagnostics

`qs ipc call launcher bottom` reports action, label, semantic icon name, glyph
code point, glyph font, active state, surface colours, radius, geometry, and the
shared spacing. `layout` additionally reports `navSpacing`, `navHeight`, and
`navActive`, so ordering and overlap checks use rendered geometry rather than
assumptions. Native screenshot checks verify that all four glyphs are actually
painted with distinct pixel signatures.

## Verification

Criterion-level verification is defined in
`docs/verification/tasks/task-20261130-launcher-redesign-phase6a.yaml` and, for
the focused glyph visuals, in
`docs/verification/tasks/task-20261130-launcher-ux-navigation.yaml`. They cover
the bottom navigation contract, reuse decision, Power modularity, native
screenshot evidence, and Phase 5/full-launcher regression.
