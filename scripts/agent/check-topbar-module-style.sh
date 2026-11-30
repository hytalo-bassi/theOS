#!/bin/sh
# Criterion checks for task-20261128-topbar-module-style.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)
mode=${1:-}

fail() {
    echo "error: $*" >&2
    exit 1
}

must_grep() {
    grep -Fq "$1" "$2" || fail "missing expected text '$1' in $2"
}

must_match() {
    grep -Eq "$1" "$2" || fail "missing pattern '$1' in $2"
}

find_bindir() {
    if [ -x "$root/sessiond/target/debug/theos-sessiond" ] \
        && [ -x "$root/sessiond/target/debug/theosctl" ]; then
        printf '%s\n' "$root/sessiond/target/debug"
    elif [ -x "$root/sessiond/target/release/theos-sessiond" ] \
        && [ -x "$root/sessiond/target/release/theosctl" ]; then
        printf '%s\n' "$root/sessiond/target/release"
    else
        fail "built theos-sessiond and theosctl binaries are required"
    fi
}

json_value() {
    python3 -c '
import json, sys
print(json.dumps(json.load(sys.stdin)[sys.argv[1]], sort_keys=True, separators=(",", ":")))
' "$1"
}

expect_value() {
    path=$1
    field=$2
    expected=$3
    actual=$(theosctl get "$path" --json | json_value "$field")
    if [ "$actual" != "$expected" ]; then
        fail "$path: expected $expected, got $actual"
    fi
}

wait_for_file_text() {
    file=$1
    text=$2
    limit=$3
    i=0
    while ! grep -Fq "$text" "$file" 2>/dev/null; do
        i=$((i + 1))
        if [ "$i" -gt "$limit" ]; then
            fail "timed out waiting for '$text' in $file"
        fi
        sleep 0.1
    done
}

write_manual_config() {
    file=$1
    variant=$2
    mkdir -p "$(dirname "$file")"
    cat > "$file" <<'EOF'
configuration:
  source: manual
left: [window-name]
center: [workspaces]
right: [wifi, volume, battery, clock]
EOF
    if [ "$variant" = override ] || [ "$variant" = precedence ]; then
        cat >> "$file" <<'EOF'
style:
  foreground: "#123456"
  accent: "#654321"
  font-size: 17
  tooltip-bg: "#111111"
  tooltip-fg: "#222222"
  tooltip-margin: 21
  tooltip-edge-margin: 5
  tooltip-pad-x: 6
  tooltip-pad-y: 7
  tooltip-radius: 9
  tooltip-slide: 11
  hover-delay: 123
EOF
    fi
    if [ "$variant" = precedence ]; then
        cat >> "$file" <<'EOF'
modules:
  wifi:
    font-size: 19
    tooltip-bg: "#333333"
    hover-delay: 222
  clock:
    font-size: 23
EOF
    fi
}

write_sessiond_fixture() {
    file=$1
    mkdir -p "$(dirname "$file")"
    cat > "$file" <<'EOF'
schema_version: 1
config:
  quickshell_topbar:
    foreground: "#abcdef"
    accent: "#fedcba"
    font_size: 18
    tooltip_background: "#121212"
    tooltip_foreground: "#343434"
    tooltip_margin: 24
    tooltip_edge_margin: 6
    tooltip_pad_x: 7
    tooltip_pad_y: 8
    tooltip_radius: 9
    tooltip_slide: 12
    hover_delay: 321
EOF
}

launch_qs() {
    config=$1
    qs_bin=$(command -v qs || fail "qs is required for runtime checks")
    qs_dir=$(CDPATH= cd -- "$(dirname -- "$qs_bin")" && pwd)
    PATH="$qs_dir:$PATH" \
    TOPBAR_CONFIG="$config" \
        "$qs_bin" -p "$root/shell/topbar" > "$stage/qs.log" 2>&1 &
    qs_pid=$!
    printf '%s\n' "$qs_pid" > "$stage/qs.pid"
    if ! wait_for_file_text "$stage/qs.log" 'Configuration Loaded' 100; then
        kill "$qs_pid" 2>/dev/null || true
        cat "$stage/qs.log" >&2
        fail "Quickshell did not load the configuration"
    fi
}

style_report() {
    pid=$1
    module=$2
    qs ipc --pid "$pid" call topbar moduleStyle "$module" 2>&1 || true
}

wait_for_style() {
    pid=$1
    module=$2
    i=0
    while :; do
        out=$(style_report "$pid" "$module")
        case "$out" in
            *unavailable*|"") ;;
            *) printf '%s\n' "$out"; return 0 ;;
        esac
        i=$((i + 1))
        if [ "$i" -gt 100 ]; then
            fail "module '$module' was never registered: $out"
        fi
        sleep 0.1
    done
}

expect_style() {
    module=$1
    expected=$2
    pid=$(cat "$stage/qs.pid")
    actual=$(wait_for_style "$pid" "$module")
    if [ "$actual" != "$expected" ]; then
        fail "$module style mismatch: expected '$expected', got '$actual'"
    fi
}

expect_style_field() {
    module=$1
    field=$2
    expected=$3
    pid=$(cat "$stage/qs.pid")
    actual=$(wait_for_style "$pid" "$module")
    case "$actual" in
        *"$field=$expected"*) ;;
        *) fail "$module $field mismatch: expected '$expected' in '$actual'" ;;
    esac
}

default_style() {
    printf '%s\n' 'foreground=#cccccc accent=#d0d0d0 fontSize=13 tooltipBackground=#202020 tooltipForeground=#cccccc tooltipMargin=15 tooltipEdgeMargin=4 tooltipPadX=10 tooltipPadY=5 tooltipRadius=8 tooltipSlide=10 hoverDelay=400'
}

override_style() {
    printf '%s\n' 'foreground=#123456 accent=#654321 fontSize=17 tooltipBackground=#111111 tooltipForeground=#222222 tooltipMargin=21 tooltipEdgeMargin=5 tooltipPadX=6 tooltipPadY=7 tooltipRadius=9 tooltipSlide=11 hoverDelay=123'
}

sessiond_style() {
    printf '%s\n' 'foreground=#abcdef accent=#fedcba fontSize=18 tooltipBackground=#121212 tooltipForeground=#343434 tooltipMargin=24 tooltipEdgeMargin=6 tooltipPadX=7 tooltipPadY=8 tooltipRadius=9 tooltipSlide=12 hoverDelay=321'
}

case "$mode" in
    inner-sessiond-style)
        stage=${THEOS_STAGE:?}
        launch_qs "$stage/local/config.yaml"
        expected_before='foreground=#abcdef'
        i=0
        while :; do
            report=$(wait_for_style "$(cat "$stage/qs.pid")" clock)
            case "$report" in
                *"$expected_before"*) break ;;
            esac
            i=$((i + 1))
            if [ "$i" -gt 100 ]; then
                fail "canonical style did not reach the module: $report"
            fi
            sleep 0.1
        done
        printf '%s\n' "$report" > "$stage/style.before"

        i=0
        while ! busctl --user status org.theos.Session1 >/dev/null 2>&1; do
            i=$((i + 1))
            [ "$i" -gt 100 ] && fail "sessiond did not start"
            sleep 0.1
        done

        yq -i '.config.quickshell_topbar.foreground = "#010203"' \
            "$stage/config/theos/config.yaml"
        expected_after='foreground=#010203'
        i=0
        while :; do
            report=$(wait_for_style "$(cat "$stage/qs.pid")" clock)
            case "$report" in
                *"$expected_after"*) break ;;
            esac
            i=$((i + 1))
            if [ "$i" -gt 100 ]; then
                fail "canonical hot reload did not reach the module: $report"
            fi
            sleep 0.1
        done
        printf '%s\n' "$report" > "$stage/style.after"
        kill "$(cat "$stage/qs.pid")" 2>/dev/null || true
        printf 'INNER_SESSIOND_STYLE_OK\n'
        exit 0
        ;;
esac

case "$mode" in
    contract)
        config=$root/shell/topbar/services/Config.qml
        slot=$root/shell/topbar/components/Slot.qml
        bridge=$root/shell/topbar/services/SessionConfig.qml
        shell=$root/shell/topbar/shell.qml
        schema=$root/sessiond/schemas/config.quickshell_topbar.json
        migration=$root/scripts/migrate-topbar-config.sh

        for needle in 'styleKeys' 'function styleFor' 'moduleStyleReport' \
            'loadedModules' '"tooltip-fg"' '"hover-delay"'; do
            must_grep "$needle" "$config"
        done
        must_grep 'property var style: Config.styleFor(moduleName)' "$slot"
        must_grep 'item.style = slot.style' "$slot"
        must_grep 'Config.registerModule' "$slot"
        must_grep 'function moduleStyle' "$shell"

        for module in Battery Clock Volume Wifi WindowName Workspaces; do
            file="$root/shell/topbar/modules/$module.qml"
            must_grep 'property var style: ({})' "$file"
            must_match 'readonly property color[[:space:]]+foreground' "$file"
            must_match 'readonly property color[[:space:]]+accent' "$file"
            must_match 'readonly property int[[:space:]]+fontSize' "$file"
            must_match 'readonly property int[[:space:]]+hoverDelay' "$file"
        done

        for key in foreground accent font_size tooltip_background \
            tooltip_foreground tooltip_margin tooltip_edge_margin \
            tooltip_pad_x tooltip_pad_y tooltip_radius tooltip_slide \
            hover_delay; do
            must_grep "\"$key\"" "$schema"
            must_grep "$key" "$bridge"
        done
        must_grep 'style.foreground' "$bridge"
        must_grep 'style.tooltip-bg' "$bridge"
        must_grep 'style.hover-delay' "$bridge"
        must_grep 'namespace.foreground' "$migration"
        must_grep 'namespace.hover_delay' "$migration"
        printf 'STYLE_CONTRACT_OK\n'
        ;;

    defaults)
        stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-style-defaults.XXXXXX")
        trap 'if [ -f "$stage/qs.pid" ]; then kill "$(cat "$stage/qs.pid")" 2>/dev/null || true; fi; rm -rf "$stage"' EXIT HUP INT TERM
        write_manual_config "$stage/config.yaml" defaults
        launch_qs "$stage/config.yaml"
        for module in window-name workspaces wifi volume battery clock; do
            expect_style "$module" "$(default_style)"
        done
        kill "$(cat "$stage/qs.pid")" 2>/dev/null || true
        printf 'MODULE_DEFAULTS_OK\n'
        ;;

    override)
        stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-style-override.XXXXXX")
        trap 'if [ -f "$stage/qs.pid" ]; then kill "$(cat "$stage/qs.pid")" 2>/dev/null || true; fi; rm -rf "$stage"' EXIT HUP INT TERM
        write_manual_config "$stage/config.yaml" override
        launch_qs "$stage/config.yaml"
        for module in window-name workspaces wifi volume battery clock; do
            expect_style "$module" "$(override_style)"
        done
        kill "$(cat "$stage/qs.pid")" 2>/dev/null || true
        printf 'PARENT_OVERRIDE_OK\n'
        ;;

    precedence)
        stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-style-precedence.XXXXXX")
        trap 'if [ -f "$stage/qs.pid" ]; then kill "$(cat "$stage/qs.pid")" 2>/dev/null || true; fi; rm -rf "$stage"' EXIT HUP INT TERM
        write_manual_config "$stage/config.yaml" precedence
        launch_qs "$stage/config.yaml"
        expect_style_field wifi fontSize 19
        expect_style_field wifi tooltipBackground '#333333'
        expect_style_field wifi hoverDelay 222
        expect_style_field wifi accent '#654321'
        expect_style_field clock fontSize 23
        expect_style_field clock foreground '#123456'
        kill "$(cat "$stage/qs.pid")" 2>/dev/null || true
        printf 'OPTION_PRECEDENCE_OK\n'
        ;;

    sessiond-style)
        stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-style-sessiond.XXXXXX")
        trap 'rm -rf "$stage"' EXIT HUP INT TERM
        mkdir -p "$stage/config/theos" "$stage/state/theos" "$stage/local"
        write_sessiond_fixture "$stage/config/theos/config.yaml"
        cat > "$stage/local/config.yaml" <<'EOF'
configuration:
  source: sessiond
EOF
        bindir=$(find_bindir)
        cat > "$stage/session.sh" <<EOF
set -eu
export PATH="$bindir:\$PATH"
XDG_CONFIG_HOME="$stage/config" XDG_STATE_HOME="$stage/state" \\
    "$bindir/theos-sessiond" --system-schema-dir "$root/sessiond/schemas" \\
    > "$stage/daemon.log" 2>&1 &
dpid=\$!
trap 'kill "\$dpid" 2>/dev/null || true' EXIT HUP INT TERM
i=0
while ! busctl --user status org.theos.Session1 >/dev/null 2>&1; do
    i=\$((i + 1))
    if [ "\$i" -gt 100 ]; then
        echo "error: sessiond did not start" >&2
        cat "$stage/daemon.log" >&2
        exit 1
    fi
    sleep 0.1
done
if ! THEOS_STAGE="$stage" sh "$script_dir/check-topbar-module-style.sh" inner-sessiond-style; then
    cat "$stage/daemon.log" >&2
    exit 1
fi
EOF
        dbus-run-session -- sh "$stage/session.sh"
        must_grep 'foreground=#abcdef accent=#fedcba fontSize=18' "$stage/style.before"
        must_grep 'foreground=#010203' "$stage/style.after"
        printf 'SESSIOND_STYLE_OK\n'
        ;;

    migration-style)
        stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-style-migration.XXXXXX")
        trap 'rm -rf "$stage"' EXIT HUP INT TERM
        mkdir -p "$stage/config/theos" "$stage/state/theos" "$stage/local"
        printf 'schema_version: 1\n' > "$stage/config/theos/config.yaml"
        write_manual_config "$stage/local/config.yaml" override
        before=$(sha256sum "$stage/local/config.yaml" | awk '{print $1}')
        bindir=$(find_bindir)

        cat > "$stage/session.sh" <<EOF
set -eu
export PATH="$bindir:\$PATH"
XDG_CONFIG_HOME="$stage/config" XDG_STATE_HOME="$stage/state" \\
    "$bindir/theos-sessiond" --system-schema-dir "$root/sessiond/schemas" \\
    > "$stage/daemon.log" 2>&1 &
dpid=\$!
trap 'kill "\$dpid" 2>/dev/null || true' EXIT HUP INT TERM
i=0
while ! busctl --user status org.theos.Session1 >/dev/null 2>&1; do
    i=\$((i + 1))
    if [ "\$i" -gt 100 ]; then
        echo "error: sessiond did not start" >&2
        cat "$stage/daemon.log" >&2
        exit 1
    fi
    sleep 0.1
done
if ! THEOS_STAGE="$stage" THEOS_BINDIR="$bindir" THEOS_REPO="$root" \\
    sh "$script_dir/check-topbar-module-style.sh" inner-migration-style; then
    cat "$stage/daemon.log" >&2
    exit 1
fi
EOF
        dbus-run-session -- sh "$stage/session.sh"
        after=$(sha256sum "$stage/local/config.yaml" | awk '{print $1}')
        [ "$before" = "$after" ] || fail "migration modified the local config"
        printf 'MIGRATION_STYLE_OK\n'
        ;;

    inner-migration-style)
        stage=${THEOS_STAGE:?}
        ns=config.quickshell_topbar
        TOPBAR_CONFIG="$stage/local/config.yaml" \
            sh "$THEOS_REPO/scripts/migrate-topbar-config.sh" \
            > "$stage/migration.log" 2>&1 || {
                cat "$stage/migration.log" >&2
                fail "migration script failed"
            }
        must_grep MIGRATION_DONE "$stage/migration.log"
        expect_value "$ns.foreground" value '"#123456"'
        expect_value "$ns.accent" value '"#654321"'
        expect_value "$ns.font_size" value 17
        expect_value "$ns.tooltip_background" value '"#111111"'
        expect_value "$ns.tooltip_foreground" value '"#222222"'
        expect_value "$ns.tooltip_margin" value 21
        expect_value "$ns.tooltip_edge_margin" value 5
        expect_value "$ns.tooltip_pad_x" value 6
        expect_value "$ns.tooltip_pad_y" value 7
        expect_value "$ns.tooltip_radius" value 9
        expect_value "$ns.tooltip_slide" value 11
        expect_value "$ns.hover_delay" value 123
        printf 'INNER_MIGRATION_STYLE_OK\n'
        ;;

    docs)
        must_grep 'Shared module style' "$root/README.md"
        must_grep 'moduleStyle' "$root/README.md"
        must_grep 'Module style' "$root/docs/architecture.md"
        must_grep 'style.*' "$root/docs/architecture.md"
        must_grep 'task-20261128-topbar-module-style' "$root/docs/architecture.md"
        printf 'STYLE_DOCS_OK\n'
        ;;

    *)
        fail "unknown check mode: $mode"
        ;;
esac
