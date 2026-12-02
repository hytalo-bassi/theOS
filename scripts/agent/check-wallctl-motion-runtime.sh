#!/bin/sh
# Runtime and lifecycle check for the wallctl renderer motion phase.
#
# Starts the real release renderer on the current Wayland session and drives it
# through the real control socket:
#   - a GIF source is accepted, reported as animated and advances frames;
#   - status reports a bounded frame interval and a live deadline;
#   - pause freezes the generation and stops all timer work;
#   - resume restarts the deadline without replaying a backlog;
#   - finite loop metadata is honoured (extra repeats, absent extension once);
#   - reload switches GIF <-> static and drops the old source;
#   - a static wallpaper keeps generation 0 and near-zero CPU;
#   - stop exits the process and removes the control socket.
#
# Leaves no renderer running and removes its temporary directory.
set -eu

root="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
cd "$root"

renderer="$root/wallctl-renderer/target/release/wallctl-renderer"
wallctl="$root/wallctl/target/debug/wallctl"
runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
socket="$runtime/wallctl/control.sock"
fixtures="$root/scripts/agent/fixtures/wallctl-motion"
hz="$(getconf CLK_TCK 2>/dev/null || echo 100)"

for tool in jq awk; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "error: required tool '$tool' not found" >&2
        exit 1
    }
done

[ -x "$renderer" ] || {
    echo "error: release renderer not built: $renderer" >&2
    exit 1
}
[ -x "$wallctl" ] || {
    echo "error: wallctl not built: $wallctl" >&2
    exit 1
}
[ -f "$fixtures/motion.gif" ] && [ -f "$fixtures/finite.gif" ] \
    && [ -f "$fixtures/single.gif" ] && [ -f "$fixtures/wallpaper.png" ] || {
    echo "error: motion fixtures are missing from $fixtures" >&2
    exit 1
}

if [ -S "$socket" ] && "$wallctl" status >/dev/null 2>&1; then
    echo "error: a wallctl-renderer is already running; stop it before this check" >&2
    exit 1
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/wallctl-motion-runtime.XXXXXX")"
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
    echo "--- renderer log ---" >&2
    cat "$tmp/renderer.log" >&2 2>/dev/null || true
    exit 1
}

assert_eq() { # value expected label
    [ "$1" = "$2" ] || fail "$3 (expected '$2', got '$1')"
}

assert_num_ge() { # value minimum label
    awk -v v="$1" -v m="$2" 'BEGIN { exit !(v >= m) }' \
        || fail "$3 (got $1, need >= $2)"
}

assert_num_le() { # value maximum label
    awk -v v="$1" -v m="$2" 'BEGIN { exit !(v <= m) }' \
        || fail "$3 (got $1, need <= $2)"
}

status() {
    "$wallctl" status --json >"$tmp/status.json" 2>/dev/null \
        || fail "wallctl status failed"
}

background_layers() {
    niri msg --json layers 2>/dev/null \
        | jq -r '[.[] | select(.layer == "Background") | .namespace] | join(",")'
}

wait_for_background_layers() { # expected label
    i=0
    while [ "$i" -lt 40 ]; do
        [ "$(background_layers)" = "$1" ] && return 0
        i=$((i + 1))
        sleep 0.05
    done
    fail "$2 (got '$(background_layers)')"
}

field() {
    jq -r "$1" "$tmp/status.json"
}

cpu_ticks() {
    awk '{ print $14 + $15 }' "/proc/$pid/stat"
}

cpu_percent() { # seconds
    before=$(cpu_ticks)
    sleep "$1"
    after=$(cpu_ticks)
    awk -v d="$((after - before))" -v hz="$hz" -v s="$1" \
        'BEGIN { printf "%.2f", d * 100 / (hz * s) }'
}

write_motion() {
    cat >"$tmp/config.yaml" <<EOF
configuration:
  source: manual
wallpaper:
  source: $fixtures/motion.gif
  fill-mode: cover
  background-color: "#123456"
EOF
}

write_static() {
    cat >"$tmp/config.yaml" <<EOF
configuration:
  source: manual
wallpaper:
  source: $fixtures/wallpaper.png
  fill-mode: cover
  background-color: "#1a1a1a"
EOF
}

write_gif() { # path
    cat >"$tmp/config.yaml" <<EOF
configuration:
  source: manual
wallpaper:
  source: $1
  fill-mode: cover
  background-color: "#123456"
EOF
}

write_unset() {
    cat >"$tmp/config.yaml" <<EOF
configuration:
  source: manual
wallpaper: {}
EOF
}

write_override_gif() {
    cat >"$tmp/config.yaml" <<EOF
configuration:
  source: manual
wallpaper:
  source: $fixtures/wallpaper.png
  fill-mode: cover
  background-color: "#1a1a1a"
  outputs:
    eDP-1:
      source: $fixtures/motion.gif
      fill-mode: cover
      background-color: "#123456"
EOF
}

write_loop() { # gif path config
    cat >"$2" <<EOF
configuration:
  source: manual
wallpaper:
  source: $1
  fill-mode: cover
  background-color: "#123456"
EOF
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
    if [ -S "$socket" ]; then
        fail "control socket was not removed after stop"
    fi
}

wait_for_finish() { # label
    i=0
    while [ "$i" -lt 50 ]; do
        status
        next="$(field '.outputs[0].next_frame_in_ms')"
        [ "$next" = "null" ] && return 0
        i=$((i + 1))
        sleep 0.2
    done
    fail "$1: animation did not finish"
}

# --- GIF animation, status fields, pause and resume ---
write_motion
start "$tmp/config.yaml"
sleep 0.8

sleep 0.3
wait_for_background_layers "theos-wallpaper" \
    "GIF did not create a background layer surface"
status
assert_eq "$(field '.state')" "active" "renderer is not active"
assert_eq "$(field '.outputs[0].content_type')" "gif" "GIF content was not accepted"
assert_eq "$(field '.outputs[0].animated')" "true" "GIF source is not reported as animated"
assert_eq "$(field '.last_error')" "null" "renderer reported an error"

gen0="$(field '.outputs[0].frame_generation')"
interval="$(field '.outputs[0].frame_interval_ms')"
assert_num_ge "$interval" 33 "GIF interval is below the 30 fps floor"

sleep 1.0
status
gen1="$(field '.outputs[0].frame_generation')"
assert_num_ge "$gen1" "$((gen0 + 2))" "GIF generation did not advance"
assert_num_ge "$(field '.outputs[0].applied_generation')" "$((gen1 - 1))" \
    "animated frame was not presented"

next="$(field '.outputs[0].next_frame_in_ms')"
[ "$next" != "null" ] || fail "animated source has no next deadline"
assert_num_le "$next" "$((interval + 100))" "next deadline is too far away"

$wallctl pause --json >/dev/null
sleep 0.3
status
assert_eq "$(field '.state')" "paused" "pause did not change state"
paused_gen="$(field '.outputs[0].frame_generation')"
assert_eq "$(field '.outputs[0].next_frame_in_ms')" "null" \
    "paused source still schedules a deadline"
assert_eq "$(field '.outputs[0].animated')" "true" \
    "pause dropped the animated source"
paused_cpu="$(cpu_percent 2)"
assert_num_le "$paused_cpu" 1.0 "paused renderer is not idle"

sleep 1.0
status
assert_eq "$(field '.outputs[0].frame_generation')" "$paused_gen" \
    "paused renderer still advanced frames"
echo "paused: generation=$paused_gen cpu=${paused_cpu}%"

$wallctl resume --json >/dev/null
sleep 0.6
status
assert_eq "$(field '.state')" "active" "resume did not change state"
assert_num_ge "$(field '.outputs[0].frame_generation')" "$((paused_gen + 1))" \
    "resume did not restart animation"
assert_eq "$(field '.last_error')" "null" "resume reported an error"
echo "resumed: generation=$(field '.outputs[0].frame_generation')"
stop

# --- Finite loop semantics ---
# NETSCAPE count 1 means one extra repeat: two total passes, four frames.
write_loop "$fixtures/finite.gif" "$tmp/finite.yaml"
start "$tmp/finite.yaml"
wait_for_finish "finite loop"
status
assert_eq "$(field '.outputs[0].frame_generation')" "4" \
    "finite loop did not play exactly two passes"
assert_eq "$(field '.last_error')" "null" "finite loop reported an error"
echo "finite: generation=4 after two passes"
stop

# No loop extension: one pass, two frames.
write_loop "$fixtures/single.gif" "$tmp/single.yaml"
start "$tmp/single.yaml"
wait_for_finish "single play"
status
assert_eq "$(field '.outputs[0].frame_generation')" "2" \
    "GIF without loop extension did not play exactly once"
assert_eq "$(field '.last_error')" "null" "single play reported an error"
echo "single: generation=2 after one pass"
stop

# --- Reload transitions: GIF -> GIF, GIF -> static, static -> GIF, unset ---
write_motion
start "$tmp/config.yaml"
sleep 0.6
status
assert_eq "$(field '.outputs[0].animated')" "true" "initial reload source is not animated"

# GIF -> GIF keeps the stream running but must replace the file and frame
# source; the old transparent/finite GIF state must not leak through.
write_gif "$fixtures/transparent.gif"
reload_out="$($wallctl reload --json)"
printf '%s' "$reload_out" | jq -e '.reloaded == true' >/dev/null \
    || fail "reload GIF -> GIF did not succeed: $reload_out"
sleep 0.8
status
assert_eq "$(field '.outputs[0].content_type')" "gif" "GIF -> GIF changed content type"
assert_eq "$(field '.outputs[0].animated')" "true" "GIF -> GIF lost animation"
assert_eq "$(field '.outputs[0].source')" "$fixtures/transparent.gif" \
    "GIF -> GIF did not replace the source path"
assert_eq "$(field '.last_error')" "null" "GIF -> GIF reported an error"
gen_gif_a="$(field '.outputs[0].frame_generation')"
sleep 0.7
status
assert_num_ge "$(field '.outputs[0].frame_generation')" "$((gen_gif_a + 1))" \
    "replaced GIF did not advance"
echo "gif->gif: source=transparent.gif generation=$(field '.outputs[0].frame_generation')"

write_static
reload_out="$($wallctl reload --json)"
printf '%s' "$reload_out" | jq -e '.reloaded == true' >/dev/null \
    || fail "reload to static did not succeed: $reload_out"
sleep 0.8
status
assert_eq "$(field '.outputs[0].content_type')" "image" "reload did not resolve the static image"
assert_eq "$(field '.outputs[0].animated')" "false" "static image is still reported as animated"
assert_eq "$(field '.outputs[0].frame_generation')" "0" "static generation is not stable at 0"
assert_eq "$(field '.outputs[0].next_frame_in_ms')" "null" "static source schedules a deadline"
assert_eq "$(field '.last_error')" "null" "reload to static reported an error"

static_cpu="$(cpu_percent 3)"
assert_num_le "$static_cpu" 1.0 "static renderer is not idle"
status
assert_eq "$(field '.outputs[0].frame_generation')" "0" "static generation moved"
echo "static: generation=0 cpu=${static_cpu}%"

write_motion
reload_out="$($wallctl reload --json)"
printf '%s' "$reload_out" | jq -e '.reloaded == true' >/dev/null \
    || fail "reload back to GIF did not succeed: $reload_out"
sleep 0.8
status
assert_eq "$(field '.outputs[0].animated')" "true" "reload did not restore the GIF source"
gen_a="$(field '.outputs[0].frame_generation')"
sleep 0.7
status
assert_num_ge "$(field '.outputs[0].frame_generation')" "$((gen_a + 1))" \
    "reloaded GIF did not advance"
echo "reloaded: generation=$(field '.outputs[0].frame_generation')"

# Unset removes the source, its deadline and its layer surface.
write_unset
reload_out="$($wallctl reload --json)"
printf '%s' "$reload_out" | jq -e '.reloaded == true' >/dev/null \
    || fail "reload to unset did not succeed: $reload_out"
# Check the compositor directly before asking the renderer for status, so a
# destroy request that was never flushed cannot pass because status happens to
# dispatch it.
wait_for_background_layers "" "unset left its background layer surface behind"
sleep 0.3
status
assert_eq "$(field '.outputs[0].source')" "null" "unset still reports a source"
assert_eq "$(field '.outputs[0].content_type')" "null" "unset still reports a content type"
assert_eq "$(field '.outputs[0].animated')" "false" "unset still reports animation"
assert_eq "$(field '.outputs[0].frame_generation')" "null" "unset kept a frame source"
assert_eq "$(field '.outputs[0].next_frame_in_ms')" "null" "unset still schedules a deadline"
assert_eq "$(field '.last_error')" "null" "unset reported an error"
assert_eq "$(background_layers)" "" "unset left its background layer surface behind"
echo "unset: source=null generation=null layers=empty"

# Per-output override: global static, eDP-1 GIF. The renderer must consume the
# override through the existing wallctl validation contract.
write_override_gif
reload_out="$($wallctl reload --json)"
printf '%s' "$reload_out" | jq -e '.reloaded == true' >/dev/null \
    || fail "reload per-output override did not succeed: $reload_out"
sleep 0.8
status
assert_eq "$(field '.outputs[0].content_type')" "gif" "output override was not applied"
assert_eq "$(field '.outputs[0].source')" "$fixtures/motion.gif" \
    "output override source was not applied"
assert_eq "$(field '.outputs[0].animated')" "true" "output override is not animated"
wait_for_background_layers "theos-wallpaper" \
    "override did not recreate the background layer surface"
echo "override: source=motion.gif content_type=gif"
stop

printf 'renderer-state: commit=%s dirty=%s\n' \
    "$(git -C "$root/wallctl-renderer" rev-parse HEAD)" \
    "$(git -C "$root/wallctl-renderer" status --porcelain | wc -l) modified/untracked files"
echo "motion-runtime-ok"
