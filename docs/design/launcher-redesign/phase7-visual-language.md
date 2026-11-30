# Launcher visual redesign — Phase 7 shared visual language

## Goal

Make the launcher and topbar read as one desktop language without changing
topbar behaviour or appearance. The topbar keeps its own config root, modules,
and IPC; the launcher consumes a named token layer in `Config.qml` that mirrors
the topbar's defaults where they already agree.

## Token alignment

| Concern | Topbar default | Launcher token/default | Note |
|---|---|---|---|
| Font family | `FiraCode Nerd Font` (`bar.font`) | `appearance.font-family` = `FiraCode Nerd Font` | Same default, separate config namespaces |
| Font size | `13` (`style.font-size`) | `appearance.font-size` = `13` | Search text is `fontSize + 3`; module labels use `fontSize` |
| Foreground | `#cccccc` | `foregroundColor` = `#cccccc` | Same neutral text colour |
| Accent | `#d0d0d0` | `accentColor` = `#7fc8ff` | Launcher keeps its selection accent; only the value differs, not the role |
| Bar/card surface | `#202020` | `backgroundColor` = `#181b22` | Launcher is a floating translucent card; topbar is a solid bar |
| Rounded surface | tooltip radius `8` | nav radius `10`, tile radius `12`, card radius `20` | One proportional radius scale instead of unrelated constants |
| Spacing | section gap `8` | `sectionGap` `8`, `navGap` `7`, `sectionSpacing` `10` | Same rhythm, adapted to a larger popup |
| Hover/active | workspace fill / tooltip | `hoverOpacity` `0.12`, `selectedOpacity` `0.18`, `idleOpacity` `0.06` | Explicit state vocabulary shared by tiles and nav buttons |
| Divider | none in topbar | `dividerOpacity` `0.55` with `borderColor` | Launcher-only separation; uses the same border token |

No topbar source file is modified. `NavButton.qml` remains launcher-local
because Quickshell component imports are config-root relative, but it now reads
the same named tokens as every other launcher component instead of private
literals.

## Component reuse and state semantics

- `SearchField` reads `inputSurfaceOpacity`, `focusRingOpacity`,
  `glyphIdleOpacity`, `mutedOpacity`, and `fontSize` from `Config`.
- `AppDelegate` reads `tileIdleSurface`, `tileHoverSurface`, `tileIdleBorder`,
  `focusBarWidth/Height/Opacity`, and `nameGap` from `Config`.
- `NavButton` reads `navRadius`, `navIconGap`, and the idle/hover/selected
  opacity tokens, so its states use the same vocabulary as grid selection.
- `LauncherView` and `BottomBar` read `sectionGap`, `sectionSpacing`,
  `dividerOpacity`, `navGap`, `navHeight`, and `navAreaHeight`.

`Config.report()` exposes the derived token values so a runtime criterion can
verify that all four areas agree. The static check rejects literal hex colours,
`Qt.rgba` fills, and fixed state opacities in launcher components, keeping
future changes inside the token layer.
