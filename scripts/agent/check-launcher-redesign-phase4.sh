#!/bin/sh
# Static configuration/source contract checks for the launcher grid redesign.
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
key = schema["keys"].get("icon_size")
expected = {"type": "int", "default": 52, "min": 16, "max": 128, "writable": True}
if key is None:
    raise SystemExit("missing schema key icon_size")
for field, value in expected.items():
    if key.get(field) != value:
        raise SystemExit(f"icon_size.{field}: expected {value!r}, got {key.get(field)!r}")
print("schema key ok")
PY

    config="$root/shell/launcher/config.yaml"
    must_grep 'icon-size: 52' "$config"

    qml="$root/shell/launcher/services/Config.qml"
    for token in \
        '"icon-size": 52' \
        'readonly property int gridSpacing' \
        'readonly property int tileRadius' \
        'readonly property int gridCellHeight: iconSize + 52' \
        'cellHeight=" + root.gridCellHeight'
    do
        must_grep "$token" "$qml"
    done

    delegate="$root/shell/launcher/components/AppDelegate.qml"
    for token in \
        'function delegateReport()' \
        'readonly property bool selected' \
        'readonly property bool hovered' \
        'readonly property bool keyboardFocused' \
        'readonly property int nameGap: Config.nameGap' \
        'asynchronous: true' \
        'cache: true' \
        'hoverEnabled: true' \
        'mouse.containsMouse' \
        'Controller.select(itemIndex, "pointer")' \
        'anchors.top: iconArea.bottom' \
        'horizontalAlignment: Text.AlignHCenter' \
        'elide: Text.ElideRight' \
        'maximumLineCount: 1' \
        'wrapMode: Text.NoWrap' \
        'font.family: Config.fontFamily' \
        'opacity: root.selected ? Config.tileSelectedOpacity : 0' \
        'border.color: selected ? Config.accentColor' \
        'id: focusBar'
    do
        must_grep "$token" "$delegate"
    done

    grid="$root/shell/launcher/components/LauncherGrid.qml"
    for token in \
        'function capacity()' \
        'function gridReport()' \
        'id: viewport' \
        'model: viewportModel' \
        'readonly property real cellHeight: Config.effectiveCellHeight' \
        'delegate: AppDelegate' \
        'function onIconSizeChanged()'
    do
        must_grep "$token" "$grid"
    done

    controller="$root/shell/launcher/services/Controller.qml"
    for token in \
        'property string selectionSource' \
        'function assignSelection(index: int, source, updateAnchor: bool)' \
        'function select(index, source)' \
        'source === "pointer" ? "pointer"'
    do
        must_grep "$token" "$controller"
    done

    shell="$root/shell/launcher/shell.qml"
    must_grep 'function grid(): string' "$shell"

    for view in FavoritesView.qml RecentView.qml; do
        must_grep 'cellHeight: Config.gridCellHeight' \
            "$root/shell/launcher/views/$view"
        must_grep 'itemIndex: index' "$root/shell/launcher/views/$view"
    done

    readme="$root/README.md"
    for token in 'icon-size: 52' 'asynchronous icon' 'Pointer hover' 'keyboard'; do
        must_grep "$token" "$readme"
    done

    arch="$root/docs/architecture.md"
    for token in 'icon-size + 52' 'selectionSource' 'Image.asynchronous' 'elided name'; do
        must_grep "$token" "$arch"
    done

    echo 'PHASE4_SCHEMA_OK'
}

case "${1:-}" in
    schema) check_schema ;;
    *)
        echo "usage: $0 schema" >&2
        exit 2
        ;;
esac
