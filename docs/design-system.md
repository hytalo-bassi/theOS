# Design System & Visual Identity

theOS maintains a coherent visual language across all independent components through shared design tokens and styling rules.

## Design Philosophy
- **Restraint & Clarity**: Interfaces prioritize readability and functional hierarchy over decorative clutter.
- **Unified Tokens**: Shared visual properties are defined centrally (`docs/design/tokens.json`) and consumed across renderers (QML, Cairo, Rust).

## Key Visual Specifications
- **Typography**: `FiraCode Nerd Font` is the standard monospace family for all UI elements, topbar modules, and the launcher.
- **Color System**: Session-wide accent and foreground colors (`config.ui`) ensure consistent visual branding across topbar, launcher, and notifications.
- **Spacing & Radii**: Standardized padding, margins, and corner radii create a uniform geometric rhythm.
- **States**: Clear hover, active, and focus states with restrained opacity transitions.
