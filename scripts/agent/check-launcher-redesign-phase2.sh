#!/bin/sh
# Static configuration-contract checks for the launcher popup redesign.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)

fail() {
    echo "error: $*" >&2
    exit 1
}

must_grep() {
    grep -Fq "$1" "$2" || fail "missing expected text '$1' in $2"
}

check_schema() {
    python3 - "$root/sessiond/schemas/config.launcher.json" <<'PY'
import json
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as handle:
    schema = json.load(handle)
keys = schema["keys"]
expected = {
    "border_color": {"type": "string", "default": "#2f3642"},
    "border_width": {"type": "int", "default": 1, "min": 0, "max": 8},
    "panel_padding": {"type": "int", "default": 20, "min": 8, "max": 48},
    "panel_width": {"type": "int", "default": 760, "min": 480, "max": 1920},
    "panel_height": {"type": "int", "default": 540, "min": 360, "max": 1080},
    "panel_top_margin": {"type": "int", "default": 96, "min": 0, "max": 400},
}
for name, fields in expected.items():
    if name not in keys:
        raise SystemExit(f"missing schema key {name}")
    for field, value in fields.items():
        if keys[name].get(field) != value:
            raise SystemExit(f"schema key {name}.{field}: expected {value!r}, got {keys[name].get(field)!r}")
    if keys[name].get("writable") is not True:
        raise SystemExit(f"schema key {name} is not writable")
print("schema keys ok")
PY

    config="$root/shell/launcher/config.yaml"
    for token in \
        'border-color: "#2f3642"' \
        'border-width: 1' \
        'panel-padding: 20' \
        'window:' \
        'width: 760' \
        'height: 540' \
        'top-margin: 96' \
        'opacity: 0.92' \
        'corner-radius: 20'
    do
        must_grep "$token" "$config"
    done

    qml="$root/shell/launcher/services/Config.qml"
    for token in \
        '"border-color": "#2f3642"' \
        '"border-width": 1' \
        '"panel-padding": 20' \
        'window: {' \
        'readonly property string borderColor' \
        'readonly property int borderWidth' \
        'readonly property int panelPadding' \
        'readonly property int panelWidth' \
        'readonly property int panelHeight' \
        'readonly property int panelTopMargin' \
        'merged.window.width = integer'
    do
        must_grep "$token" "$qml"
    done

    bridge="$root/shell/launcher/services/SessionConfig.qml"
    for token in \
        'border_color: "appearance.border-color"' \
        'border_width: "appearance.border-width"' \
        'panel_padding: "appearance.panel-padding"' \
        'panel_width: "window.width"' \
        'panel_height: "window.height"' \
        'panel_top_margin: "window.top-margin"'
    do
        must_grep "$token" "$bridge"
    done

    for doc in "$root/README.md" "$root/docs/architecture.md"; do
        for token in panel_width border_color panel_padding panel_top_margin; do
            must_grep "$token" "$doc"
        done
    done

    echo 'PHASE2_SCHEMA_OK'
}

case "${1:-}" in
    schema) check_schema ;;
    *)
        echo "usage: $0 schema" >&2
        exit 2
        ;;
esac
