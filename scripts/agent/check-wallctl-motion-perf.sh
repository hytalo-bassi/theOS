#!/bin/sh
# Performance and resource check for the wallctl renderer motion phase.
#
# Measures the real release renderer on the current session:
#   - a static wallpaper must be idle: near-zero CPU, one thread, small RSS;
#   - an animated GIF must keep bounded memory while frames advance;
#   - neither configuration may grow its resident set over the sample window.
#
# Usage: check-wallctl-motion-perf.sh <artifacts-dir>
#
# Writes the samples, status snapshots and renderer logs into the artifacts
# directory.
set -eu

root="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
cd "$root"

dir="${1:-}"
if [ -z "$dir" ]; then
    echo "usage: $0 <artifacts-dir>" >&2
    exit 2
fi

renderer="$root/wallctl-renderer/target/release/wallctl-renderer"
wallctl="$root/wallctl/target/debug/wallctl"
runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
socket="$runtime/wallctl/control.sock"
fixtures="$root/scripts/agent/fixtures/wallctl-motion"
hz="$(getconf CLK_TCK 2>/dev/null || echo 100)"

[ -x "$renderer" ] || {
    echo "error: release renderer not built: $renderer" >&2
    exit 1
}
[ -x "$wallctl" ] || {
    echo "error: wallctl not built: $wallctl" >&2
    exit 1
}
for f in motion.gif wallpaper.png; do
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
tmp="$(mktemp -d "${TMPDIR:-/tmp}/wallctl-motion-perf.XXXXXX")"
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

assert_num_le() { # value maximum label
    awk -v v="$1" -v m="$2" 'BEGIN { exit !(v <= m) }' \
        || fail "$3 (got $1, need <= $2)"
}

assert_num_ge() { # value minimum label
    awk -v v="$1" -v m="$2" 'BEGIN { exit !(v >= m) }' \
        || fail "$3 (got $1, need >= $2)"
}

write_config() { # source output
    cat >"$2" <<EOF
configuration:
  source: manual
wallpaper:
  source: $1
  fill-mode: cover
  background-color: "#123456"
EOF
}

measure() { # name config seconds report
    name=$1
    config=$2
    seconds=$3
    report=$4

    : >"$tmp/renderer.log"
    WALLCTL_CONFIG="$config" "$renderer" >"$tmp/renderer.log" 2>&1 &
    pid=$!

    i=0
    while [ "$i" -lt 50 ]; do
        if "$wallctl" status --json >"$tmp/status-start.json" 2>/dev/null; then
            break
        fi
        if ! kill -0 "$pid" 2>/dev/null; then
            fail "$name: renderer exited during startup"
        fi
        i=$((i + 1))
        sleep 0.2
    done
    [ "$i" -lt 50 ] || fail "$name: renderer did not become ready"
    sleep 1

    generation0="$("$wallctl" status --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["outputs"][0]["frame_generation"])')"
    threads="$(awk '/Threads/{print $2}' "/proc/$pid/status")"
    ticks0="$(awk '{print $14 + $15}' "/proc/$pid/stat")"
    rss0="$(awk '/VmRSS/{print $2}' "/proc/$pid/status")"

    samples="$tmp/$name.rss"
    : >"$samples"
    elapsed=0
    while [ "$elapsed" -lt "$seconds" ]; do
        sleep 1
        elapsed=$((elapsed + 1))
        awk '/VmRSS/{print $2}' "/proc/$pid/status" >>"$samples"
    done

    ticks1="$(awk '{print $14 + $15}' "/proc/$pid/stat")"
    rss_max="$(sort -n "$samples" | tail -1)"
    rss_min="$(sort -n "$samples" | head -1)"
    rss_growth=$((rss_max - rss_min))
    cpu="$(awk -v d="$((ticks1 - ticks0))" -v hz="$hz" -v s="$seconds" \
        'BEGIN { printf "%.2f", d * 100 / (hz * s) }')"

    "$wallctl" status --json >"$tmp/status-end.json"
    generation1="$("$wallctl" status --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["outputs"][0]["frame_generation"])')"

    {
        echo "configuration: $name"
        echo "source: $(sed -n 's/^  source: //p' "$config" | tail -1)"
        echo "governor: $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo n/a)"
        echo "threads: $threads"
        echo "sample_seconds: $seconds"
        echo "rss_initial_kib: $rss0"
        echo "rss_min_kib: $rss_min"
        echo "rss_max_kib: $rss_max"
        echo "rss_growth_kib: $rss_growth"
        echo "cpu_percent: $cpu"
        echo "frame_generation_start: $generation0"
        echo "frame_generation_end: $generation1"
    } >"$report"
    cat "$report"

    cp "$samples" "$dir/$name-rss-kib.txt"
    cp "$tmp/status-start.json" "$dir/$name-status-start.json"
    cp "$tmp/status-end.json" "$dir/$name-status-end.json"
    cp "$tmp/renderer.log" "$dir/$name-renderer.log"

    "$wallctl" stop --json >/dev/null 2>&1 || true
    i=0
    while [ "$i" -lt 50 ] && kill -0 "$pid" 2>/dev/null; do
        i=$((i + 1))
        sleep 0.1
    done
    kill -0 "$pid" 2>/dev/null && fail "$name: renderer did not exit after stop"
    wait "$pid" 2>/dev/null || true
    pid=""
    [ ! -S "$socket" ] || fail "$name: control socket was not removed after stop"

    # shellcheck disable=SC2034 # consumed by the caller through names below
    MEASURED_CPU="$cpu"
    MEASURED_THREADS="$threads"
    MEASURED_RSS_MAX="$rss_max"
    MEASURED_RSS_GROWTH="$rss_growth"
    MEASURED_GEN0="$generation0"
    MEASURED_GEN1="$generation1"
}

niri msg action focus-workspace 2 >/dev/null 2>&1 || true

write_config "$fixtures/wallpaper.png" "$tmp/static.yaml"
measure static "$tmp/static.yaml" 5 "$dir/static-perf.txt"
static_cpu="$MEASURED_CPU"
static_threads="$MEASURED_THREADS"
static_rss="$MEASURED_RSS_MAX"
static_growth="$MEASURED_RSS_GROWTH"
static_gen0="$MEASURED_GEN0"
static_gen1="$MEASURED_GEN1"

write_config "$fixtures/motion.gif" "$tmp/motion.yaml"
measure motion "$tmp/motion.yaml" 10 "$dir/motion-perf.txt"
motion_cpu="$MEASURED_CPU"
motion_threads="$MEASURED_THREADS"
motion_rss="$MEASURED_RSS_MAX"
motion_growth="$MEASURED_RSS_GROWTH"
motion_gen0="$MEASURED_GEN0"
motion_gen1="$MEASURED_GEN1"

echo "static: cpu=${static_cpu}% threads=${static_threads} rss=${static_rss}KiB growth=${static_growth}KiB generation=$static_gen0..$static_gen1"
echo "motion: cpu=${motion_cpu}% threads=${motion_threads} rss=${motion_rss}KiB growth=${motion_growth}KiB generation=$motion_gen0..$motion_gen1"

assert_num_le "$static_cpu" 2.0 "static wallpaper is not idle"
assert_num_le "$motion_cpu" 60.0 "animated GIF uses too much CPU"
assert_num_le "$static_rss" 32768 "static wallpaper uses too much memory"
assert_num_le "$motion_rss" 51200 "animated GIF uses too much memory"
assert_num_le "$static_growth" 4096 "static wallpaper resident set grew"
assert_num_le "$motion_growth" 4096 "animated GIF resident set grew"
[ "$static_threads" = "1" ] || fail "static renderer uses $static_threads threads, expected 1"
[ "$motion_threads" = "1" ] || fail "animated renderer uses $motion_threads threads, expected 1"
[ "$static_gen0" = "0" ] && [ "$static_gen1" = "0" ] \
    || fail "static wallpaper advanced frames ($static_gen0 -> $static_gen1)"
assert_num_ge "$((motion_gen1 - motion_gen0))" 5 \
    "animated GIF did not advance enough frames during the sample"

echo "motion-perf-ok"
