#!/bin/sh
# Static configuration-contract checks for the launcher search redesign.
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
keys = schema["keys"]
expected = {
    "search_height": {"type": "int", "default": 52, "min": 32, "max": 96},
    "font_family": {
        "type": "string",
        "default": "FiraCode Nerd Font",
        "min_length": 1,
        "max_length": 64,
    },
}
for name, fields in expected.items():
    if name not in keys:
        raise SystemExit(f"missing schema key {name}")
    for field, value in fields.items():
        if keys[name].get(field) != value:
            raise SystemExit(
                f"schema key {name}.{field}: expected {value!r}, got {keys[name].get(field)!r}"
            )
    if keys[name].get("writable") is not True:
        raise SystemExit(f"schema key {name} is not writable")
print("schema keys ok")
PY

    config="$root/shell/launcher/config.yaml"
    for token in 'search-height: 52' 'font-family: "FiraCode Nerd Font"'; do
        must_grep "$token" "$config"
    done

    qml="$root/shell/launcher/services/Config.qml"
    for token in \
        '"search-height": 52' \
        '"font-family": "FiraCode Nerd Font"' \
        'merged.appearance["search-height"] = integer' \
        'merged.appearance["font-family"] = text' \
        'readonly property int searchHeight' \
        'readonly property string fontFamily'
    do
        must_grep "$token" "$qml"
    done

    bridge="$root/shell/launcher/services/SessionConfig.qml"
    for token in \
        'search_height: "appearance.search-height"' \
        'font_family: "appearance.font-family"' \
        'case "search_height":' \
        'case "font_family":'
    do
        must_grep "$token" "$bridge"
    done

    search="$root/shell/launcher/components/SearchField.qml"
    for token in \
        'Search applications...' \
        'function focusInput()' \
        'function searchReport()' \
        'input.forceActiveFocus()' \
        'Config.accentColor' \
        'Config.fontFamily' \
        'Controller.setQuery(text)' \
        'Controller.handleKey(name)' \
        'onQueryChanged'
    do
        must_grep "$token" "$search"
    done

    view="$root/shell/launcher/components/LauncherView.qml"
    must_grep 'height: Config.searchHeight' "$view"

    for doc in "$root/README.md" "$root/docs/architecture.md"; do
        for token in search_height font_family; do
            must_grep "$token" "$doc"
        done
    done

    echo 'PHASE3_SCHEMA_OK'
}

case "${1:-}" in
    schema) check_schema ;;
    *)
        echo "usage: $0 schema" >&2
        exit 2
        ;;
esac
