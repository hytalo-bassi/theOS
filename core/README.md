# Core

This directory is the boundary for shared, domain-neutral resources:
configuration schemas and session scripts that do not belong to `osd/`,
`shell/`, or `niri/`.

There are currently no shared schemas or session scripts. Component
configuration remains with its owner:

- `osd/config.example.yaml`
- `shell/topbar/config.yaml`
- `niri/*.kdl`

When a schema or script is used by more than one domain, place it here and
reference it explicitly from the owning components.
