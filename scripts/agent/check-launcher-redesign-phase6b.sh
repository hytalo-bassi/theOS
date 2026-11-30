#!/bin/sh
# Static source contract checks for the launcher keyboard and wheel redesign.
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

check_contract() {
    controller="$root/shell/launcher/services/Controller.qml"
    search="$root/shell/launcher/components/SearchField.qml"
    view="$root/shell/launcher/components/LauncherView.qml"
    grid="$root/shell/launcher/components/LauncherGrid.qml"
    shell="$root/shell/launcher/shell.qml"
    doc="$root/docs/design/launcher-redesign/phase6b-keyboard.md"
    readme="$root/README.md"
    arch="$root/docs/architecture.md"

    for token in \
        'signal searchBlurRequested()' \
        'signal pageNavigated(int direction)' \
        'property bool searchFocused' \
        'function moveHorizontal(delta: int): int' \
        'function moveVertical(delta: int): int' \
        'function movePage(delta: int): int' \
        'function escapeSearch(): string' \
        'function wheel(deltaX: real, deltaY: real, horizontal: bool): string' \
        'case "Down":' \
        'return "selected=" + root.moveVertical(1)' \
        'case "Right":' \
        'return "selected=" + root.moveHorizontal(1)' \
        'case "PageDown":' \
        'return "selected=" + root.movePage(1)' \
        'if (root.searchFocused && root.query !== "")' \
        'searchFocused='
    do
        must_grep "$token" "$controller"
    done

    for token in \
        'function blurInput()' \
        'onActiveFocusChanged: Controller.searchFocused = input.activeFocus' \
        'function onSearchBlurRequested()'
    do
        must_grep "$token" "$search"
    done

    for token in \
        'function blurInput()' \
        'onWheel: wheel =>' \
        'Controller.wheel(dx, dy, (wheel.modifiers & Qt.ShiftModifier) !== 0)' \
        'acceptedButtons: Qt.NoButton'
    do
        must_grep "$token" "$view"
    done

    for token in \
        'Math.floor(Math.max(0, Controller.selected) / limit) * limit' \
        'property int displayedPageStart: 0' \
        'pagePhase=' \
        'firstIndex='
    do
        must_grep "$token" "$grid"
    done

    for token in \
        'function wheel(deltaX: real, deltaY: real, horizontal: bool): string' \
        'function blur(): string'
    do
        must_grep "$token" "$shell"
    done

    for token in \
        'moveHorizontal' \
        'moveVertical' \
        'movePage' \
        'searchFocused' \
        'Controller.wheel' \
        'pageNavigated' \
        'displayedPageStart' \
        'no-duplicate-tail'
    do
        must_grep "$token" "$doc"
    done

    must_grep 'Escape' "$readme"
    must_grep 'mouse wheel' "$readme"
    must_grep 'moveHorizontal' "$arch"
    must_grep 'Controller.wheel' "$arch"

    echo 'PHASE6B_CONTRACT_OK'
}

case "${1:-}" in
    contract) check_contract ;;
    *)
        echo "usage: $0 contract" >&2
        exit 2
        ;;
esac
