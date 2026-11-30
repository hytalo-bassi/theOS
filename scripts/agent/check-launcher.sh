#!/bin/sh
# Criterion checks for task-20261129-launcher.
#
# Runtime checks use a private D-Bus session and a staged XDG tree so they do
# not touch the user's installed launcher or sessiond state. Most checks call
# the launcher through `qs ipc`; the latency check speaks the same Quickshell
# IPC protocol over a persistent client to avoid measuring `qs` startup cost.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)
mode=${1:-}
stage=${2:-}
qs_pid=""
daemon_pid=""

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

must_contain() {
    printf '%s\n' "$1" | grep -Fq -- "$2" || fail "${3:-missing expected text '$2'}"
}

must_not_contain() {
    if printf '%s\n' "$1" | grep -Fq -- "$2"; then
        fail "${3:-unexpected text '$2'}"
    fi
}

expect() {
    [ "$1" = "$2" ] || fail "$3: expected '$2', got '$1'"
}

field() {
    printf '%s\n' "$1" | tr -s '[:space:]' '\n' | while IFS= read -r token; do
        case "$token" in
            "$2"=*)
                printf '%s\n' "${token#*=}"
                break
                ;;
        esac
    done
}

expect_field() {
    actual=$(field "$1" "$2")
    expect "$actual" "$3" "$4"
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

wait_for_file_text() {
    file=$1
    text=$2
    limit=${3:-80}
    i=0
    while ! grep -Fq "$text" "$file" 2>/dev/null; do
        i=$((i + 1))
        if [ "$i" -gt "$limit" ]; then
            echo "--- $file" >&2
            cat "$file" >&2
            fail "timed out waiting for '$text' in $file"
        fi
        sleep 0.1
    done
}

call() {
    qs ipc --pid "$qs_pid" call -- launcher "$@"
}

wait_for_call_text() {
    needle=$1
    limit=${2:-80}
    shift 2
    i=0
    while :; do
        if call "$@" > "$stage/wait.out" 2>&1 && grep -Fq "$needle" "$stage/wait.out"; then
            return 0
        fi
        i=$((i + 1))
        if [ "$i" -gt "$limit" ]; then
            echo "--- last IPC output" >&2
            cat "$stage/wait.out" >&2
            fail "timed out waiting for '$needle' from launcher $*"
        fi
        sleep 0.1
    done
}

wait_for_call_field_min() {
    name=$1
    minimum=$2
    limit=${3:-80}
    shift 3
    i=0
    while :; do
        output=$(call "$@" 2>/dev/null || true)
        value=$(field "$output" "$name")
        case "$value" in
            ''|*[!0-9]*) ;;
            *)
                if [ "$value" -ge "$minimum" ]; then
                    return 0
                fi
                ;;
        esac
        i=$((i + 1))
        if [ "$i" -gt "$limit" ]; then
            printf '%s\n' "$output" >&2
            fail "timed out waiting for $name >= $minimum from launcher $*"
        fi
        sleep 0.1
    done
}

wait_for_stats_contains() {
    needle=$1
    limit=${2:-80}
    i=0
    while :; do
        stats=$(call stats 2>/dev/null || true)
        if printf '%s\n' "$stats" | grep -Fq "$needle"; then
            return 0
        fi
        i=$((i + 1))
        if [ "$i" -gt "$limit" ]; then
            printf '%s\n' "$stats" >&2
            fail "timed out waiting for stats '$needle'"
        fi
        sleep 0.1
    done
}

write_ipc_helper() {
    cat > "$stage/ipc_direct.py" <<'PY'
import os
import socket
import struct
import sys
import time

pid = sys.argv[1]
runtime = os.environ.get("XDG_RUNTIME_DIR", "/run/user/1000")
path = f"{runtime}/quickshell/by-pid/{pid}/ipc.sock"


def connect():
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.settimeout(2)
    sock.connect(path)
    return sock


def qstring(value):
    return struct.pack(">I", len(value) * 2) + value.encode("utf-16-be")


def call(function):
    frame = b"\x03" + qstring("launcher") + qstring(function) + struct.pack(">I", 0)
    start = time.perf_counter_ns()
    with connect() as sock:
        sock.sendall(frame)
        head = b""
        while len(head) < 6:
            part = sock.recv(6 - len(head))
            if not part:
                raise RuntimeError("IPC connection closed")
            head += part
        length = struct.unpack(">I", head[2:6])[0]
        value = b""
        while len(value) < length:
            part = sock.recv(length - len(value))
            if not part:
                raise RuntimeError("IPC connection closed")
            value += part
    elapsed = (time.perf_counter_ns() - start) // 1000000
    return elapsed, value.decode("utf-16-be")


for function in sys.argv[2:]:
    elapsed, value = call(function)
    print(f"{function}:{elapsed}:{value}")
PY
}

write_manual_config() {
    target=$1
    accent=$2
    columns=$3
    blur=$4
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<EOF
configuration:
  source: manual
appearance:
  accent-color: "$accent"
  foreground-color: "#445566"
  background-color: "#101010"
  corner-radius: 20
  icon-size: 42
  font-size: 14
background:
  blur: $blur
  opacity: 0.9
content:
  columns: $columns
  max-results: 20
  views: [all, favorites, recent, power]
  bottom-actions: [all, favorites, recent, power]
features:
  power: true
  power-actions: [lock, logout, suspend, reboot, shutdown]
EOF
}

write_detailed_manual_config() {
    target=$1
    cat > "$target" <<'EOF'
configuration:
  source: manual
appearance:
  accent-color: "#112233"
  foreground-color: "#445566"
  background-color: "#101010"
  corner-radius: 20
  icon-size: 40
  font-size: 15
background:
  blur: false
  opacity: 0.9
content:
  columns: 4
  max-results: 20
  views: [all, favorites, recent, power]
  bottom-actions: [all, power]
features:
  power: true
  power-actions: [lock, logout]
EOF
}

write_sessiond_selector() {
    target=$1
    cat > "$target" <<'EOF'
configuration:
  source: sessiond
appearance:
  accent-color: "#000000"
  columns: 99
EOF
}

write_sessiond_fixture() {
    target=$1
    accent=$2
    columns=$3
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<EOF
schema_version: 1
config:
  launcher:
    accent_color: "$accent"
    foreground_color: "#ddeeff"
    background_color: "#101418"
    corner_radius: 18
    icon_size: 46
    font_size: 14
    blur_enabled: false
    background_opacity: 0.92
    columns: $columns
    max_results: 42
    views: [all, favorites]
    bottom_actions: [all, power]
    power_enabled: true
    power_actions: [lock, logout]
EOF
}

generate_apps() {
    dir=$1
    count=$2
    mkdir -p "$dir"
    i=1
    while [ "$i" -le "$count" ]; do
        id=$(printf 'theos-test-%03d' "$i")
        cat > "$dir/$id.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Test App $i
GenericName=Launcher Verification
Comment=Generated launcher criterion entry
Exec=/bin/true $id
Icon=utilities-terminal
Categories=Utility;
Keywords=theos-test launcher $id;
EOF
        i=$((i + 1))
    done
}

start_sessiond() {
    bindir=$(find_bindir)
    export PATH="$bindir:$PATH"
    write_sessiond_fixture "$stage/config/theos/config.yaml" "#abcdef" 3
    mkdir -p "$stage/state/theos"
    XDG_CONFIG_HOME="$stage/config" XDG_STATE_HOME="$stage/state" \
        "$bindir/theos-sessiond" --system-schema-dir "$root/sessiond/schemas" \
        > "$stage/daemon.log" 2>&1 &
    daemon_pid=$!
    i=0
    while ! busctl --user status org.theos.Session1 >/dev/null 2>&1; do
        i=$((i + 1))
        if [ "$i" -gt 100 ]; then
            cat "$stage/daemon.log" >&2
            fail "sessiond did not own org.theos.Session1"
        fi
        sleep 0.1
    done
}

stop_qs() {
    if [ -n "$qs_pid" ]; then
        kill "$qs_pid" 2>/dev/null || true
        wait "$qs_pid" 2>/dev/null || true
        qs_pid=""
    fi
}

cleanup_inner() {
    stop_qs
    if [ -n "$daemon_pid" ]; then
        kill "$daemon_pid" 2>/dev/null || true
        wait "$daemon_pid" 2>/dev/null || true
        daemon_pid=""
    fi
}

launch_qs() {
    config=$1
    mkdir -p "$stage/data/applications" "$stage/config" "$stage/state"
    write_ipc_helper
    qs_bin=$(command -v qs || fail "qs is required for runtime checks")
    XDG_DATA_HOME="$stage/data" \
    XDG_DATA_DIRS="$stage/data" \
    XDG_CONFIG_HOME="$stage/config" \
    XDG_STATE_HOME="$stage/state" \
    LAUNCHER_CONFIG="$config" \
        "$qs_bin" -p "$root/shell/launcher" > "$stage/qs.log" 2>&1 &
    qs_pid=$!
    printf '%s\n' "$qs_pid" > "$stage/qs.pid"
    wait_for_file_text "$stage/qs.log" "LAUNCHER_CORE_READY" 80
    wait_for_call_text "core=1" 100 probe
}

inner_core() {
    write_manual_config "$stage/config.yaml" "#112233" 4 false
    launch_qs "$stage/config.yaml"

    count=$(grep -Fc "LAUNCHER_CORE_READY" "$stage/qs.log" || true)
    expect "$count" 1 "LAUNCHER_CORE_READY count"

    probe=$(call probe)
    expect_field "$probe" core 1 "core instances"
    expect_field "$probe" content 0 "hidden content instances"
    expect_field "$probe" windows 1 "window instances"
    expect_field "$probe" windowVisible false "hidden window visibility"

    status=$(call status)
    expect_field "$status" content false "hidden content state"

    echo "coreLog=$count"
    echo "$probe"
    echo "LAUNCHER_CORE_OK"
}

inner_visibility() {
    write_manual_config "$stage/config.yaml" "#112233" 4 false
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "show"
    expect "$(call show)" already-visible "duplicate show"
    expect "$(call visible)" true "visible after show"
    expect "$(call hide)" hidden "hide"
    expect "$(call hide)" already-hidden "duplicate hide"
    expect "$(call visible)" false "visible after hide"

    # Rapid early commands: content is created by the first activation, while
    # later activations must not recreate the core or its single window.
    expect "$(call show)" shown "early show"
    expect "$(call hide)" hidden "early hide"

    expected=shown
    i=1
    while [ "$i" -le 10 ]; do
        actual=$(call toggle)
        expect "$actual" "$expected" "rapid toggle $i"
        if [ "$expected" = shown ]; then
            expected=hidden
        else
            expected=shown
        fi
        i=$((i + 1))
    done
    expect "$(call visible)" false "visible after ten toggles"

    probe=$(call probe)
    expect_field "$probe" core 1 "core instances"
    expect_field "$probe" windows 1 "window instances"
    expect_field "$probe" windowVisible false "final visibility"

    echo "$probe"
    echo "LAUNCHER_VISIBILITY_OK"
}

inner_latency() {
    write_manual_config "$stage/config.yaml" "#112233" 4 false
    generate_apps "$stage/data/applications" 12
    launch_qs "$stage/config.yaml"

    call show >/dev/null
    sleep 0.3
    call hide >/dev/null
    call resetStats >/dev/null

    # Warm the socket and compositor path before sampling. The helper keeps one
    # Python process alive and reconnects per call, exactly as the native client
    # does, so the measurement is the IPC round-trip rather than CLI startup.
    direct=$(python3 "$stage/ipc_direct.py" "$qs_pid" \
        show hide show hide \
        show probe hide show probe hide show probe hide \
        show probe hide show probe hide)

    ms1=$(printf '%s\n' "$direct" | awk -F: '$1 == "show" && ++n == 3 { print $2 }')
    ms2=$(printf '%s\n' "$direct" | awk -F: '$1 == "show" && ++n == 4 { print $2 }')
    ms3=$(printf '%s\n' "$direct" | awk -F: '$1 == "show" && ++n == 5 { print $2 }')
    ms4=$(printf '%s\n' "$direct" | awk -F: '$1 == "show" && ++n == 6 { print $2 }')
    ms5=$(printf '%s\n' "$direct" | awk -F: '$1 == "show" && ++n == 7 { print $2 }')
    for value in "$ms1" "$ms2" "$ms3" "$ms4" "$ms5"; do
        case "$value" in
            ''|*[!0-9]*) printf '%s\n' "$direct" >&2; fail "missing latency sample" ;;
        esac
    done

    i=1
    while [ "$i" -le 5 ]; do
        response=$(printf '%s\n' "$direct" | awk -F: -v n="$i" '$1 == "show" && ++c == n + 2 { print $3 }')
        expect "$response" shown "latency show $i"
        i=$((i + 1))
    done

    i=1
    while [ "$i" -le 5 ]; do
        response=$(printf '%s\n' "$direct" | awk -F: -v n="$i" '$1 == "probe" && ++c == n { print $3 }')
        must_contain "$response" "windowVisible=true" "latency probe $i did not see the window"
        i=$((i + 1))
    done

    median=$(python3 -c 'import statistics,sys; print(int(statistics.median(int(x) for x in sys.argv[1:])))' \
        "$ms1" "$ms2" "$ms3" "$ms4" "$ms5")
    if [ "$median" -ge 100 ]; then
        printf 'samples-ms=%s,%s,%s,%s,%s\n' "$ms1" "$ms2" "$ms3" "$ms4" "$ms5" >&2
        fail "median activation latency is ${median} ms"
    fi

    stats=$(call stats)
    expect_field "$stats" core 1 "core instances"
    expect_field "$stats" windows 1 "window instances"
    expect_field "$stats" content 1 "content instances"
    expect_field "$stats" activations 7 "activations"
    expect_field "$stats" catalogInit 0 "catalog reinitializations"
    expect_field "$stats" catalogScans 0 "hidden catalog scans"
    expect_field "$stats" searches 0 "searches triggered by activation"
    expect_field "$stats" delegates 0 "delegates recreated by activation"
    expect_field "$stats" icons 0 "icons decoded by activation"

    printf 'samples-ms=%s,%s,%s,%s,%s median-ms=%s\n' \
        "$ms1" "$ms2" "$ms3" "$ms4" "$ms5" "$median"
    echo "$stats"
    echo "LAUNCHER_LATENCY_OK"
}

inner_idle() {
    write_manual_config "$stage/config.yaml" "#112233" 4 false
    launch_qs "$stage/config.yaml"

    before=$(call stats)
    timers=$(call timers)
    catalog=$(call catalog)

    expect_field "$catalog" initialized false "hidden catalog initialization"
    expect_field "$catalog" entries 0 "hidden catalog entries"
    expect "$timers" "active=false" "hidden timers"

    sleep 2

    after=$(call stats)
    expect "$after" "$before" "hidden counters changed"
    expect "$(call timers)" "active=false" "hidden timers after wait"

    echo "hidden-interval=2s"
    echo "$before"
    echo "$after"
    echo "LAUNCHER_IDLE_OK"
}

inner_catalog() {
    write_manual_config "$stage/config.yaml" "#112233" 4 false
    generate_apps "$stage/data/applications" 60
    launch_qs "$stage/config.yaml"

    before=$(call catalog)
    expect_field "$before" initialized false "hidden catalog initialization"
    expect_field "$before" entries 0 "hidden catalog entries"
    expect_field "$before" results 0 "hidden catalog results"

    hidden_stats=$(call stats)
    expect_field "$hidden_stats" delegates 0 "hidden delegates"
    expect_field "$hidden_stats" icons 0 "hidden icon loads"

    expect "$(call show)" shown "show"
    wait_for_call_field_min entries 60 100 catalog
    sleep 0.5

    after=$(call catalog)
    stats=$(call stats)
    entries=$(field "$after" entries)
    delegates=$(field "$stats" delegates)
    icons=$(field "$stats" icons)

    expect_field "$after" initialized true "activated catalog initialization"
    [ "$entries" -ge 60 ] || fail "expected at least 60 catalog entries, got $entries"
    [ "$delegates" -gt 0 ] || fail "expected visible delegates"
    [ "$delegates" -lt "$entries" ] || fail "delegates $delegates are not bounded by catalog $entries"
    [ "$icons" -gt 0 ] || fail "expected visible icon loads"
    [ "$icons" -lt "$entries" ] || fail "icon loads $icons are not bounded by catalog $entries"

    echo "$before"
    echo "$after"
    echo "$stats"
    echo "LAUNCHER_CATALOG_OK"
}

inner_interaction() {
    write_manual_config "$stage/config.yaml" "#112233" 4 false
    generate_apps "$stage/data/applications" 3
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "show"
    sleep 0.3
    expect "$(call query theos-test-002)" accepted "query"
    wait_for_call_text "results=1" 80 status
    expect "$(call key Down)" "selected=0" "down with one result"

    expect "$(call setDryRun true)" "dryRun=true" "dry-run mode"
    launched=$(call key Return)
    must_contain "$launched" "dry-run:" "Return did not activate selection"
    status=$(call status)
    expect_field "$status" visible false "visibility after launch"
    stats=$(call stats)
    must_contain "$stats" "lastLaunch=/bin/true theos-test-002" "launch command was not recorded"

    expect "$(call activate)" "no-selection" "activate while hidden"

    expect "$(call show)" shown "show after launch"
    expect "$(call query '')" accepted "clear query"
    wait_for_call_field_min results 3 80 status
    expect "$(call key Tab)" "view=favorites" "Tab to favorites"
    wait_for_call_text "view=favorites" 80 status
    expect "$(call key Tab)" "view=recent" "Tab to recent"
    wait_for_call_text "view=recent" 80 status
    expect "$(call key Escape)" hidden "Escape"

    echo "$launched"
    echo "$status"
    echo "$stats"
    echo "LAUNCHER_INTERACTION_OK"
}

inner_manual() {
    write_detailed_manual_config "$stage/config.yaml"
    launch_qs "$stage/config.yaml"

    wait_for_call_text "status=manual" 100 config
    status=$(call status)
    config=$(call config)

    expect_field "$status" config manual/manual "manual config status"
    expect_field "$config" source manual "config source"
    expect_field "$config" accent "#112233" "accent color"
    expect_field "$config" foreground "#445566" "foreground color"
    expect_field "$config" background "#101010" "background color"
    expect_field "$config" radius 20 "corner radius"
    expect_field "$config" blur false "blur"
    expect_field "$config" opacity 0.9 "background opacity"
    expect_field "$config" columns 4 "columns"
    expect_field "$config" maxResults 20 "max results"
    expect_field "$config" views all,favorites,recent,power "views"
    expect_field "$config" bottom all,power "bottom actions"
    expect_field "$config" power true "power feature"
    expect_field "$config" powerActions lock,logout "power actions"

    if [ -s "$stage/qs.log" ]; then
        must_not_contain "$(cat "$stage/qs.log")" "theosctl watch config.launcher" \
            "manual mode started a sessiond watch"
    fi

    echo "$config"
    echo "LAUNCHER_MANUAL_OK"
}

inner_sessiond() {
    start_sessiond
    write_sessiond_selector "$stage/config.yaml"
    launch_qs "$stage/config.yaml"

    wait_for_call_text "status=sessiond-connected" 200 config
    config=$(call config)

    expect_field "$config" source sessiond "config source"
    expect_field "$config" status sessiond-connected "sessiond status"
    expect_field "$config" accent "#abcdef" "canonical accent"
    expect_field "$config" columns 3 "canonical columns"
    expect_field "$config" maxResults 42 "canonical max results"
    expect_field "$config" views all,favorites "canonical views"

    must_contain "$config" "detail=-" "unexpected config detail"

    yq -i '.config.launcher.accent_color = "#123456"' "$stage/config/theos/config.yaml"
    wait_for_call_text "accent=#123456" 200 config

    reloaded=$(call config)
    expect_field "$reloaded" accent "#123456" "hot-reloaded accent"
    expect_field "$reloaded" status sessiond-connected "status after hot reload"

    canonical=$(theosctl get config.launcher.accent_color --json)
    must_contain "$canonical" '"value":"#123456"' "canonical value was not updated"

    echo "$config"
    echo "$reloaded"
    echo "LAUNCHER_SESSIOND_OK"
}

inner_mode() {
    start_sessiond
    write_manual_config "$stage/config.yaml" "#111111" 4 false
    launch_qs "$stage/config.yaml"

    wait_for_call_text "source=manual" 100 config
    expect_field "$(call config)" accent "#111111" "manual accent before switch"

    yq -i '.configuration.source = "sessiond"' "$stage/config.yaml"
    wait_for_call_text "source=sessiond status=sessiond-connected" 200 config
    switched=$(call config)
    expect_field "$switched" accent "#abcdef" "sessiond accent after switch"
    must_not_contain "$switched" "#111111" "local manual value leaked into sessiond mode"

    yq -i '.configuration.source = "invalid"' "$stage/config.yaml"
    wait_for_call_text "status=invalid-source" 100 config
    invalid=$(call config)
    expect_field "$invalid" source sessiond "source after invalid selector"
    expect_field "$invalid" status invalid-source "invalid selector status"

    echo "$switched"
    echo "$invalid"
    echo "LAUNCHER_MODE_OK"
}

inner_views() {
    write_manual_config "$stage/config.yaml" "#112233" 4 false
    generate_apps "$stage/data/applications" 12
    launch_qs "$stage/config.yaml"

    call resetStats >/dev/null
    expect "$(call show)" shown "show"
    sleep 0.3
    call query launcher >/dev/null
    call key Down >/dev/null

    initial=$(call stats)
    must_contain "$initial" "views=all:0,favorites:0,recent:0,power:0" \
        "secondary views instantiated during ordinary use"

    expect "$(call view favorites)" favorites "open favorites"
    wait_for_stats_contains "views=all:0,favorites:1,recent:0,power:0" 80
    expect "$(call view recent)" recent "open recent"
    wait_for_stats_contains "views=all:0,favorites:1,recent:1,power:0" 80
    expect "$(call view power)" power "open power"
    wait_for_stats_contains "views=all:0,favorites:1,recent:1,power:1" 80

    call view all >/dev/null
    call view favorites >/dev/null
    call view all >/dev/null
    final=$(call stats)
    must_contain "$final" "views=all:0,favorites:1,recent:1,power:1" \
        "secondary views were recreated on revisit"

    echo "$initial"
    echo "$final"
    echo "LAUNCHER_VIEWS_OK"
}

inner_failure() {
    printf 'configuration: [\n' > "$stage/config.yaml"
    launch_qs "$stage/config.yaml"

    wait_for_call_text "status=config-parse-failed" 100 config
    bad_config=$(call config)
    expect_field "$bad_config" status config-parse-failed "broken config status"
    detail=$(field "$bad_config" detail)
    [ "$detail" != "-" ] || fail "broken config did not expose a detail message"
    probe=$(call probe)
    expect_field "$probe" core 1 "broken config core"
    expect_field "$probe" content 0 "broken config content"

    stop_qs
    sleep 0.2

    write_manual_config "$stage/config.yaml" "#112233" 4 false
    launch_qs "$stage/config.yaml"
    expect "$(call show)" shown "show with empty catalog"
    wait_for_call_text "initialized=true entries=0" 100 catalog
    empty=$(call catalog)
    empty_status=$(call status)
    expect_field "$empty" entries 0 "empty catalog entries"
    expect_field "$empty" results 0 "empty catalog results"
    expect_field "$empty_status" results 0 "empty result count"
    expect "$(call hide)" hidden "hide with empty catalog"

    stop_qs
    sleep 0.2

    generate_apps "$stage/data/applications" 1
    sed -i 's/^Icon=.*/Icon=theos-definitely-missing-icon/' \
        "$stage/data/applications/theos-test-001.desktop"
    launch_qs "$stage/config.yaml"
    expect "$(call show)" shown "show with missing icon"
    wait_for_call_field_min entries 1 100 catalog
    # Quickshell resolves an unknown icon name to a theme fallback, so the
    # graceful path is an asynchronously loaded fallback image, not Image.Error.
    wait_for_call_field_min icons 1 100 stats
    icon_stats=$(call stats)
    probe=$(call probe)
    expect_field "$icon_stats" iconFailures 0 "icon error count after missing icon"
    expect_field "$icon_stats" delegates 1 "delegate count after missing icon"
    expect_field "$probe" core 1 "core after missing icon"
    expect_field "$probe" windows 1 "windows after missing icon"
    if [ -s "$stage/qs.log" ]; then
        must_not_contain "$(cat "$stage/qs.log")" "ReferenceError" \
            "missing icon caused a QML reference error"
        must_not_contain "$(cat "$stage/qs.log")" "TypeError" \
            "missing icon caused a QML type error"
    fi

    echo "$bad_config"
    echo "$empty"
    echo "$icon_stats"
    echo "LAUNCHER_FAILURE_OK"
}

run_private_bus() {
    inner_mode=$1
    selected_stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-launcher-$inner_mode.XXXXXX")
    trap 'rm -rf "$selected_stage"' EXIT HUP INT TERM
    command -v dbus-run-session >/dev/null 2>&1 || fail "dbus-run-session is required"
    dbus-run-session -- sh "$script_dir/check-launcher.sh" "$inner_mode" "$selected_stage"
}

mode_install() {
    work=$(mktemp -d "${TMPDIR:-/tmp}/theos-launcher-install.XXXXXX")
    trap 'rm -rf "$work"' EXIT HUP INT TERM

    make -C "$root" install CONFIG_HOME="$work/config" PREFIX="$work/prefix" \
        BINDIR="$work/prefix/bin" > "$work/install.log" 2>&1 || {
            cat "$work/install.log" >&2
            fail "make install failed"
        }

    bindir=$(find_bindir)
    BIN_SOURCE="$bindir" PREFIX=/usr BINDIR=/usr/bin \
    XDG_DATA_HOME=/usr/share DBUS_SERVICES_DIR=/usr/share/dbus-1/services \
    SYSTEMD_USER_DIR=/usr/lib/systemd/user SCHEMA_DIR=/usr/share/theos/schemas.d \
    DESTDIR="$work/staging" sh "$root/sessiond/scripts/install.sh" \
        > "$work/sessiond-install.log" 2>&1 || {
            cat "$work/sessiond-install.log" >&2
            fail "sessiond schema install failed"
        }

    for file in shell.qml config.yaml services/Controller.qml components/LauncherView.qml; do
        test -e "$work/config/quickshell/launcher/$file" || fail "missing installed launcher file $file"
    done
    test -e "$work/config/quickshell/topbar/shell.qml" || fail "topbar install regressed"
    test -f "$work/staging/usr/share/theos/schemas.d/config.launcher.json" \
        || fail "config.launcher schema was not installed"
    python3 -c 'import json,sys; json.load(open(sys.argv[1]))' \
        "$work/staging/usr/share/theos/schemas.d/config.launcher.json"

    niri validate -c "$root/niri/config.kdl" > "$work/niri.log" 2>&1 || {
        cat "$work/niri.log" >&2
        fail "Niri configuration is invalid"
    }
    must_grep 'qs" "-n" "-d" "-c" "launcher"' "$root/niri/startup.kdl"
    must_grep 'launcher toggle' "$root/niri/binds.kdl"

    echo "install-root=$work/config"
    echo "LAUNCHER_INSTALL_OK"
}

mode_regression() {
    work=$(mktemp -d "${TMPDIR:-/tmp}/theos-launcher-regression.XXXXXX")
    trap 'rm -rf "$work"' EXIT HUP INT TERM

    make -C "$root" check-config > "$work/check-config.log" 2>&1 || {
        cat "$work/check-config.log" >&2
        fail "make check-config failed"
    }
    sh "$root/sessiond/tests/activation_install.sh" > "$work/activation.log" 2>&1 || {
        cat "$work/activation.log" >&2
        fail "sessiond activation install test failed"
    }

    for task in task-20261128-topbar-sessiond-config task-20261128-topbar-module-style; do
        status=$(sh "$root/scripts/agent/verify.sh" status "$task")
        must_contain "$status" "VERIFIED COMPLETE" "task $task is not VERIFIED COMPLETE"
        echo "$task: VERIFIED COMPLETE"
    done

    echo "LAUNCHER_REGRESSION_OK"
}

mode_docs() {
    for file in "$root/README.md" "$root/docs/architecture.md"; do
        for needle in launcher config.launcher 'Mod+Space' 'show' 'hide' 'toggle' 'visible'; do
            must_grep "$needle" "$file"
        done
        must_grep_i 'lazy' "$file"
        must_grep 'Stage 0' "$file"
        must_grep '100 ms' "$file"
        must_grep 'LAUNCHER_CONFIG' "$file"
    done

    # User-facing feature section: qs commands, the shipped Niri bind, and a
    # concrete sessiond/theosctl customization workflow.
    readme="$root/README.md"
    must_grep '## Application launcher' "$readme"
    for needle in \
        'qs ipc -c launcher call -- launcher show' \
        'qs ipc -c launcher call -- launcher hide' \
        'qs ipc -c launcher call -- launcher toggle' \
        'qs ipc -c launcher call -- launcher visible' \
        'qs ipc -c launcher call -- launcher status' \
        'qs ipc -c launcher call -- launcher stats' \
        'qs ipc -c launcher call -- launcher config' \
        'qs ipc -c launcher call -- launcher catalog' \
        'Mod+Space { spawn-sh "qs ipc -c launcher call -- launcher toggle"; }' \
        'configuration:' \
        'source: manual' \
        'theosctl get config.launcher.accent_color --json' \
        'theosctl schema show config.launcher' \
        'theosctl watch config.launcher --json' \
        'theosctl set config.launcher.accent_color string:#a6e3a1 --wait-durable' \
        'theosctl set config.launcher.columns int:4 --wait-durable' \
        'theosctl set config.launcher.blur_enabled bool:true --wait-durable' \
        "theosctl set config.launcher.power_actions 'json:[\"lock\",\"logout\",\"suspend\"]' --wait-durable" \
        'theosctl reset config.launcher.columns --wait-durable' \
        'theosctl config flush'; do
        must_grep "$needle" "$readme"
    done
    echo "LAUNCHER_DOCS_OK"
}

case "$mode" in
    core) run_private_bus inner_core ;;
    visibility) run_private_bus inner_visibility ;;
    latency) run_private_bus inner_latency ;;
    idle) run_private_bus inner_idle ;;
    catalog) run_private_bus inner_catalog ;;
    interaction) run_private_bus inner_interaction ;;
    manual) run_private_bus inner_manual ;;
    sessiond) run_private_bus inner_sessiond ;;
    mode) run_private_bus inner_mode ;;
    views) run_private_bus inner_views ;;
    failure) run_private_bus inner_failure ;;
    inner_core|inner_visibility|inner_latency|inner_idle|inner_catalog|inner_interaction|inner_manual|inner_sessiond|inner_mode|inner_views|inner_failure)
        [ -n "$stage" ] || fail "internal mode requires a stage directory"
        trap cleanup_inner EXIT HUP INT TERM
        "$mode"
        ;;
    install) mode_install ;;
    regression) mode_regression ;;
    docs) mode_docs ;;
    *)
        fail "unknown check mode: $mode"
        ;;
esac
