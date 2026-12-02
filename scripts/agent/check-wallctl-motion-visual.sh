#!/bin/sh
# Visual check for the wallctl renderer motion phase.
#
# Starts the real release renderer on the current Niri session and captures the
# real desktop. The wallpaper area below the top bar is compared so the clock
# cannot influence the result.
#
# Proves:
#   - an animated GIF changes the wallpaper between captures;
#   - pause freezes the visible wallpaper and resume animates it again;
#   - a transparent partial-frame GIF composites over the configured
#     background colour with no blended halo in the padding;
#   - the static Phase 1 wallpaper is pixel-identical to the stored baseline.
#
# Usage: check-wallctl-motion-visual.sh <artifacts-dir> [top-bar-height]
#
# Screenshots, cropped wallpaper regions and status snapshots are copied into
# the artifacts directory for the evidence record.
set -eu

root="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
cd "$root"

dir="${1:-}"
top_bar="${2:-40}"

if [ -z "$dir" ]; then
    echo "usage: $0 <artifacts-dir> [top-bar-height]" >&2
    exit 2
fi

renderer="$root/wallctl-renderer/target/release/wallctl-renderer"
wallctl="$root/wallctl/target/debug/wallctl"
runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
socket="$runtime/wallctl/control.sock"
fixtures="$root/scripts/agent/fixtures/wallctl-motion"

for tool in magick compare identify; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "error: required tool '$tool' not found" >&2
        exit 1
    }
done
command -v niri >/dev/null 2>&1 || {
    echo "error: niri is not available" >&2
    exit 1
}

[ -x "$renderer" ] || {
    echo "error: release renderer not built: $renderer" >&2
    exit 1
}
[ -x "$wallctl" ] || {
    echo "error: wallctl not built: $wallctl" >&2
    exit 1
}
for f in motion.gif transparent.gif wallpaper.png baseline-region.png; do
    [ -s "$fixtures/$f" ] || {
        echo "error: missing fixture: $fixtures/$f" >&2
        exit 1
    }
done

if [ -S "$socket" ] && "$wallctl" status >/dev/null 2>&1; then
    echo "error: a wallctl-renderer is already running; stop it before this check" >&2
    exit 1
fi

mkdir -p "$dir"
rm -f "$dir"/*
tmp="$(mktemp -d "${TMPDIR:-/tmp}/wallctl-motion-visual.XXXXXX")"
pid=""

cleanup() {
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        "$wallctl" stop --json >/dev/null 2>&1 || true
        i=0
        while [ "$i" -lt 30 ] && kill -0 "$pid" 2>/dev/null; do
            i=$((i + 1))
            sleep 0.1
        done
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
    rm -f "$socket"
    rm -rf "$tmp"
}
trap cleanup EXIT INT TERM

fail() {
    echo "error: $1" >&2
    echo "--- workspaces ---" >&2
    niri msg workspaces >&2 2>&1 || true
    echo "--- focused window ---" >&2
    niri msg focused-window >&2 2>&1 || true
    echo "--- renderer log ---" >&2
    cat "$tmp/renderer.log" >&2 2>/dev/null || true
    exit 1
}

normalized() {
    printf '%s\n' "$1" | sed -n 's/.*(\(.*\)).*/\1/p'
}

rmse() { # a b label -> prints RMSE, sets rmse_norm
    raw="$(compare -metric RMSE "$1" "$2" null: 2>&1 || true)"
    rmse_norm="$(normalized "$raw")"
    [ -n "$rmse_norm" ] || fail "cannot parse RMSE for $3: $raw"
    echo "$3 RMSE: $raw"
}

assert_ge() { # value minimum label
    awk -v v="$1" -v m="$2" 'BEGIN { exit !(v >= m) }' \
        || fail "$3 (got $1, need >= $2)"
}

assert_le() { # value maximum label
    awk -v v="$1" -v m="$2" 'BEGIN { exit !(v <= m) }' \
        || fail "$3 (got $1, need <= $2)"
}

shot() { # path
    rm -f "$1"
    niri msg action screenshot-screen --show-pointer false --path "$1" \
        >/dev/null 2>&1 || fail "screenshot failed"
    i=0
    while [ "$i" -lt 20 ] && [ ! -s "$1" ]; do
        i=$((i + 1))
        sleep 0.05
    done
    [ -s "$1" ] || fail "screenshot was not written: $1"
}

start() { # config
    : >"$tmp/renderer.log"
    WALLCTL_CONFIG="$1" "$renderer" >"$tmp/renderer.log" 2>&1 &
    pid=$!
    i=0
    while [ "$i" -lt 50 ]; do
        if "$wallctl" status --json >"$tmp/status.json" 2>/dev/null; then
            return 0
        fi
        if ! kill -0 "$pid" 2>/dev/null; then
            fail "renderer exited during startup"
        fi
        i=$((i + 1))
        sleep 0.2
    done
    fail "renderer did not become ready"
}

status() { # destination
    "$wallctl" status --json >"$1" 2>/dev/null || fail "wallctl status failed"
}

stop() {
    "$wallctl" stop --json >/dev/null 2>&1 || true
    i=0
    while [ "$i" -lt 50 ] && kill -0 "$pid" 2>/dev/null; do
        i=$((i + 1))
        sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then
        fail "renderer did not exit after stop"
    fi
    wait "$pid" 2>/dev/null || true
    pid=""
    [ ! -S "$socket" ] || fail "control socket was not removed after stop"
}

focus_wallpaper() {
    niri msg action focus-workspace 2 >/dev/null 2>&1 \
        || fail "cannot focus workspace 2"
    i=0
    while [ "$i" -lt 20 ]; do
        if niri msg workspaces 2>/dev/null \
            | grep -qE '^[[:space:]]*\*[[:space:]]*2[[:space:]]*$'; then
            return 0
        fi
        i=$((i + 1))
        sleep 0.1
    done
    fail "workspace 2 did not become focused"
}

write_config() { # source fill-mode
    cat >"$tmp/config.yaml" <<EOF
configuration:
  source: manual
wallpaper:
  source: $1
  fill-mode: $2
  background-color: "#123456"
EOF
}

focus_wallpaper

# --- Animated GIF: movement, pause freeze, resume ---
write_config "$fixtures/motion.gif" cover
start "$tmp/config.yaml"
sleep 0.8
status "$dir/status-animated.json"

shot "$tmp/m1.png"
sleep 0.4
shot "$tmp/m2.png"
sleep 0.4
shot "$tmp/m3.png"
sleep 0.4
shot "$tmp/m4.png"

"$wallctl" pause --json >/dev/null
sleep 1.0
status "$dir/status-paused.json"
shot "$tmp/p1.png"
sleep 0.5
shot "$tmp/p2.png"
sleep 0.5
shot "$tmp/p3.png"

"$wallctl" resume --json >/dev/null
sleep 0.4
shot "$tmp/r1.png"
sleep 0.4
shot "$tmp/r2.png"
sleep 0.4
shot "$tmp/r3.png"
status "$dir/status-resumed.json"
stop

width="$(identify -format '%w' "$tmp/m1.png")"
height="$(identify -format '%h' "$tmp/m1.png")"
[ "$top_bar" -lt "$height" ] || fail "top bar height $top_bar leaves no wallpaper area"
region_h=$((height - top_bar))

crop_region() { # source destination
    magick "$1" -crop "${width}x${region_h}+0+${top_bar}" +repage "$2"
}

for name in m1 m2 m3 m4 p1 p2 p3 r1 r2 r3; do
    crop_region "$tmp/$name.png" "$dir/motion-$name-region.png"
done

# A single 0.5 s gap can alias with a short frame period, so compare several
# captures and require at least one visibly different pair.
measure_spread() { # label files...
    label=$1
    shift
    max="0"
    for a in "$@"; do
        for b in "$@"; do
            if [ "$a" != "$b" ]; then
                raw="$(compare -metric RMSE "$a" "$b" null: 2>&1 || true)"
                n="$(normalized "$raw")"
                [ -n "$n" ] || fail "cannot parse RMSE for $label: $raw"
                if awk -v n="$n" -v m="$max" 'BEGIN { exit !(n > m) }'; then
                    max="$n"
                fi
            fi
        done
    done
    echo "$label max RMSE: $max"
    SPREAD="$max"
}

measure_spread "animated frames" "$dir"/motion-m*-region.png
assert_ge "$SPREAD" 0.01 "animated GIF did not visibly move"

measure_spread "paused frames" "$dir"/motion-p*-region.png
assert_le "$SPREAD" 0.001 "paused wallpaper is not frozen"

measure_spread "resumed frames" "$dir"/motion-r*-region.png
assert_ge "$SPREAD" 0.01 "resume did not restart the animation"

# --- Transparent partial frames composited over the background colour ---
focus_wallpaper
write_config "$fixtures/transparent.gif" contain
start "$tmp/config.yaml"
sleep 0.6
status "$dir/status-transparent.json"

# Contain fits the GIF by the full surface height and centres it, leaving a
# vertical band on each side. That band must be pure configured background.
image_w="$(identify -format '%W' "$fixtures/transparent.gif")"
image_h="$(identify -format '%H' "$fixtures/transparent.gif")"
canvas_w=$((height * image_w / image_h))
pad=$(((width - canvas_w) / 2))
margin=5
[ "$pad" -gt $((2 * margin)) ] || fail "transparent GIF leaves no padding band"

# The compositor may still show the previous wallpaper for one or two frames
# after the new layer surface is committed. Wait (bounded) for the expected
# padding before asserting anything about it.
attempt=0
padding_colors=0
while [ "$attempt" -lt 10 ]; do
    shot "$tmp/t1.png"
    crop_region "$tmp/t1.png" "$dir/transparent-t1-region.png"
    magick "$dir/transparent-t1-region.png" \
        -crop "$((pad - margin))x${region_h}+0+0" +repage "$tmp/padding.png"
    padding_colors="$(magick "$tmp/padding.png" -format '%k' info:)"
    if [ "$padding_colors" = "1" ]; then
        break
    fi
    attempt=$((attempt + 1))
    sleep 0.2
done
magick "$tmp/padding.png" "$dir/transparent-padding.png"
[ "$padding_colors" = "1" ] \
    || fail "transparent GIF did not present a flat background within 2s (got $padding_colors colors)"

sleep 0.3
shot "$tmp/t2.png"
sleep 0.3
shot "$tmp/t3.png"
sleep 0.3
shot "$tmp/t4.png"
for name in t2 t3 t4; do
    crop_region "$tmp/$name.png" "$dir/transparent-$name-region.png"
done
stop

padding_rgb="$(magick "$tmp/padding.png" -format '%[fx:mean.r*255],%[fx:mean.g*255],%[fx:mean.b*255]' info:)"
padding_r="$(printf '%s' "$padding_rgb" | cut -d, -f1)"
padding_g="$(printf '%s' "$padding_rgb" | cut -d, -f2)"
padding_b="$(printf '%s' "$padding_rgb" | cut -d, -f3)"
echo "transparent padding RGB: $padding_rgb"
assert_le "$(awk -v v="$padding_r" -v t=18 'BEGIN { d = v - t; print (d < 0 ? -d : d) }')" 1 \
    "transparent padding red channel is not the configured background"
assert_le "$(awk -v v="$padding_g" -v t=52 'BEGIN { d = v - t; print (d < 0 ? -d : d) }')" 1 \
    "transparent padding green channel is not the configured background"
assert_le "$(awk -v v="$padding_b" -v t=86 'BEGIN { d = v - t; print (d < 0 ? -d : d) }')" 1 \
    "transparent padding blue channel is not the configured background"

measure_spread "transparent frames" "$dir"/transparent-t*-region.png
assert_ge "$SPREAD" 0.01 "transparent GIF did not visibly move"

# The contained canvas is opaque background plus the sprite; no halo colours.
magick "$dir/transparent-t1-region.png" \
    -crop "$((canvas_w - 2 * margin))x${region_h}+$((pad + margin))+0" \
    +repage "$tmp/canvas.png"
canvas_colors="$(magick "$tmp/canvas.png" -format '%k' info:)"
echo "transparent canvas colors: $canvas_colors"
assert_le "$canvas_colors" 8 "transparent composite contains blended halo colours"

# --- Static Phase 1 wallpaper is unchanged ---
focus_wallpaper
write_config "$fixtures/wallpaper.png" cover
start "$tmp/config.yaml"
sleep 0.6
status "$dir/status-static.json"

attempt=0
while [ "$attempt" -lt 10 ]; do
    shot "$tmp/static.png"
    crop_region "$tmp/static.png" "$dir/static-region.png"
    rmse "$dir/static-region.png" "$fixtures/baseline-region.png" \
        "static wallpaper vs Phase 1 baseline"
    if awk -v v="$rmse_norm" 'BEGIN { exit !(v <= 0.001) }'; then
        break
    fi
    attempt=$((attempt + 1))
    sleep 0.2
done
stop
assert_le "$rmse_norm" 0.001 "static wallpaper changed from the Phase 1 baseline"

static_colors="$(magick "$dir/static-region.png" -format '%k' info:)"
echo "static wallpaper colors: $static_colors"
assert_ge "$static_colors" 500 "static wallpaper looks blank"

echo "motion-visual-ok"
