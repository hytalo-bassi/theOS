#!/bin/sh
# Criterion checks for task-20261130-ui-foundation-phase1.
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

wait_for_file_text() {
    file=$1
    text=$2
    limit=${3:-100}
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

launcher_pid=""
topbar_pid=""
stage=""

cleanup() {
    if [ -n "$launcher_pid" ]; then
        kill "$launcher_pid" 2>/dev/null || true
        wait "$launcher_pid" 2>/dev/null || true
    fi
    if [ -n "$topbar_pid" ]; then
        kill "$topbar_pid" 2>/dev/null || true
        wait "$topbar_pid" 2>/dev/null || true
    fi
    if [ -n "$stage" ] && [ -d "$stage" ]; then
        rm -rf "$stage"
    fi
}

launch_launcher() {
    config=$1
    mkdir -p "$stage/data/applications" "$stage/config" "$stage/state"
    qs_bin=$(command -v qs || fail "qs is required for runtime checks")
    XDG_DATA_HOME="$stage/data" \
    XDG_DATA_DIRS="$stage/data" \
    XDG_CONFIG_HOME="$stage/config" \
    XDG_STATE_HOME="$stage/state" \
    LAUNCHER_CONFIG="$config" \
        "$qs_bin" -p "$root/shell/launcher" > "$stage/qs.log" 2>&1 &
    launcher_pid=$!
    wait_for_file_text "$stage/qs.log" "LAUNCHER_CORE_READY" 100
}

launcher_call() {
    qs ipc --pid "$launcher_pid" call -- launcher "$@"
}

wait_for_launcher_field() {
    name=$1
    expected=$2
    limit=${3:-100}
    shift 3
    i=0
    while :; do
        output=$(launcher_call "$@" 2>/dev/null || true)
        value=$(field "$output" "$name")
        if [ "$value" = "$expected" ]; then
            printf '%s\n' "$output"
            return 0
        fi
        i=$((i + 1))
        if [ "$i" -gt "$limit" ]; then
            printf '%s\n' "$output" >&2
            fail "timed out waiting for $name=$expected from launcher $*"
        fi
        sleep 0.1
    done
}

launch_topbar() {
    config=$1
    mkdir -p "$stage/config"
    qs_bin=$(command -v qs || fail "qs is required for runtime checks")
    qs_dir=$(CDPATH= cd -- "$(dirname -- "$qs_bin")" && pwd)
    PATH="$stage/bin:$qs_dir:$PATH" \
    TOPBAR_CONFIG="$config" \
        "$qs_bin" -p "$root/shell/topbar" > "$stage/qs.log" 2>&1 &
    topbar_pid=$!
    wait_for_file_text "$stage/qs.log" "Configuration Loaded" 100
}

topbar_call() {
    qs ipc --pid "$topbar_pid" call topbar "$@"
}

wait_for_topbar_report() {
    limit=${1:-100}
    i=0
    while :; do
        output=$(topbar_call moduleReport wifi 2>/dev/null || true)
        case "$output" in
            *showSsid=*connected=true*)
                printf '%s\n' "$output"
                return 0
                ;;
        esac
        i=$((i + 1))
        if [ "$i" -gt "$limit" ]; then
            printf '%s\n' "$output" >&2
            fail "timed out waiting for wifi module report: $output"
        fi
        sleep 0.1
    done
}

write_launcher_config() {
    target=$1
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<'EOF'
configuration:
  source: manual
appearance:
  accent-color: "#7fc8ff"
  foreground-color: "#cccccc"
  background-color: "#181b22"
  corner-radius: 20
  icon-size: 44
  font-size: 13
background:
  blur: false
  opacity: 0.92
content:
  columns: 5
  max-results: 20
  views: [all, favorites, recent, power]
  bottom-actions: [all, favorites, recent, power]
features:
  power: false
  power-actions: [lock, logout, suspend, reboot, shutdown]
EOF
}

write_topbar_config() {
    target=$1
    show_ssid=$2
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<EOF
configuration:
  source: manual
left: [window-name]
center: [workspaces]
right: [wifi, clock]
modules:
  wifi:
    show-ssid: $show_ssid
EOF
}

run_private_bus() {
    inner=$1
    selected_stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-ui-phase1-$inner.XXXXXX")
    command -v dbus-run-session >/dev/null 2>&1 || fail "dbus-run-session is required"
    dbus-run-session -- sh "$0" "$inner" "$selected_stage"
    rm -rf "$selected_stage"
}

mode_osd_animation() {
    tmp=$(mktemp "${TMPDIR:-/tmp}/theos-ui-phase1-osd.XXXXXX")
    cargo test --manifest-path "$root/osd/Cargo.toml" config::tests > "$tmp" 2>&1 || {
        cat "$tmp" >&2
        rm -f "$tmp"
        fail "osd config tests failed"
    }
    cat "$tmp"
    must_grep "test config::tests::documented_animation_kind_key_is_accepted ... ok" "$tmp"
    must_grep "test config::tests::legacy_animation_type_key_is_accepted ... ok" "$tmp"
    must_grep "test config::tests::documented_kind_wins_over_legacy_type ... ok" "$tmp"
    rm -f "$tmp"
    must_grep 'kind: fade' "$root/osd/config.example.yaml"
    must_grep 'animation.kind' "$root/osd/README.md"
    echo "OSD_ANIMATION_OK"
}

mode_launcher_enum() {
    python3 - <<'PY'
import json
from pathlib import Path

path = Path("sessiond/schemas/config.launcher.json")
schema = json.loads(path.read_text(encoding="utf-8"))["keys"]
expected = {
    "views": ["all", "favorites", "recent", "power"],
    "bottom_actions": ["all", "favorites", "recent", "power"],
    "power_actions": ["lock", "logout", "suspend", "reboot", "shutdown"],
}
for key, values in expected.items():
    spec = schema[key]
    assert spec["type"] == "array", key
    assert spec["items"] == "enum", key
    assert spec.get("values") == values, key
    assert spec["max_items"] == 16, key
print("LAUNCHER_SCHEMA_ENUMS_OK")
PY

    tmp=$(mktemp "${TMPDIR:-/tmp}/theos-ui-phase1-enum.XXXXXX")
    cargo test --manifest-path "$root/sessiond/Cargo.toml" enum_array > "$tmp" 2>&1 || {
        cat "$tmp" >&2
        rm -f "$tmp"
        fail "sessiond enum-array tests failed"
    }
    cat "$tmp"
    must_grep "test schema::tests::enum_array_values_are_validated ... ok" "$tmp"
    must_grep "test schema::tests::enum_array_rejects_unknown_values ... ok" "$tmp"
    rm -f "$tmp"

    bridge=$root/shell/launcher/services/SessionConfig.qml
    must_grep 'function isKnownStringArray' "$bridge"
    must_grep 'return isKnownStringArray(value, 16, root.knownViews)' "$bridge"
    must_grep 'return isKnownStringArray(value, 16, root.knownBottomActions)' "$bridge"
    must_grep 'return isKnownStringArray(value, 16, root.knownPowerActions)' "$bridge"
    echo "LAUNCHER_ENUM_OK"
}

mode_launcher_features() {
    stage=$1
    config="$stage/config.yaml"
    write_launcher_config "$config"
    mkdir -p "$stage/data/applications"
    cat > "$stage/data/applications/theos-phase1.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Phase One App
Exec=/bin/true theos-phase1
Icon=utilities-terminal
Categories=Utility;
Keywords=theos-phase1;
EOF
    launch_launcher "$config"
    wait_for_launcher_field power false 100 config >/dev/null
    wait_for_launcher_field activeViews all,favorites,recent 100 config >/dev/null

    view=$(launcher_call view power)
    expect "$view" all "power view gating"
    bottom=$(launcher_call bottom)
    must_not_contain "$bottom" "action=power" "power bottom action gating"

    launcher_call show >/dev/null
    wait_for_launcher_field results 1 100 catalog >/dev/null
    favorite=$(launcher_call favorite)
    must_contain "$favorite" "favorite:" "favorite toggle result"
    view=$(launcher_call view favorites)
    expect "$view" favorites "favorites view selection"
    wait_for_launcher_field results 1 100 catalog >/dev/null
    favorite=$(launcher_call favorite)
    must_contain "$favorite" "unfavorite:" "unfavorite toggle result"
    wait_for_launcher_field results 0 100 catalog >/dev/null

    log=$(cat "$stage/qs.log")
    for token in ReferenceError TypeError "is not a function"; do
        must_not_contain "$log" "$token" "QML diagnostic '$token'"
    done
    echo "LAUNCHER_FEATURES_OK"
}

mode_topbar_wifi() {
    stage=$1
    true_config="$stage/topbar-true.yaml"
    false_config="$stage/topbar-false.yaml"
    write_topbar_config "$true_config" true
    write_topbar_config "$false_config" false

    mkdir -p "$stage/bin"
    cat > "$stage/bin/nmcli" <<'EOF'
#!/bin/sh
printf '%s\n' '*:70:Demo SSID'
EOF
    chmod +x "$stage/bin/nmcli"

    launch_topbar "$true_config"
    report=$(wait_for_topbar_report)
    expect_field "$report" showSsid true "show-ssid true report"
    must_contain "$report" "tooltip=Demo SSID" "SSID shown when enabled"
    log=$(cat "$stage/qs.log")
    for token in ReferenceError TypeError "is not a function"; do
        must_not_contain "$log" "$token" "QML diagnostic '$token'"
    done

    kill "$topbar_pid" 2>/dev/null || true
    wait "$topbar_pid" 2>/dev/null || true
    topbar_pid=""
    launch_topbar "$false_config"
    report=$(wait_for_topbar_report)
    expect_field "$report" showSsid false "show-ssid false report"
    must_not_contain "$report" "Demo SSID" "SSID hidden when disabled"
    log=$(cat "$stage/qs.log")
    for token in ReferenceError TypeError "is not a function"; do
        must_not_contain "$log" "$token" "QML diagnostic '$token'"
    done
    echo "TOPBAR_WIFI_OK"
}

mode_docs() {
    must_not_grep 'A standalone daemon executable' "$root/sessiond/docs/limitations.md"
    must_grep 'per-user installer' "$root/sessiond/docs/limitations.md"
    must_grep 'config.launcher and config.quickshell_topbar schemas' "$root/sessiond/README.md"
    must_grep 'Only config.launcher and config.quickshell_topbar ship in this repository' "$root/sessiond/docs/architecture.md"
    must_grep 'Phase 1 resolved' "$root/docs/design/config-contracts.md"
    must_grep 'function favorite' "$root/shell/launcher/shell.qml"
    must_grep 'moduleReport' "$root/docs/design/ipc-and-feedback-contracts.md"
    echo "DOC_DRIFT_OK"
}

mode_scope() {
    python3 - <<'PY'
import subprocess
from pathlib import Path

root = Path(".")
baseline_root = set(
    Path("docs/evidence/task-20261130-ui-foundation-phase1/baseline-status.txt")
    .read_text(encoding="utf-8")
    .splitlines()
)
current_root = set(
    subprocess.check_output(["git", "status", "--porcelain"], text=True).splitlines()
)
allowed_root = {
    " M osd/README.md",
    " M osd/src/config.rs",
    " M shell/launcher/components/BottomBar.qml",
    " M shell/launcher/services/Catalog.qml",
    " M shell/launcher/services/Config.qml",
    " M shell/launcher/services/Controller.qml",
    " M shell/launcher/services/SessionConfig.qml",
    " M shell/launcher/shell.qml",
    " M shell/topbar/modules/Wifi.qml",
    " M shell/topbar/services/Config.qml",
    " M shell/topbar/shell.qml",
    "?? scripts/agent/check-ui-foundation-phase1.sh",
    "?? docs/verification/tasks/task-20261130-ui-foundation-phase1.yaml",
}
unexpected_root = current_root - baseline_root - allowed_root
assert not unexpected_root, "unexpected root changes: " + repr(sorted(unexpected_root))

baseline_sessiond = set(
    Path("docs/evidence/task-20261130-ui-foundation-phase1/baseline-sessiond-status.txt")
    .read_text(encoding="utf-8")
    .splitlines()
)
current_sessiond = set(
    subprocess.check_output(
        ["git", "-C", "sessiond", "status", "--porcelain"], text=True
    ).splitlines()
)
allowed_sessiond = {
    " M src/schema.rs",
    " M README.md",
    " M docs/limitations.md",
    " M docs/architecture.md",
}
unexpected_sessiond = current_sessiond - baseline_sessiond - allowed_sessiond
assert not unexpected_sessiond, "unexpected sessiond changes: " + repr(sorted(unexpected_sessiond))
print("SCOPE_OK")
PY
}

case "$mode" in
    osd-animation) mode_osd_animation ;;
    launcher-enum) mode_launcher_enum ;;
    launcher-features)
        trap cleanup EXIT HUP INT TERM
        run_private_bus inner-launcher-features
        ;;
    inner-launcher-features)
        stage=$2
        [ -n "$stage" ] || fail "internal mode requires a stage directory"
        trap cleanup EXIT HUP INT TERM
        mode_launcher_features "$stage"
        ;;
    topbar-wifi)
        trap cleanup EXIT HUP INT TERM
        run_private_bus inner-topbar-wifi
        ;;
    inner-topbar-wifi)
        stage=$2
        [ -n "$stage" ] || fail "internal mode requires a stage directory"
        trap cleanup EXIT HUP INT TERM
        mode_topbar_wifi "$stage"
        ;;
    docs) mode_docs ;;
    scope) mode_scope ;;
    *)
        fail "unknown check mode: $mode"
        ;;
esac
