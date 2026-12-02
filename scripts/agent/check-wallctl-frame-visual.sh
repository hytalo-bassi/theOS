#!/bin/sh
# Visual check for the wallctl Renderer frame-source phase.
#
# Compares the desktop screenshot taken before the change with the one taken
# after it, on the same workspace, with the same wallpaper configuration.
#
# The wallpaper area is everything below the top bar. The clock in the bar is
# allowed to change; wallpaper pixels are not.
#
# Usage: check-wallctl-frame-visual.sh <artifacts-dir> [top-bar-height]
#
# The artifacts directory must contain baseline.png and after.png.
set -eu

dir="${1:-}"
top_bar="${2:-40}"

if [ -z "$dir" ]; then
    echo "usage: $0 <artifacts-dir> [top-bar-height]" >&2
    exit 2
fi

base="$dir/baseline.png"
after="$dir/after.png"

for f in "$base" "$after"; do
    if [ ! -s "$f" ]; then
        echo "error: missing screenshot: $f" >&2
        exit 1
    fi
done

for tool in magick compare identify; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "error: required tool '$tool' not found" >&2
        exit 1
    }
done

width="$(identify -format '%w' "$after")"
height="$(identify -format '%h' "$after")"
base_width="$(identify -format '%w' "$base")"
base_height="$(identify -format '%h' "$base")"

if [ "$width" != "$base_width" ] || [ "$height" != "$base_height" ]; then
    echo "error: screenshot dimensions differ: ${base_width}x${base_height} vs ${width}x${height}" >&2
    exit 1
fi

if [ "$top_bar" -ge "$height" ]; then
    echo "error: top bar height $top_bar leaves no wallpaper area" >&2
    exit 1
fi

region_height=$((height - top_bar))

tmp="$(mktemp -d "${TMPDIR:-/tmp}/wallctl-frame-visual.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT INT TERM

crop_wallpaper() {
    magick "$1" -crop "${width}x${region_height}+0+${top_bar}" +repage "$2"
}

crop_wallpaper "$base" "$tmp/baseline-wallpaper.png"
crop_wallpaper "$after" "$tmp/after-wallpaper.png"

normalized() {
    # ImageMagick prints "distance (normalized)"; extract the normalized value.
    printf '%s\n' "$1" | sed -n 's/.*(\(.*\)).*/\1/p'
}

before_after="$(compare -metric RMSE "$tmp/baseline-wallpaper.png" "$tmp/after-wallpaper.png" null: 2>&1 || true)"
before_after_norm="$(normalized "$before_after")"
if [ -z "$before_after_norm" ]; then
    echo "error: cannot parse RMSE output: $before_after" >&2
    exit 1
fi
echo "wallpaper-region RMSE(baseline, after): $before_after"

if ! awk "BEGIN { exit !($before_after_norm <= 0.001) }"; then
    echo "error: wallpaper pixels changed between baseline and after" >&2
    exit 1
fi

colors="$(magick "$tmp/after-wallpaper.png" -format '%k' info:)"
echo "wallpaper-region distinct colors: $colors"
if [ "$colors" -le 500 ]; then
    echo "error: wallpaper area looks blank (only $colors colors)" >&2
    exit 1
fi

magick -size "${width}x${region_height}" xc:black "$tmp/black.png"
visible="$(compare -metric RMSE "$tmp/after-wallpaper.png" "$tmp/black.png" null: 2>&1 || true)"
visible_norm="$(normalized "$visible")"
if [ -z "$visible_norm" ]; then
    echo "error: cannot parse RMSE output: $visible" >&2
    exit 1
fi
echo "wallpaper-region RMSE(after, black): $visible"

if ! awk "BEGIN { exit !($visible_norm >= 0.2) }"; then
    echo "error: wallpaper is not visibly rendered over the black background" >&2
    exit 1
fi

echo "visual-ok"
