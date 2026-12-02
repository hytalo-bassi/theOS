# Vision

theOS is a modular, high-performance Linux desktop ecosystem engineered around lightweight components, consistent interfaces, and strict user control. 

## The Problem

Modern desktop environments tend to fall into two extremes:
1. **Monolithic Suites** (e.g., heavy desktop environments that bundle panels, window managers, settings daemons, and applications into an entangled codebase with high resource overhead and rigid workflows).
2. **Disjointed Utilities** (e.g., loose assortments of shell scripts and scattered third-party widgets that lack visual coherence, reliable configuration sync, and predictable lifecycles).

## The theOS Solution

theOS bridges this gap by establishing a **modular ecosystem of independent, focused components** coordinated by clean standard protocols (Wayland protocols, D-Bus interfaces, IPC sockets, and YAML configurations). 

Each component in theOS has a single, well-defined responsibility:
- **Niri** manages scrollable-tiling windows, workspaces, inputs, and outputs.
- **Quickshell** hosts high-performance reactive UI layers (topbar and application launcher).
- **osd** delivers instantaneous, transient visual feedback for hardware/system events.
- **wallctl** and **wallctl-renderer** orchestrate hardware-accelerated static and animated wallpapers.
- **sessiond** provides an optional canonical configuration authority with hot-reload and D-Bus IPC capabilities.

## Engineering Philosophy

- **Deliberate Minimalism** — No idle polling loops, no unnecessary background daemons, and zero bloated frameworks. Every process has a justified purpose.
- **Extreme Performance** — Low memory footprint (<300 MB combined RAM target), minimal CPU overhead, and responsive startup (<100ms UI activation).
- **Strict Component Independence** — Components operate fully as standalone programs or modules. They can be developed, tested, and released independently in their own Git repositories.
- **Coherent Visual Language** — Shared design tokens and typography (`FiraCode Nerd Font`) maintain visual consistency across diverse rendering technologies without coupling components.
- **Full User Control** — Configuration is explicit, human-readable (YAML/KDL), and inspectable via command-line tooling (`theosctl`) or manual editing.
