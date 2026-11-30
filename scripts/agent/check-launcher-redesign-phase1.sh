#!/bin/sh
# Criterion checks for task-20261129-launcher-redesign-phase1.
#
# Phase 1 is an inspection phase. These checks verify that the written report
# covers every requested area, that no application source was changed, and
# that a real native-Wayland visual baseline was captured with artifacts.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)
report="$root/docs/design/launcher-redesign/phase1-inspection.md"
baseline="$root/docs/design/launcher-redesign/baseline"
task=task-20261129-launcher-redesign-phase1

fail() {
    echo "error: $*" >&2
    exit 1
}

must_grep() {
    grep -Fq "$1" "$2" || fail "missing expected text '$1' in $2"
}

check_sections() {
    [ -f "$report" ] || fail "missing Phase 1 report: $report"
    for section in \
        '2.1 Root, window, and lifecycle' \
        '2.2 Search field' \
        '2.3 Application grid and delegates' \
        '2.4 Bottom navigation' \
        '2.5 Favorites, Recent, Power' \
        '2.6 Launcher configuration' \
        '2.7 Topbar implementation and visual language' \
        '2.8 Existing design-system gaps' \
        '3. Reuse decisions for the redesign' \
        '4. Constraints for later phases' \
        '5. Baseline evidence and its limits'
    do
        must_grep "$section" "$report"
    done
    for path in \
        'shell/launcher/shell.qml' \
        'shell/launcher/components/SearchField.qml' \
        'shell/launcher/components/LauncherGrid.qml' \
        'shell/launcher/components/AppDelegate.qml' \
        'shell/launcher/components/BottomBar.qml' \
        'shell/launcher/views/FavoritesView.qml' \
        'shell/launcher/views/RecentView.qml' \
        'shell/launcher/views/PowerView.qml' \
        'shell/launcher/services/Config.qml' \
        'shell/launcher/services/SessionConfig.qml' \
        'sessiond/schemas/config.launcher.json' \
        'shell/topbar/shell.qml' \
        'shell/topbar/components/Tooltip.qml' \
        'shell/topbar/components/StyledText.qml' \
        'shell/topbar/services/Icons.qml'
    do
        must_grep "$path" "$report"
    done
}

check_report() {
    check_sections
    must_grep 'FiraCode Nerd Font' "$report"
    must_grep '#d0d0d0' "$report"
    must_grep '#7fc8ff' "$report"
    echo 'PHASE1_REPORT_OK'
}

check_reuse_map() {
    check_sections
    for token in \
        'components/StyledText.qml' \
        'components/Tooltip.qml' \
        'services/Icons.qml' \
        'IconItem.qml' \
        'components/Section.qml' \
        'LauncherGrid.qml fixed viewport' \
        'median activation under 100 ms' \
        'installed into **both** config roots'
    do
        must_grep "$token" "$report"
    done
    echo 'PHASE1_REUSE_MAP_OK'
}

check_source_immutable() {
    if ! git -C "$root" diff --quiet HEAD -- shell/launcher shell/topbar; then
        git -C "$root" diff --stat HEAD -- shell/launcher shell/topbar >&2
        fail 'launcher or topbar source changed during Phase 1'
    fi
    untracked=$(git -C "$root" ls-files --others --exclude-standard -- shell/launcher shell/topbar)
    if [ -n "$untracked" ]; then
        printf '%s\n' "$untracked" >&2
        fail 'untracked launcher or topbar source found during Phase 1'
    fi
    echo 'PHASE1_SOURCE_IMMUTABLE_OK'
}

check_visual_baseline() {
    hidden="$baseline/hidden.png"
    visible="$baseline/visible.png"
    log="$baseline/runtime.log"
    for file in "$hidden" "$visible" "$log"; do
        [ -f "$file" ] || fail "missing baseline artifact: $file"
    done
    for file in "$hidden" "$visible"; do
        case "$(dd if="$file" bs=8 count=1 2>/dev/null)" in
            *PNG*) ;;
            *) fail "not a PNG file: $file" ;;
        esac
        identify -format '%wx%h' "$file" 2>/dev/null || fail "unreadable PNG: $file"
        size=$(identify -format '%wx%h' "$file")
        [ "$size" = '1366x768' ] || fail "unexpected screenshot size $size for $file"
    done

    difference=$(compare -metric AE "$hidden" "$visible" null: 2>&1 || true)
    difference=${difference%%.*}
    case "$difference" in
        ''|*[!0-9]*) fail "cannot compute screenshot difference: $difference" ;;
    esac
    [ "$difference" -gt 10000 ] || fail "hidden and visible screenshots differ by only $difference pixels"

    for token in \
        'windowVisible=false' \
        'windowVisible=true' \
        'Namespace: "launcher"' \
        'show: shown' \
        'hide: hidden' \
        'visible: false' \
        'config=sessiond/sessiond-invalid-config'
    do
        must_grep "$token" "$log"
    done

    head=$(git -C "$root" rev-parse HEAD)
    must_grep "head=$head" "$log"

    artifacts="$root/docs/evidence/$task/criteria/crit-visual-baseline/artifacts"
    mkdir -p "$artifacts"
    cp "$hidden" "$artifacts/hidden.png"
    cp "$visible" "$artifacts/visible.png"
    cp "$log" "$artifacts/runtime.log"
    printf 'screenshots=%s:%s pixels=%s\n' "$(identify -format '%wx%h' "$hidden")" \
        "$(identify -format '%wx%h' "$visible")" "$difference"
    echo 'PHASE1_VISUAL_BASELINE_OK'
}

case "${1:-}" in
    report) check_report ;;
    reuse) check_reuse_map ;;
    source-immutable) check_source_immutable ;;
    visual-baseline) check_visual_baseline ;;
    *)
        echo "usage: $0 report|reuse|source-immutable|visual-baseline" >&2
        exit 2
        ;;
esac
