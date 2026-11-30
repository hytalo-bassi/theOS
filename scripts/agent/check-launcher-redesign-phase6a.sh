#!/bin/sh
# Static reuse and source contract checks for the launcher bottom navigation.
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

must_not_grep() {
    if grep -Fq "$1" "$2"; then
        fail "unexpected text '$1' in $2"
    fi
}

check_reuse() {
    button="$root/shell/launcher/components/NavButton.qml"
    bar="$root/shell/launcher/components/BottomBar.qml"
    view="$root/shell/launcher/components/LauncherView.qml"
    shell="$root/shell/launcher/shell.qml"
    doc="$root/docs/design/launcher-redesign/phase6a-bottom-nav.md"
    readme="$root/README.md"
    arch="$root/docs/architecture.md"

    for token in \
        'required property string action' \
        'property string glyph' \
        'property string glyphFont' \
        'signal clicked()' \
        'NerdGlyph {' \
        'Config.accentColor' \
        'Config.foregroundColor' \
        'Config.fontFamily' \
        'Config.fontSize' \
        'Config.navRadius' \
        'function report(): string'
    do
        must_grep "$token" "$button"
    done

    for token in \
        'NavButton {' \
        'readonly property string navAction: modelData' \
        'Config.bottomActions' \
        'function labelFor(action: string): string' \
        'function glyphFor(action: string): string' \
        'String.fromCharCode(0xDB81, 0xDD70)' \
        'glyph: bar.glyphFor(wrapper.navAction)' \
        'Controller.setView(wrapper.navAction)' \
        'function report(): string' \
        'buttonWidth='
    do
        must_grep "$token" "$bar"
    done
    must_not_grep 'Qt.rgba(0.50, 0.78, 1.0, 0.24)' "$bar"
    must_not_grep 'Qt.rgba(0.20, 0.21, 0.24, 0.65)' "$bar"

    must_grep 'function bottomReport(): string' "$view"
    must_grep 'navSpacing=' "$view"
    must_grep 'navActive=' "$view"
    must_grep 'function bottom(): string' "$shell"

    for token in \
        'Phase 6.a' \
        'Section.qml' \
        'Workspaces.qml' \
        'IconItem.qml' \
        'NavButton.qml' \
        'NerdGlyph.qml' \
        'U+F0570' \
        'U+F04CE' \
        'U+F02DA' \
        'U+F0425' \
        'does not alter any topbar source file'
    do
        must_grep "$token" "$doc"
    done

    must_grep 'All Applications' "$readme"
    must_grep 'bottom navigation' "$readme"
    must_grep 'NavButton' "$arch"
    must_grep 'PowerView' "$arch"

    echo 'PHASE6A_REUSE_OK'
}

case "${1:-}" in
    reuse) check_reuse ;;
    *)
        echo "usage: $0 reuse" >&2
        exit 2
        ;;
esac
