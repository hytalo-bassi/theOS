#!/bin/sh
# Static source contract checks for launcher/topbar visual-language alignment.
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

check_tokens() {
    config="$root/shell/launcher/services/Config.qml"
    topbar_config="$root/shell/topbar/services/Config.qml"
    doc="$root/docs/design/launcher-redesign/phase7-visual-language.md"
    readme="$root/README.md"
    arch="$root/docs/architecture.md"

    for token in \
        'readonly property real idleOpacity: data.visual["idle-opacity"]' \
        'readonly property real hoverOpacity: data.visual["hover-opacity"]' \
        'readonly property real selectedOpacity: data.visual["selected-opacity"]' \
        'readonly property real dividerOpacity: data.visual["divider-opacity"]' \
        'readonly property color tileIdleSurface: data.visual["tile-idle-surface"]' \
        'readonly property color tileHoverSurface: data.visual["tile-hover-surface"]' \
        'readonly property int navGap: Math.max(6, Math.min(12, gridSpacing + 2))' \
        'readonly property int navRadius: Math.max(6, Math.min(12, Math.round(cornerRadius * 0.5)))' \
        '" navGap="' \
        '" tileIdle="' \
        '" focusBar="'
    do
        must_grep "$token" "$config"
    done

    # Topbar defaults must remain untouched; only the launcher consumes the
    # aligned token layer.
    must_grep '"#cccccc"' "$topbar_config"
    must_grep '"#d0d0d0"' "$topbar_config"
    must_grep 'readonly property string font: data.bar?.font ?? ""' "$topbar_config"

    for token in 'FiraCode Nerd Font' '#cccccc' '#d0d0d0' 'idleOpacity' 'tileIdle'
    do
        must_grep "$token" "$doc"
    done
    must_grep 'visual language' "$readme"
    must_grep 'token layer' "$arch"

    echo 'PHASE7_TOKENS_OK'
}

check_style() {
    components="$root/shell/launcher/components"
    views="$root/shell/launcher/views"

    for dir in "$components" "$views"; do
        if grep -RqsE '#[0-9a-fA-F]{3,8}' "$dir"; then
            fail "a launcher source under $dir contains a literal hex colour"
        fi
        if grep -Rqs 'Qt.rgba(' "$dir"; then
            fail "a launcher source under $dir contains a private rgba surface"
        fi
        if grep -RqsE '(opacity|from): 0\.[0-9]+|\? 0\.[0-9]+|: 0\.[0-9]+' "$dir"; then
            fail "a launcher source under $dir contains a fixed state opacity"
        fi
    done

    for file in LauncherView SearchField LauncherGrid AppDelegate NavButton BottomBar; do
        [ -f "$components/$file.qml" ] || fail "missing $file.qml"
    done

    must_grep 'Config.dividerOpacity' "$components/LauncherView.qml"
    must_grep 'Config.inputSurfaceOpacity' "$components/SearchField.qml"
    must_grep 'Config.tileIdleSurface' "$components/AppDelegate.qml"
    must_grep 'Config.navIconGap' "$components/NavButton.qml"
    must_grep 'Config.navGap' "$components/BottomBar.qml"

    echo 'PHASE7_STYLE_OK'
}

case "${1:-}" in
    tokens) check_tokens ;;
    style) check_style ;;
    *)
        echo "usage: $0 tokens|style" >&2
        exit 2
        ;;
esac
