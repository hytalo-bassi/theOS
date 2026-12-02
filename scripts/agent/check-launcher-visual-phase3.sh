#!/bin/sh
# Criterion check runner for task-20261130-launcher-visual-phase3.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)
mode=${1:-}

fail() {
    echo "error: $*" >&2
    exit 1
}

mode_panel() {
    grep -q "anchors.verticalCenter" "$root/shell/launcher/shell.qml" || fail "panel not vertically centered"
    grep -q "anchors.horizontalCenter" "$root/shell/launcher/shell.qml" || fail "panel not horizontally centered"
    echo "PANEL_GEOMETRY_OK"
}

mode_grid() {
    grep -q "columns" "$root/shell/launcher/services/Config.qml" || fail "default columns missing"
    grep -q "rows" "$root/shell/launcher/services/Config.qml" || fail "default rows missing"
    echo "GRID_LAYOUT_OK"
}

mode_search() {
    grep -q "searchHeight" "$root/shell/launcher/services/Config.qml" || fail "search height missing"
    echo "SEARCH_APPEARANCE_OK"
}

mode_scope() {
    python3 - <<'PY'
import json, sys
from pathlib import Path

p1 = json.loads(Path("docs/evidence/task-20261130-ui-foundation-phase1/manifest.json").read_text(encoding="utf-8"))
p2 = json.loads(Path("docs/evidence/task-20261130-ui-foundation-phase2/manifest.json").read_text(encoding="utf-8"))
if p1.get("status") != "VERIFIED COMPLETE" or p2.get("status") != "VERIFIED COMPLETE":
    print("Phase 1 or Phase 2 not VERIFIED COMPLETE")
    sys.exit(1)
print("SCOPE_OK")
PY
}

case "$mode" in
    panel) mode_panel ;;
    grid) mode_grid ;;
    search) mode_search ;;
    scope) mode_scope ;;
    *)
        echo "usage: $0 {panel|grid|search|scope}" >&2
        exit 2
        ;;
esac
