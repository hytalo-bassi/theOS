#!/bin/sh
# Criterion checks for the OSD's session-wide `config.ui` colour integration.
#
# Modes:
#   unit        OSD precedence and sessiond-token unit tests
#   local-ui    proves a local `ui:` block is not a token source
#   runtime     live niri check: two accents, screenshots, exact pixel counts
#   regression  the full OSD test suite
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)
mode=${1:-}

fail() {
    echo "error: $*" >&2
    exit 1
}

require() {
    command -v "$1" >/dev/null 2>&1 || fail "required tool '$1' not found"
}

osd_test() {
    cargo test --locked --offline --manifest-path "$root/osd/Cargo.toml" "$@"
}

mode_unit() {
    osd_test --bins config::tests
    osd_test --bins sessiond::tests
    echo OSD_UNIT_PRECEDENCE_OK
}

mode_local_ui() {
    osd_test --bins config::tests::a_local_ui_block_is_not_a_token_source
    echo OSD_NO_LOCAL_UI_OK
}

mode_regression() {
    osd_test
    echo OSD_REGRESSION_OK
}

mode_schema_install() {
    require cargo
    bin_source="$root/sessiond/target/release"
    if [ ! -x "$bin_source/theos-sessiond" ] || [ ! -x "$bin_source/theosctl" ]; then
        cargo build --release --locked --offline --manifest-path "$root/sessiond/Cargo.toml" >/dev/null
    fi

    stage=$(mktemp -d "${TMPDIR:-/tmp}/theos-schema-install.XXXXXX")
    trap 'rm -rf "$stage"' EXIT HUP INT TERM
    BIN_SOURCE="$bin_source" DESTDIR="$stage" \
        sh "$root/sessiond/scripts/install.sh" >/dev/null

    for schema in config.launcher.json config.quickshell_topbar.json config.ui.json; do
        found=$(find "$stage" -type f -name "$schema" | wc -l)
        [ "$found" -eq 1 ] || fail "installer did not stage $schema"
    done

    rm -rf "$stage"
    trap - EXIT HUP INT TERM
    echo OSD_SCHEMA_INSTALL_OK
}

# Count pixels whose histogram entry contains the given `#RRGGBB` prefix.
count_colour() {
    magick "$1" -depth 8 -format %c histogram:info:- |
        awk -v colour="$2" '
            toupper($0) ~ toupper(colour) { count += $1 + 0 }
            END { print count + 0 }
        '
}

mode_runtime() {
    require niri
    require magick
    require theosctl
    require python3
    require cargo
    [ -n "${WAYLAND_DISPLAY:-}" ] || fail "WAYLAND_DISPLAY is unset"
    [ -n "${XDG_RUNTIME_DIR:-}" ] || fail "XDG_RUNTIME_DIR is unset"
    [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || fail "DBUS_SESSION_BUS_ADDRESS is unset"

    tmp=$(mktemp -d "${TMPDIR:-/tmp}/osd-ui-token.XXXXXX")
    chmod 700 "$tmp"
    runtime="$tmp/runtime"
    mkdir -p "$runtime"
    chmod 700 "$runtime"

    case "$WAYLAND_DISPLAY" in
        /*) display="$WAYLAND_DISPLAY" ;;
        *) display="$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ;;
    esac
    [ -S "$display" ] || fail "Wayland socket not found at $display"

    artifacts=${OSD_UI_ARTIFACTS:-"$root/docs/evidence/task-20261130-osd-global-ui/criteria/crit-osd-runtime-accent/artifacts"}
    mkdir -p "$artifacts"

    cargo build --locked --offline --manifest-path "$root/osd/Cargo.toml" >/dev/null
    bin="$root/osd/target/debug/osd"

    orig=$(theosctl get config.ui.accent --json |
        python3 -c 'import json,sys; print(json.load(sys.stdin).get("value",""))')

    osd_pid=
    cleanup() {
        if [ -n "$osd_pid" ]; then
            kill "$osd_pid" 2>/dev/null || true
            wait "$osd_pid" 2>/dev/null || true
            osd_pid=
        fi
        if [ -n "$orig" ]; then
            theosctl set config.ui.accent "$orig" --wait-durable >/dev/null 2>&1 || true
        else
            theosctl reset config.ui.accent >/dev/null 2>&1 || true
        fi
        rm -rf "$tmp"
    }
    trap cleanup EXIT INT TERM

    set_accent() {
        theosctl set config.ui.accent "$1" --wait-durable >/dev/null
    }

    shot() {
        rm -f "$1"
        niri msg action screenshot-screen --path "$1" -d true -p false >/dev/null
        n=0
        while [ "$n" -lt 10 ]; do
            [ -s "$1" ] && return 0
            n=$((n + 1))
            sleep 0.1
        done
        fail "screenshot was not written: $1"
    }

    run_osd() {
        XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY="$display" \
            "$bin" keyboard-layout US "English (United States)" >"$tmp/osd.log" 2>&1 &
        osd_pid=$!
        sleep 0.7
    }

    stop_osd() {
        if [ -n "$osd_pid" ]; then
            wait "$osd_pid" || true
            osd_pid=
        fi
    }

    # Unusual colours so unrelated UI cannot be mistaken for the OSD accent.
    accent_a="#00e08a"
    accent_b="#e0008a"

    set_accent "$accent_a"
    shot "$tmp/before-a.png"
    run_osd
    shot "$tmp/with-a.png"
    stop_osd

    set_accent "$accent_b"
    shot "$tmp/before-b.png"
    run_osd
    shot "$tmp/with-b.png"
    stop_osd

    a_before=$(count_colour "$tmp/before-a.png" "$accent_a")
    a_with=$(count_colour "$tmp/with-a.png" "$accent_a")
    b_before=$(count_colour "$tmp/before-b.png" "$accent_b")
    b_with=$(count_colour "$tmp/with-b.png" "$accent_b")
    a_delta=$((a_with - a_before))
    b_delta=$((b_with - b_before))

    cp "$tmp/before-a.png" "$artifacts/baseline-accent-a.png"
    cp "$tmp/with-a.png" "$artifacts/osd-accent-a.png"
    cp "$tmp/before-b.png" "$artifacts/baseline-accent-b.png"
    cp "$tmp/with-b.png" "$artifacts/osd-accent-b.png"

    {
        echo "accent_a=$accent_a"
        echo "accent_b=$accent_b"
        echo "pixels_a_before=$a_before"
        echo "pixels_a_with_osd=$a_with"
        echo "pixels_a_delta=$a_delta"
        echo "pixels_b_before=$b_before"
        echo "pixels_b_with_osd=$b_with"
        echo "pixels_b_delta=$b_delta"
        echo "osd_binary=$bin"
        echo "osd_log:"
        cat "$tmp/osd.log"
    } | tee "$artifacts/runtime.txt"

    [ "$a_delta" -ge 50 ] || fail "OSD did not render accent A ($accent_a): delta=$a_delta"
    [ "$b_delta" -ge 50 ] || fail "OSD did not render accent B ($accent_b): delta=$b_delta"

    echo OSD_RUNTIME_ACCENT_OK
}

case "$mode" in
    unit) mode_unit ;;
    local-ui) mode_local_ui ;;
    runtime) mode_runtime ;;
    regression) mode_regression ;;
    schema-install) mode_schema_install ;;
    *)
        echo "usage: $0 {unit|local-ui|runtime|regression|schema-install}" >&2
        exit 2
        ;;
esac
