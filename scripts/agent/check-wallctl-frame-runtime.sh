#!/bin/sh
# Runtime check for the wallctl Renderer frame-source phase.
#
# Starts the real renderer on the current Wayland session and verifies, through
# the real control socket:
#   - per-output configuration overrides are consumed (source, content type)
#   - the static frame source reports a stable generation
#   - an unset wallpaper configuration still starts without an error
#
# Leaves no renderer running and removes its temporary directory.
set -eu

root="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
cd "$root"

renderer="$root/wallctl-renderer/target/debug/wallctl-renderer"
wallctl="$root/wallctl/target/debug/wallctl"
runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
socket="$runtime/wallctl/control.sock"

for tool in cargo jq; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "error: required tool '$tool' not found" >&2
        exit 1
    }
done

cargo build --locked --manifest-path wallctl-renderer/Cargo.toml >/dev/null
cargo build --locked --manifest-path wallctl/Cargo.toml >/dev/null

if [ -S "$socket" ] && "$wallctl" status >/dev/null 2>&1; then
    echo "error: a wallctl-renderer is already running; stop it before this check" >&2
    exit 1
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/wallctl-frame-runtime.XXXXXX")"
pid=""

cleanup() {
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT INT TERM

cp wallctl-renderer/tests/fixtures/tiny.jpg "$tmp/global.jpg"
cp wallctl-renderer/tests/fixtures/tiny.jpg "$tmp/override.jpg"

cat > "$tmp/override.yaml" <<EOF
configuration:
  source: manual
wallpaper:
  source: $tmp/global.jpg
  fill-mode: cover
  background-color: "#1a1a1a"
  outputs:
    eDP-1:
      source: $tmp/override.jpg
      fill-mode: contain
      background-color: "#204060"
EOF

cat > "$tmp/unset.yaml" <<EOF
configuration:
  source: manual
wallpaper: {}
EOF

start_renderer() {
    config="$1"
    WALLCTL_CONFIG="$config" "$renderer" >"$tmp/renderer.log" 2>&1 &
    pid=$!

    i=0
    while [ "$i" -lt 50 ]; do
        if "$wallctl" status --json >"$tmp/status.json" 2>/dev/null; then
            return 0
        fi
        if ! kill -0 "$pid" 2>/dev/null; then
            break
        fi
        i=$((i + 1))
        sleep 0.2
    done

    echo "error: renderer did not become ready" >&2
    cat "$tmp/renderer.log" >&2 || true
    return 1
}

stop_renderer() {
    "$wallctl" stop --json >/dev/null 2>&1 || true
    i=0
    while [ "$i" -lt 50 ] && kill -0 "$pid" 2>/dev/null; do
        i=$((i + 1))
        sleep 0.1
    done
    wait "$pid" 2>/dev/null || true
    pid=""
    if [ -S "$socket" ]; then
        echo "error: control socket was not removed after stop" >&2
        return 1
    fi
}

fail() {
    echo "error: $1" >&2
    echo "--- renderer log ---" >&2
    cat "$tmp/renderer.log" >&2 || true
    exit 1
}

# --- Per-output override ---
start_renderer "$tmp/override.yaml"

output="$(jq -r '.outputs[0]' "$tmp/status.json")"
source="$(printf '%s' "$output" | jq -r '.source')"
content_type="$(printf '%s' "$output" | jq -r '.content_type')"
generation="$(printf '%s' "$output" | jq -r '.frame_generation')"
last_error="$(jq -r '.last_error' "$tmp/status.json")"

echo "override status: source=$source content_type=$content_type frame_generation=$generation last_error=$last_error"

[ "$source" = "$tmp/override.jpg" ] || fail "output override source was not applied"
[ "$content_type" = "image" ] || fail "content type was not resolved as image"
[ "$generation" = "0" ] || fail "static frame generation is not stable at 0"
[ "$last_error" = "null" ] || fail "renderer reported an error"

grep -q "frame source 16x16" "$tmp/renderer.log" || fail "override JPEG was not decoded into a frame"

stop_renderer

# --- Unset wallpaper ---
start_renderer "$tmp/unset.yaml"

output="$(jq -r '.outputs[0]' "$tmp/status.json")"
source="$(printf '%s' "$output" | jq -r '.source')"
generation="$(printf '%s' "$output" | jq -r '.frame_generation')"
last_error="$(jq -r '.last_error' "$tmp/status.json")"

echo "unset status: source=$source frame_generation=$generation last_error=$last_error"

[ "$source" = "null" ] || fail "unset wallpaper unexpectedly has a source"
[ "$generation" = "null" ] || fail "unset wallpaper unexpectedly has a frame"
[ "$last_error" = "null" ] || fail "unset wallpaper reported an error"

stop_renderer

echo "runtime-ok"
