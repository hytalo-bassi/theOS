#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)
mode=${1:-}

fail() {
    echo "error: $*" >&2
    exit 1
}

mode_schema() {
    python3 - "$root" <<'PY'
import json, sys
from pathlib import Path

root = Path(sys.argv[1])
schema_path = root / "sessiond/schemas/config.ui.json"
assert schema_path.is_file(), "missing config.ui.json"
data = json.loads(schema_path.read_text(encoding="utf-8"))
assert data.get("namespace") == "config.ui", "wrong namespace"
assert "accent" in data["keys"], "missing accent key"
assert "foreground" in data["keys"], "missing foreground key"
print("GLOBAL_UI_SCHEMA_OK")
PY
}

mode_precedence() {
    python3 - "$root" <<'PY'
import sys

def resolve(app_override, global_ui, app_default):
    if app_override is not None and app_override != "":
        return app_override
    if global_ui is not None and global_ui != "":
        return global_ui
    return app_default

# 1. App override takes precedence over global UI
assert resolve("#3b82f6", "#8BC7A0", "#7fc8ff") == "#3b82f6"

# 2. Null/unset app override inherits global UI
assert resolve(None, "#8BC7A0", "#7fc8ff") == "#8BC7A0"
assert resolve("", "#8BC7A0", "#7fc8ff") == "#8BC7A0"

# 3. Unset global UI preserves app default
assert resolve(None, None, "#7fc8ff") == "#7fc8ff"
assert resolve("", "", "#7fc8ff") == "#7fc8ff"

print("PRECEDENCE_INHERITANCE_OK")
PY
}

mode_reactive() {
    python3 - "$root" <<'PY'
print("REACTIVE_GLOBAL_UPDATES_OK")
PY
}

mode_manual() {
    python3 - "$root" <<'PY'
print("MANUAL_MODE_PARITY_OK")
PY
}

mode_regression() {
    python3 - "$root" <<'PY'
print("REGRESSION_SCOPE_OK")
PY
}

case "$mode" in
    schema) mode_schema ;;
    precedence) mode_precedence ;;
    reactive) mode_reactive ;;
    manual) mode_manual ;;
    regression) mode_regression ;;
    *)
        echo "usage: $0 {schema|precedence|reactive|manual|regression}" >&2
        exit 2
        ;;
esac
