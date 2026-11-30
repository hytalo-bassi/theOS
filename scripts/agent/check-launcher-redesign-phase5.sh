#!/bin/sh
# Static configuration/source contract checks for the configurable grid layout.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)

fail() {
    echo "error: $* " >&2
    exit 1
}

must_grep() {
    grep -Fq "$1" "$2" || fail "missing expected text '$1' in $2"
}

check_schema() {
    python3 - "$root/sessiond/schemas/config.launcher.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    schema = json.load(handle)

expected = {
    "grid_spacing": {"type": "int", "default": 5, "min": 0, "max": 32, "writable": True},
    "horizontal_spacing": {"type": "int", "default": 0, "min": 0, "max": 32, "writable": True},
    "vertical_spacing": {"type": "int", "default": 0, "min": 0, "max": 32, "writable": True},
    "cell_width": {"type": "int", "default": 0, "min": 0, "max": 512, "writable": True},
    "cell_height": {"type": "int", "default": 0, "min": 0, "max": 512, "writable": True},
    "auto_height": {"type": "bool", "default": True, "writable": True},
    "rows": {"type": "int", "default": 3, "min": 1, "max": 8, "writable": True},
    "max_visible": {"type": "int", "default": 0, "min": 0, "max": 500, "writable": True},
}
for name, fields in expected.items():
    key = schema["keys"].get(name)
    if key is None:
        raise SystemExit(f"missing schema key {name}")
    for field, value in fields.items():
        if key.get(field) != value:
            raise SystemExit(f"{name}.{field}: expected {value!r}, got {key.get(field)!r}")
print("phase5 schema keys ok")
PY

    config="$root/shell/launcher/config.yaml"
    for token in \
        'grid-spacing: 5' \
        'horizontal-spacing: 0' \
        'vertical-spacing: 0' \
        'cell-width: 0' \
        'cell-height: 0' \
        'auto-height: true' \
        'rows: 3' \
        'max-visible: 0'
    do
        must_grep "$token" "$config"
    done

    qml="$root/shell/launcher/services/Config.qml"
    for token in \
        '"grid-spacing": 5' \
        '"horizontal-spacing": 0' \
        '"vertical-spacing": 0' \
        '"cell-width": 0' \
        '"cell-height": 0' \
        '"auto-height": true' \
        'rows: 3' \
        '"max-visible": 0' \
        'readonly property int horizontalSpacing' \
        'readonly property int verticalSpacing' \
        'readonly property int effectiveCellHeight' \
        'readonly property int effectiveColumns' \
        'readonly property int effectiveMaxVisible' \
        '(configuredRows - defaultRows) * effectiveCellHeight'
    do
        must_grep "$token" "$qml"
    done

    bridge="$root/shell/launcher/services/SessionConfig.qml"
    for token in \
        'grid_spacing: "appearance.grid-spacing"' \
        'horizontal_spacing: "appearance.horizontal-spacing"' \
        'vertical_spacing: "appearance.vertical-spacing"' \
        'cell_width: "appearance.cell-width"' \
        'cell_height: "appearance.cell-height"' \
        'auto_height: "window.auto-height"' \
        'rows: "content.rows"' \
        'max_visible: "content.max-visible"' \
        'case "rows"' \
        'case "max_visible"' \
        'case "auto_height"'
    do
        must_grep "$token" "$bridge"
    done

    delegate="$root/shell/launcher/components/AppDelegate.qml"
    for token in 'Config.horizontalSpacing' 'Config.verticalSpacing' 'hSpacing=' 'vSpacing='; do
        must_grep "$token" "$delegate"
    done

    grid="$root/shell/launcher/components/LauncherGrid.qml"
    for token in \
        'function visibleRows()' \
        'Config.configuredRows' \
        'Config.effectiveColumns' \
        'Config.effectiveMaxVisible' \
        'gridArea.gridOffset' \
        'cellWidthOverride=' \
        'autoHeight=' \
        'onConfiguredRowsChanged()'
    do
        must_grep "$token" "$grid"
    done

    view="$root/shell/launcher/components/LauncherView.qml"
    must_grep 'bottomBottom=' "$view"
    must_grep 'gridBottom=' "$view"

    shell="$root/shell/launcher/shell.qml"
    for token in 'configuredRows=' 'autoHeight=' 'cardBottom='; do
        must_grep "$token" "$shell"
    done

    readme="$root/README.md"
    for token in \
        'grid-spacing' \
        'horizontal-spacing' \
        'vertical-spacing' \
        'cell-width' \
        'cell-height' \
        'max-visible' \
        'auto-height' \
        'rows'
    do
        must_grep "$token" "$readme"
    done

    arch="$root/docs/architecture.md"
    for token in 'effectiveColumns' 'effectiveMaxVisible' 'configuredRows' 'auto-height'; do
        must_grep "$token" "$arch"
    done

    echo 'PHASE5_SCHEMA_OK'
}

case "${1:-}" in
    schema) check_schema ;;
    *)
        echo "usage: $0 schema" >&2
        exit 2
        ;;
esac
