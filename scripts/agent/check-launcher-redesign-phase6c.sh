#!/bin/sh
# Static source contract checks for the launcher animation phase.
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

check_contract() {
    config="$root/shell/launcher/services/Config.qml"
    controller="$root/shell/launcher/services/Controller.qml"
    view="$root/shell/launcher/components/LauncherView.qml"
    delegate="$root/shell/launcher/components/AppDelegate.qml"
    shell="$root/shell/launcher/shell.qml"
    doc="$root/docs/design/launcher-redesign/phase6c-animations.md"
    readme="$root/README.md"
    arch="$root/docs/architecture.md"

    must_grep 'property int animationDurationOverride: 0' "$config"
    must_grep 'readonly property int animationDuration: animationDurationOverride > 0' "$config"

    for token in \
        'property bool rendered: false' \
        'property real cardOpacity: 1' \
        'property bool transitionActive: false' \
        'exitAnimation.running' \
        'exitAnimation.stop()' \
        'exitAnimation.restart()' \
        'NumberAnimation {' \
        'onFinished:' \
        'root.rendered = false' \
        'Config.animationDuration > 0'
    do
        must_grep "$token" "$controller"
    done

    for token in \
        'property bool animationReady: false' \
        'PropertyAnimation {' \
        'resultsAnimation.restart()' \
        'animationReport(): string'
    do
        must_grep "$token" "$view"
    done

    for token in \
        'NumberAnimation {' \
        'appearAnimation.restart()' \
        'onEntryChanged:'
    do
        must_grep "$token" "$delegate"
    done

    for token in \
        'visible: Controller.rendered' \
        'opacity: Controller.cardOpacity' \
        'function animation(): string' \
        'function setAnimationDuration(value: int): string'
    do
        must_grep "$token" "$shell"
    done

    # Animations must be finite. A repeating animation would violate the
    # hidden-state efficiency requirement and the no-continuous-timers rule.
    if grep -Rqs 'repeat: true' "$root/shell/launcher"; then
        fail 'a repeating animation or timer exists in the launcher'
    fi

    for token in 'one-shot' 'windowVisible' 'cardOpacity' 'resultsActive'
    do
        must_grep "$token" "$doc"
    done
    must_grep 'mouse wheel' "$readme"
    must_grep 'transition' "$readme"
    must_grep 'exitAnimation' "$arch"
    must_grep 'resultsAnimation' "$arch"

    echo 'PHASE6C_CONTRACT_OK'
}

case "${1:-}" in
    contract) check_contract ;;
    *)
        echo "usage: $0 contract" >&2
        exit 2
        ;;
esac
