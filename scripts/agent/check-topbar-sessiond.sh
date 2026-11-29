#!/bin/sh
# Criterion checks for task-20261128-topbar-sessiond-config.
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

must_not_grep() {
    if grep -Fq "$1" "$2"; then
        fail "unexpected text '$1' in $2"
    fi
}

must_grep_i() {
    grep -Fqi "$1" "$2" || fail "missing expected text '$1' in $2"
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

wait_for_service() {
    i=0
    while ! busctl --user status org.theos.Session1 >/dev/null 2>&1; do
        i=$((i + 1))
        if [ "$i" -gt 100 ]; then
            fail "sessiond did not own org.theos.Session1"
        fi
        sleep 0.1
    done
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

wait_for_line_count() {
    file=$1
    text=$2
    minimum=$3
    limit=$4
    i=0
    while :; do
        count=$(grep -Fc "$text" "$file" 2>/dev/null || true)
        count=${count:-0}
        [ "$count" -ge "$minimum" ] && return 0
        i=$((i + 1))
        if [ "$i" -gt "$limit" ]; then
            fail "timed out waiting for $minimum occurrences of '$text' in $file"
        fi
        sleep 0.1
    done
}

write_runtime_stubs() {
    stage=$1
    kind=$2
    mkdir -p "$stage/bin" "$stage/config"
    selector=$kind
    [ "$kind" = unavailable ] && selector=sessiond
    cat > "$stage/config/config.yaml" <<EOF
configuration:
  source: $selector
EOF
    : > "$stage/calls"

    if [ "$kind" = manual ]; then
        real_yq=$(command -v yq || fail "yq is required for runtime checks")
        : > "$stage/yq_calls"
        cat > "$stage/bin/theosctl" <<EOF
#!/bin/sh
echo "theosctl \$*" >> "$stage/calls"
exit 0
EOF
        cat > "$stage/bin/busctl" <<EOF
#!/bin/sh
echo "busctl \$*" >> "$stage/calls"
exit 0
EOF
        cat > "$stage/bin/yq" <<EOF
#!/bin/sh
echo "yq \$*" >> "$stage/yq_calls"
exec "$real_yq" "\$@"
EOF
        chmod +x "$stage/bin/theosctl" "$stage/bin/busctl" "$stage/bin/yq"
    elif [ "$kind" = sessiond ]; then
        cat > "$stage/bin/theosctl" <<EOF
#!/bin/sh
echo "theosctl \$*" >> "$stage/calls"
if [ "\${1:-}" = watch ]; then
    echo 'theosctl: watching config.quickshell_topbar' >&2
    exec sleep 30
fi
exit 0
EOF
        cat > "$stage/bin/busctl" <<EOF
#!/bin/sh
echo "busctl \$*" >> "$stage/calls"
if printf '%s\n' "\$*" | grep -q GetSnapshot; then
    printf '%s\n' '{"type":"sta{st}a{sv}","data":["stub-instance",1,{"config.quickshell_topbar":1},{"config.quickshell_topbar.height":{"type":"x","data":42}}]}'
fi
exit 0
EOF
        chmod +x "$stage/bin/theosctl" "$stage/bin/busctl"
    fi
}

runtime_launch() {
    stage=$1
    kind=$2
    qs_bin=$(command -v qs || fail "qs is required for runtime checks")
    qs_dir=$(CDPATH= cd -- "$(dirname -- "$qs_bin")" && pwd)
    write_runtime_stubs "$stage" "$kind"

    PATH="$stage/bin:$qs_dir:/usr/bin:/bin" \
    TOPBAR_CONFIG="$stage/config/config.yaml" \
        "$qs_bin" -p "$root/shell/topbar" > "$stage/qs.log" 2>&1 &
    qs_pid=$!
    printf '%s\n' "$qs_pid" > "$stage/qs.pid"
    if ! wait_for_file_text "$stage/qs.log" 'Configuration Loaded' 50; then
        kill "$qs_pid" 2>/dev/null || true
        cat "$stage/qs.log" >&2
        fail "Quickshell did not load the $kind configuration"
    fi
    sleep 1
    if ! qs ipc --pid "$qs_pid" call topbar status > "$stage/status" 2>&1; then
        kill "$qs_pid" 2>/dev/null || true
        cat "$stage/status" >&2
        fail "could not query topbar status in $kind mode"
    fi
    if [ "${3:-}" != keep ]; then
        kill "$qs_pid" 2>/dev/null || true
        wait "$qs_pid" 2>/dev/null || true
    fi
}

runtime_launch_unavailable() {
    stage=$1
    qs_bin=$(command -v qs || fail "qs is required for runtime checks")
    qs_dir=$(CDPATH= cd -- "$(dirname -- "$qs_bin")" && pwd)
    write_runtime_stubs "$stage" unavailable

    PATH="$stage/bin:$qs_dir:/usr/bin:/bin" \
    TOPBAR_CONFIG="$stage/config/config.yaml" \
        "$qs_bin" -p "$root/shell/topbar" > "$stage/qs.log" 2>&1 &
    qs_pid=$!
    printf '%s\n' "$qs_pid" > "$stage/qs.pid"
    if ! wait_for_file_text "$stage/qs.log" 'Configuration Loaded' 50; then
        kill "$qs_pid" 2>/dev/null || true
        cat "$stage/qs.log" >&2
        fail "Quickshell did not load the sessiond configuration"
    fi

    i=0
    while :; do
        qs ipc --pid "$qs_pid" call topbar status > "$stage/status" 2>&1 || true
        if grep -Eq 'config=sessiond/(sessiond-initial-connection-failed|sessiond-reconnecting|sessiond-retry-limit)' "$stage/status"; then
            break
        fi
        i=$((i + 1))
        if [ "$i" -gt 120 ]; then
            kill "$qs_pid" 2>/dev/null || true
            cat "$stage/status" >&2
            cat "$stage/qs.log" >&2
            fail "missing sessiond transports were not reported through topbar status"
        fi
        sleep 0.1
    done

    kill "$qs_pid" 2>/dev/null || true
    wait "$qs_pid" 2>/dev/null || true
}

write_fixture() {
    target=$1
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<'EOF'
schema_version: 1
config:
  quickshell_topbar:
    height: 42
    font: "Fixture Font"
    width_tolerance: 7
    layout_left: [window-name, clock]
    layout_center: [workspaces]
    layout_right: [wifi, volume]
    wifi_interval: 9
    wifi_show_ssid: false
    wifi_on_click: [foot, -e, nmcli]
    volume_step: 0.1
    volume_max_volume: 1.5
    battery_low_threshold: 33
EOF
}

run_private_bus() {
    stage=$1
    inner_mode=$2
    bindir=$(find_bindir)

    cat > "$stage/session.sh" <<EOF
set -eu
export PATH="$bindir:\$PATH"
XDG_CONFIG_HOME="$stage/config" XDG_STATE_HOME="$stage/state" \\
    "$bindir/theos-sessiond" --system-schema-dir "$root/sessiond/schemas" \\
    > "$stage/daemon.log" 2>&1 &
pid=\$!
trap 'kill "\$pid" 2>/dev/null || true' EXIT HUP INT TERM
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
    sh "$script_dir/check-topbar-sessiond.sh" "$inner_mode"; then
    cat "$stage/daemon.log" >&2
    exit 1
fi
EOF

    dbus-run-session -- sh "$stage/session.sh"
}

inner_schema_serving() {
    stage=${THEOS_STAGE:?}
    ns=config.quickshell_topbar
    theosctl set "$ns.icons" 'json:{"map":{"wifi":"symbol"}}' --json >/dev/null
    expect_value "$ns.height" value 42
    expect_value "$ns.font" value '"Fixture Font"'
    expect_value "$ns.width_tolerance" value 7
    expect_value "$ns.layout_left" value '["window-name","clock"]'
    expect_value "$ns.layout_center" value '["workspaces"]'
    expect_value "$ns.layout_right" value '["wifi","volume"]'
    expect_value "$ns.wifi_interval" value 9
    expect_value "$ns.wifi_show_ssid" value false
    expect_value "$ns.wifi_on_click" value '["foot","-e","nmcli"]'
    expect_value "$ns.volume_step" value 0.1
    expect_value "$ns.volume_max_volume" value 1.5
    expect_value "$ns.battery_low_threshold" value 33
    expect_value "$ns.icons" value '{"map":{"wifi":"symbol"}}'
    printf 'SCHEMA_SERVING_OK\n'
}

inner_migration() {
    stage=${THEOS_STAGE:?}
    ns=config.quickshell_topbar
    local_config="$stage/local/config.yaml"
    before=$(sha256sum "$local_config" | awk '{print $1}')

    TOPBAR_CONFIG="$local_config" sh "$THEOS_REPO/scripts/migrate-topbar-config.sh" \
        > "$stage/migration.log" 2>&1 || {
            cat "$stage/migration.log" >&2
            fail "migration script failed"
        }
    must_grep MIGRATION_DONE "$stage/migration.log"

    after=$(sha256sum "$local_config" | awk '{print $1}')
    [ "$before" = "$after" ] || fail "migration modified the local config"

    expect_value "$ns.height" value 30
    expect_value "$ns.font" value '"FiraCode Nerd Font"'
    expect_value "$ns.layout_left" value '["window-name"]'
    expect_value "$ns.layout_center" value '["workspaces"]'
    expect_value "$ns.layout_right" value '["wifi","volume","battery","clock"]'
    expect_value "$ns.wifi_show_ssid" value true
    expect_value "$ns.volume_step" value 0.05
    expect_value "$ns.battery_low_threshold" value 20
    printf 'MIGRATION_OK\n'
}

inner_hot_reload() {
    stage=${THEOS_STAGE:?}
    user_config="$stage/config/theos/config.yaml"
    ns=config.quickshell_topbar

    theosctl watch "$ns" --json > "$stage/watch.out" 2> "$stage/watch.err" &
    watch_pid=$!
    trap 'kill "$watch_pid" 2>/dev/null || true' EXIT HUP INT TERM
    wait_for_file_text "$stage/watch.err" 'theosctl: watching' 50

    yq -i '.config.quickshell_topbar.height = 44' "$user_config"
    wait_for_file_text "$stage/watch.out" '"event":"ConfigChanged"' 60
    kill "$watch_pid" 2>/dev/null || true
    wait "$watch_pid" 2>/dev/null || true

    expect_value "$ns.height" value 44
    printf 'HOT_RELOAD_OK\n'
}

case "$mode" in
    inner-schema-serving)
        inner_schema_serving
        exit 0
        ;;
    inner-migration)
        inner_migration
        exit 0
        ;;
    inner-hot-reload)
        inner_hot_reload
        exit 0
        ;;
esac

case "$mode" in
    mode-selector)
        actual=$(yq -r '.configuration.source' "$root/shell/topbar/config.yaml")
        [ "$actual" = "sessiond" ] || fail "configuration.source is '$actual'"
        must_grep '.configuration.source' "$root/shell/topbar/services/Config.qml"
        printf 'MODE_CONFIG_OK\n'
        ;;

    manual-independence)
        must_grep 'root.selectorResolved && root.source === "manual"' \
            "$root/shell/topbar/services/Config.qml"
        must_grep 'root.selectorResolved && root.source === "sessiond"' \
            "$root/shell/topbar/services/Config.qml"
        must_grep 'FileView' "$root/shell/topbar/services/Config.qml"
        must_grep 'yq' "$root/shell/topbar/services/Config.qml"
        must_not_grep 'theosctl' "$root/shell/topbar/services/Config.qml"
        must_not_grep 'busctl' "$root/shell/topbar/services/Config.qml"
        must_not_grep 'GetSnapshot' "$root/shell/topbar/services/Config.qml"
        must_not_grep 'watchProc' "$root/shell/topbar/services/Config.qml"

        stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-topbar-manual.XXXXXX")
        trap 'if [ -f "$stage/qs.pid" ]; then kill "$(cat "$stage/qs.pid")" 2>/dev/null || true; fi; rm -rf "$stage"' EXIT HUP INT TERM
        runtime_launch "$stage" manual keep
        must_grep 'config=manual/manual' "$stage/status"
        if [ -s "$stage/calls" ]; then
            cat "$stage/calls" >&2
            fail "manual mode started a sessiond transport process"
        fi

        manual_parse="yq -o=json . $stage/config/config.yaml"
        wait_for_line_count "$stage/yq_calls" "$manual_parse" 1 50
        yq -i '.bar.height = 55' "$stage/config/config.yaml"
        wait_for_line_count "$stage/yq_calls" "$manual_parse" 2 50
        kill "$(cat "$stage/qs.pid")" 2>/dev/null || true
        wait "$(cat "$stage/qs.pid")" 2>/dev/null || true
        printf 'MANUAL_MODE_OK\n'
        ;;

    sessiond-bridge)
        bridge=$root/shell/topbar/services/SessionConfig.qml
        for needle in \
            'GetSnapshot' \
            'theosctl' \
            'watch' \
            'theosctl: watching' \
            'instance_id' \
            'from_revision' \
            'namespaceRevision' \
            'pendingEvents' \
            'sessiond-activation-failed' \
            'sessiond-restarted' \
            'sessiond-config-update-failed'; do
            must_grep "$needle" "$bridge"
        done

        stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-topbar-bridge.XXXXXX")
        trap 'rm -rf "$stage"' EXIT HUP INT TERM
        runtime_launch "$stage" sessiond
        must_grep 'config=sessiond/sessiond-connected' "$stage/status"
        must_grep 'theosctl watch config.quickshell_topbar --json' "$stage/calls"
        must_grep 'GetSnapshot as 1 config.quickshell_topbar' "$stage/calls"
        printf 'SESSIOND_BRIDGE_OK\n'
        ;;

    schema-serving)
        stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-topbar-schema.XXXXXX")
        trap 'rm -rf "$stage"' EXIT HUP INT TERM
        mkdir -p "$stage/config/theos" "$stage/state/theos"
        write_fixture "$stage/config/theos/config.yaml"
        run_private_bus "$stage" inner-schema-serving
        ;;

    migration)
        stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-topbar-migration.XXXXXX")
        trap 'rm -rf "$stage"' EXIT HUP INT TERM
        mkdir -p "$stage/config/theos" "$stage/state/theos" "$stage/local"
        printf 'schema_version: 1\n' > "$stage/config/theos/config.yaml"
        cp "$root/shell/topbar/config.yaml" "$stage/local/config.yaml"
        run_private_bus "$stage" inner-migration
        ;;

    hot-reload)
        stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-topbar-reload.XXXXXX")
        trap 'rm -rf "$stage"' EXIT HUP INT TERM
        mkdir -p "$stage/config/theos" "$stage/state/theos"
        write_fixture "$stage/config/theos/config.yaml"
        run_private_bus "$stage" inner-hot-reload
        ;;

    missing-transport)
        stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-topbar-unavailable.XXXXXX")
        trap 'if [ -f "$stage/qs.pid" ]; then kill "$(cat "$stage/qs.pid")" 2>/dev/null || true; fi; rm -rf "$stage"' EXIT HUP INT TERM
        runtime_launch_unavailable "$stage"
        must_grep_i 'sessiond' "$stage/status"
        if [ -s "$stage/calls" ]; then
            cat "$stage/calls" >&2
            fail "unavailable transport check unexpectedly ran a transport stub"
        fi
        printf 'TRANSPORT_FAILURE_OK\n'
        ;;

    docs)
        must_grep 'configuration.source' "$root/README.md"
        must_grep 'configuration.source' "$root/docs/architecture.md"
        for needle in sessiond manual migration failure; do
            must_grep_i "$needle" "$root/README.md"
            must_grep_i "$needle" "$root/docs/architecture.md"
        done
        printf 'DOCS_OK\n'
        ;;

    *)
        fail "unknown check mode: $mode"
        ;;
esac
