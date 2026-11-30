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

# Same as wait_for_call_text but returns the matching output, avoiding a race
# where a short animation ends between the wait and a second IPC call.
wait_for_call_text_capture() {
    needle=$1
    limit=${2:-80}
    shift 2
    i=0
    while :; do
        if call "$@" > "$stage/wait.out" 2>&1 && grep -Fq "$needle" "$stage/wait.out"; then
            cat "$stage/wait.out"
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

wait_for_call_field_eq() {
    name=$1
    expected=$2
    limit=${3:-80}
    shift 3
    i=0
    while :; do
        output=$(call "$@" 2>/dev/null || true)
        value=$(field "$output" "$name")
        if [ "$value" = "$expected" ]; then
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

write_visual_config() {
    target=$1
    width=${2:-1028}
    height=${3:-562}
    top=${4:-96}
    opacity=${5:-0.90}
    border=${6:-1}
    padding=${7:-22}
    radius=${8:-28}
    bg=${9:-"#0f171a"}
    accent=${10:-"#4ade80"}
    cols=${11:-6}
    rows=${12:-2}
    auto=${13:-true}
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<EOF
configuration:
  source: manual
appearance:
  accent-color: "$accent"
  foreground-color: "#cccccc"
  background-color: "$bg"
  corner-radius: $radius
  border-color: "#2f3642"
  border-width: $border
  panel-padding: $padding
  icon-size: 60
  font-size: 13
background:
  blur: false
  opacity: $opacity
window:
  width: $width
  height: $height
  top-margin: $top
  panel-vertical-offset: -17
  auto-height: $auto
content:
  columns: $cols
  rows: $rows
  max-results: 60
  views: [all, favorites, recent, power]
  bottom-actions: [all, favorites, recent, power]
features:
  power: true
  power-actions: [lock, logout, suspend, reboot, shutdown]
EOF
}

write_phase8_config() {
    target=$1
    variant=${2:-initial}
    write_visual_config "$target"
    if [ "$variant" = "initial" ]; then
        cat >> "$target" <<'EOF'
visual:
  animation-duration: 220
  results-fade-from: 0.42
  tile-fade-from: 0.3
  tile-selected-opacity: 0.11
  input-surface-opacity: 0.83
  muted-opacity: 0.44
  subtle-opacity: 0.51
  idle-opacity: 0.04
  hover-opacity: 0.09
  selected-opacity: 0.15
  focus-ring-opacity: 0.27
  glyph-idle-opacity: 0.62
  inactive-glyph-opacity: 0.75
  divider-opacity: 0.48
  focus-bar-opacity: 0.66
  blur-strength: 0.25
  tile-idle-surface: "#11223344"
  tile-hover-surface: "#55667788"
  tile-idle-border: "#99aabbcc"
  power-surface: "#10203040"
  focus-border-width: 2
  focus-bar-width: 30
  focus-bar-height: 3
  name-gap: 10
  section-gap: 12
  section-spacing: 14
  grid-heading-gap: 8
  nav-area-height: 44
  result-label-width: 110
  nav-icon-gap: 9
  search-glyph-size: 22
  search-text-gap: 12
  search-font-offset: 4
  heading-font-offset: 2
  nav-icon-offset: 4
  blur-max: 16
  power-item-height: 44
  power-item-radius: 10
  power-item-gap: 10
  power-item-inset: 40
  power-item-padding: 16
EOF
    else
        cat >> "$target" <<'EOF'
visual:
  animation-duration: 260
  results-fade-from: 0.46
  tile-fade-from: 0.34
  tile-selected-opacity: 0.19
  input-surface-opacity: 0.87
  muted-opacity: 0.49
  subtle-opacity: 0.56
  idle-opacity: 0.07
  hover-opacity: 0.14
  selected-opacity: 0.24
  focus-ring-opacity: 0.34
  glyph-idle-opacity: 0.68
  inactive-glyph-opacity: 0.81
  divider-opacity: 0.61
  focus-bar-opacity: 0.73
  blur-strength: 0.41
  tile-idle-surface: "#22334455"
  tile-hover-surface: "#66778899"
  tile-idle-border: "#aabbccdd"
  power-surface: "#20304050"
  focus-border-width: 3
  focus-bar-width: 34
  focus-bar-height: 4
  name-gap: 12
  section-gap: 14
  section-spacing: 16
  grid-heading-gap: 10
  nav-area-height: 48
  result-label-width: 120
  nav-icon-gap: 11
  search-glyph-size: 24
  search-text-gap: 14
  search-font-offset: 5
  heading-font-offset: 3
  nav-icon-offset: 5
  blur-max: 20
  power-item-height: 48
  power-item-radius: 12
  power-item-gap: 12
  power-item-inset: 44
  power-item-padding: 18
EOF
    fi
}

write_phase8_sessiond_fixture() {
    target=$1
    write_visual_sessiond_fixture "$target"
    yq -i '.config.launcher.animation_duration = 220
        | .config.launcher.results_fade_from = 0.42
        | .config.launcher.tile_fade_from = 0.3
        | .config.launcher.tile_selected_opacity = 0.11
        | .config.launcher.input_surface_opacity = 0.83
        | .config.launcher.muted_opacity = 0.44
        | .config.launcher.subtle_opacity = 0.51
        | .config.launcher.idle_opacity = 0.04
        | .config.launcher.hover_opacity = 0.09
        | .config.launcher.selected_opacity = 0.15
        | .config.launcher.focus_ring_opacity = 0.27
        | .config.launcher.glyph_idle_opacity = 0.62
        | .config.launcher.inactive_glyph_opacity = 0.75
        | .config.launcher.divider_opacity = 0.48
        | .config.launcher.focus_bar_opacity = 0.66
        | .config.launcher.blur_strength = 0.25
        | .config.launcher.tile_idle_surface = "#11223344"
        | .config.launcher.tile_hover_surface = "#55667788"
        | .config.launcher.tile_idle_border = "#99aabbcc"
        | .config.launcher.power_surface = "#10203040"
        | .config.launcher.focus_border_width = 2
        | .config.launcher.focus_bar_width = 30
        | .config.launcher.focus_bar_height = 3
        | .config.launcher.name_gap = 10
        | .config.launcher.section_gap = 12
        | .config.launcher.section_spacing = 14
        | .config.launcher.grid_heading_gap = 8
        | .config.launcher.nav_area_height = 44
        | .config.launcher.result_label_width = 110
        | .config.launcher.nav_icon_gap = 9
        | .config.launcher.search_glyph_size = 22
        | .config.launcher.search_text_gap = 12
        | .config.launcher.search_font_offset = 4
        | .config.launcher.heading_font_offset = 2
        | .config.launcher.nav_icon_offset = 4
        | .config.launcher.blur_max = 16
        | .config.launcher.power_item_height = 44
        | .config.launcher.power_item_radius = 10
        | .config.launcher.power_item_gap = 10
        | .config.launcher.power_item_inset = 40
        | .config.launcher.power_item_padding = 16' "$target"
}

start_phase8_sessiond() {
    bindir=$(find_bindir)
    export PATH="$bindir:$PATH"
    write_phase8_sessiond_fixture "$stage/config/theos/config.yaml"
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
            fail "phase 8 sessiond did not own org.theos.Session1"
        fi
        sleep 0.1
    done
}

phase8_changed_writes() {
    while IFS='|' read -r key type value; do
        [ -n "$key" ] || continue
        theosctl set "config.launcher.$key" "$type:$value" --wait-durable \
            > "$stage/phase8-set.log" 2>&1 || {
                cat "$stage/phase8-set.log" >&2
                fail "failed to set config.launcher.$key"
            }
    done <<'EOF'
animation_duration|int|260
results_fade_from|float|0.46
tile_fade_from|float|0.34
tile_selected_opacity|float|0.19
input_surface_opacity|float|0.87
muted_opacity|float|0.49
subtle_opacity|float|0.56
idle_opacity|float|0.07
hover_opacity|float|0.14
selected_opacity|float|0.24
focus_ring_opacity|float|0.34
glyph_idle_opacity|float|0.68
inactive_glyph_opacity|float|0.81
divider_opacity|float|0.61
focus_bar_opacity|float|0.73
blur_strength|float|0.41
tile_idle_surface|string|#22334455
tile_hover_surface|string|#66778899
tile_idle_border|string|#aabbccdd
power_surface|string|#20304050
focus_border_width|int|3
focus_bar_width|int|34
focus_bar_height|int|4
name_gap|int|12
section_gap|int|14
section_spacing|int|16
grid_heading_gap|int|10
nav_area_height|int|48
result_label_width|int|120
nav_icon_gap|int|11
search_glyph_size|int|24
search_text_gap|int|14
search_font_offset|int|5
heading_font_offset|int|3
nav_icon_offset|int|5
blur_max|int|20
power_item_height|int|48
power_item_radius|int|12
power_item_gap|int|12
power_item_inset|int|44
power_item_padding|int|18
EOF
}

phase8_expected_config() {
    if [ "$1" = initial ]; then
        cat <<'EOF'
animation|220
resultsFadeFrom|0.42
tileFadeFrom|0.3
tileSelectedOpacity|0.11
inputSurfaceOpacity|0.83
mutedOpacity|0.44
subtleOpacity|0.51
idleOpacity|0.04
hoverOpacity|0.09
selectedOpacity|0.15
focusRingOpacity|0.27
glyphIdleOpacity|0.62
inactiveGlyphOpacity|0.75
dividerOpacity|0.48
focusBarOpacity|0.66
blurStrength|0.25
blurMax|16
focusBorderWidth|2
focusBarWidth|30
focusBarHeight|3
nameGap|10
sectionGap|12
sectionSpacing|14
gridHeadingGap|8
navAreaHeight|44
resultLabelWidth|110
navIconGap|9
searchGlyphSize|22
searchTextGap|12
searchFontOffset|4
headingFontOffset|2
navIconOffset|4
powerItemHeight|44
powerItemRadius|10
powerItemGap|10
powerItemInset|40
powerItemPadding|16
tileIdle|#11223344
tileHover|#55667788
tileIdleBorder|#99aabbcc
powerSurface|#10203040
EOF
    elif [ "$1" = changed ]; then
        cat <<'EOF'
animation|260
resultsFadeFrom|0.46
tileFadeFrom|0.34
tileSelectedOpacity|0.19
inputSurfaceOpacity|0.87
mutedOpacity|0.49
subtleOpacity|0.56
idleOpacity|0.07
hoverOpacity|0.14
selectedOpacity|0.24
focusRingOpacity|0.34
glyphIdleOpacity|0.68
inactiveGlyphOpacity|0.81
dividerOpacity|0.61
focusBarOpacity|0.73
blurStrength|0.41
blurMax|20
focusBorderWidth|3
focusBarWidth|34
focusBarHeight|4
nameGap|12
sectionGap|14
sectionSpacing|16
gridHeadingGap|10
navAreaHeight|48
resultLabelWidth|120
navIconGap|11
searchGlyphSize|24
searchTextGap|14
searchFontOffset|5
headingFontOffset|3
navIconOffset|5
powerItemHeight|48
powerItemRadius|12
powerItemGap|12
powerItemInset|44
powerItemPadding|18
tileIdle|#22334455
tileHover|#66778899
tileIdleBorder|#aabbccdd
powerSurface|#20304050
EOF
    elif [ "$1" = invalid ]; then
        cat <<'EOF'
animation|180
resultsFadeFrom|0.42
tileFadeFrom|0.3
tileSelectedOpacity|0.11
inputSurfaceOpacity|0.83
mutedOpacity|0.44
subtleOpacity|0.51
idleOpacity|0.06
hoverOpacity|0.09
selectedOpacity|0.15
focusRingOpacity|0.27
glyphIdleOpacity|0.62
inactiveGlyphOpacity|0.75
dividerOpacity|0.48
focusBarOpacity|0.66
blurStrength|0.25
blurMax|16
focusBorderWidth|2
focusBarWidth|30
focusBarHeight|3
nameGap|10
sectionGap|12
sectionSpacing|14
gridHeadingGap|8
navAreaHeight|40
resultLabelWidth|110
navIconGap|9
searchGlyphSize|22
searchTextGap|12
searchFontOffset|4
headingFontOffset|2
navIconOffset|4
powerItemHeight|44
powerItemRadius|10
powerItemGap|10
powerItemInset|40
powerItemPadding|16
tileIdle|#61262b36
tileHover|#55667788
tileIdleBorder|#99aabbcc
powerSurface|#10203040
EOF
    elif [ "$1" = defaults ]; then
        cat <<'EOF'
animation|180
resultsFadeFrom|0.55
tileFadeFrom|0.35
tileSelectedOpacity|0.14
inputSurfaceOpacity|0.92
mutedOpacity|0.55
subtleOpacity|0.6
idleOpacity|0.06
hoverOpacity|0.12
selectedOpacity|0.18
focusRingOpacity|0.3
glyphIdleOpacity|0.7
inactiveGlyphOpacity|0.88
dividerOpacity|0.55
focusBarOpacity|0.7
blurStrength|0.35
blurMax|12
focusBorderWidth|1
focusBarWidth|24
focusBarHeight|2
nameGap|8
sectionGap|8
sectionSpacing|10
gridHeadingGap|6
navAreaHeight|40
resultLabelWidth|96
navIconGap|6
searchGlyphSize|18
searchTextGap|10
searchFontOffset|3
headingFontOffset|1
navIconOffset|3
powerItemHeight|38
powerItemRadius|8
powerItemGap|8
powerItemInset|36
powerItemPadding|14
tileIdle|#61262b36
tileHover|#8c3d424f
tileIdleBorder|#1fffffff
powerSurface|#bf33363d
EOF
    else
        fail "unknown phase 8 expected config variant: $1"
    fi
}

phase8_check_config() {
    report=$1
    variant=$2
    phase8_expected_config "$variant" > "$stage/phase8-expected-config"
    while IFS='|' read -r key value; do
        [ -n "$key" ] || continue
        expect_field "$report" "$key" "$value" "config field $key"
    done < "$stage/phase8-expected-config"
}

phase8_check_widgets() {
    variant=$1
    cfg=$(call config)
    search=$(call search)
    grid=$(call grid)
    bottom=$(call bottom)
    power=$(call power)
    animation=$(call animation)
    layout=$(call layout)

    phase8_check_config "$cfg" "$variant"

    if [ "$variant" = initial ]; then
        search_surface=0.83
        search_border=2
        search_glyph=22
        search_gap=12
        search_offset=4
        search_size=17
        nav_icon_size=17
        nav_gap=9
        nav_inactive=0.75
        nav_area=44
        result_width=110
        selected_surface=0.15
        tile_surface='#11223344'
        tile_hover='#55667788'
        tile_focus=0.66
        tile_name_gap=10
        power_height=44
        power_radius=10
        power_gap=10
        power_inset=40
        power_padding=16
        power_surface='#10203040'
        animation_duration=220
        animation_fade=0.42
    elif [ "$variant" = changed ]; then
        search_surface=0.87
        search_border=3
        search_glyph=24
        search_gap=14
        search_offset=5
        search_size=18
        nav_icon_size=18
        nav_gap=11
        nav_inactive=0.81
        nav_area=48
        result_width=120
        selected_surface=0.24
        tile_surface='#22334455'
        tile_hover='#66778899'
        tile_focus=0.73
        tile_name_gap=12
        power_height=48
        power_radius=12
        power_gap=12
        power_inset=44
        power_padding=18
        power_surface='#20304050'
        animation_duration=260
        animation_fade=0.46
    elif [ "$variant" = invalid ]; then
        search_surface=0.83
        search_border=2
        search_glyph=22
        search_gap=12
        search_offset=4
        search_size=17
        nav_icon_size=17
        nav_gap=9
        nav_inactive=0.75
        nav_area=40
        result_width=110
        selected_surface=0.15
        tile_surface='#61262b36'
        tile_hover='#55667788'
        tile_focus=0.66
        tile_name_gap=10
        power_height=44
        power_radius=10
        power_gap=10
        power_inset=40
        power_padding=16
        power_surface='#10203040'
        animation_duration=180
        animation_fade=0.42
    elif [ "$variant" = defaults ]; then
        search_surface=0.92
        search_border=1
        search_glyph=18
        search_gap=10
        search_offset=3
        search_size=16
        nav_icon_size=16
        nav_gap=6
        nav_inactive=0.88
        nav_area=40
        result_width=96
        selected_surface=0.18
        tile_surface='#61262b36'
        tile_hover='#8c3d424f'
        tile_focus=0.7
        tile_name_gap=8
        power_height=38
        power_radius=8
        power_gap=8
        power_inset=36
        power_padding=14
        power_surface='#bf33363d'
        animation_duration=180
        animation_fade=0.55
    else
        fail "unknown phase 8 widget variant: $variant"
    fi

    expect_field "$search" surfaceOpacity "$search_surface" "search surface opacity"
    expect_field "$search" borderWidth "$search_border" "search border width"
    expect_field "$search" glyphSize "$search_glyph" "search glyph size"
    expect_field "$search" textGap "$search_gap" "search text gap"
    expect_field "$search" fontOffset "$search_offset" "search font offset"
    expect_field "$search" size "$search_size" "search input size"

    must_contain "$grid" "baseSurface=$tile_surface" "grid idle surface did not reload"
    must_contain "$grid" "hoverSurface=$tile_hover" "grid hover surface did not reload"
    must_contain "$grid" "focusBar=$tile_focus" "grid focus bar opacity did not reload"
    must_contain "$grid" "nameGap=$tile_name_gap" "grid name gap did not reload"

    expect_field "$bottom" activeSurfaceOpacity "$selected_surface" "active navigation surface"
    expect_field "$bottom" areaHeight "$nav_area" "navigation area height"
    expect_field "$bottom" resultWidth "$result_width" "result label width"
    must_contain "$bottom" "iconSize=$nav_icon_size" "navigation icon size did not reload"
    must_contain "$bottom" "iconGap=$nav_gap" "navigation icon gap did not reload"
    must_contain "$bottom" "inactiveOpacity=$nav_inactive" "navigation inactive opacity did not reload"

    must_not_contain "$power" "content=false" "power view was not instantiated"
    expect_field "$power" height "$power_height" "power item height"
    expect_field "$power" radius "$power_radius" "power item radius"
    expect_field "$power" gap "$power_gap" "power item gap"
    expect_field "$power" inset "$power_inset" "power item inset"
    expect_field "$power" padding "$power_padding" "power item padding"
    must_contain "$power" "surface=$power_surface" "power surface did not reload"

    expect_field "$animation" duration "$animation_duration" "animation duration"
    must_contain "$animation" "resultsFadeFrom=$animation_fade" "result fade start did not reload"
    expect_field "$layout" navSpacing 7 "derived navigation spacing"
    expect_field "$layout" navHeight 31 "derived navigation button height"
    expect_field "$layout" separators true "layout dividers"

    echo "$cfg"
    echo "$search"
    echo "$grid"
    echo "$bottom"
    echo "$power"
    echo "$animation"
    echo "$layout"
}

phase8_snapshot_state() {
    prefix=$1
    call stats > "$stage/phase8-$prefix-stats"
    call status > "$stage/phase8-$prefix-status"
    call probe > "$stage/phase8-$prefix-probe"
}

phase8_assert_state_preserved() {
    before_stats=$(cat "$stage/phase8-before-stats")
    after_stats=$(cat "$stage/phase8-after-stats")
    before_status=$(cat "$stage/phase8-before-status")
    after_status=$(cat "$stage/phase8-after-status")
    before_probe=$(cat "$stage/phase8-before-probe")
    after_probe=$(cat "$stage/phase8-after-probe")

    for name in core content windows catalogInit catalogScans searches delegates icons \
        iconFailures activations launches views; do
        expected=$(field "$before_stats" "$name")
        expect_field "$after_stats" "$name" "$expected" "lifecycle counter $name changed"
    done

    for name in visible view query selected results content; do
        expected=$(field "$before_status" "$name")
        expect_field "$after_status" "$name" "$expected" "launcher state $name changed"
    done

    expect_field "$after_probe" windows 1 "window count after reload"
    expect_field "$after_probe" windowVisible true "window visibility after reload"

    call unfreezeCatalogWatch >/dev/null 2>&1 || true

    echo "$after_stats"
    echo "$after_status"
    echo "$after_probe"
}

phase8_wait_stats_stable() {
    i=0
    stable=0
    previous=""
    while :; do
        stats=$(call stats 2>/dev/null || true)
        current="$(field "$stats" catalogScans)|$(field "$stats" searches)"
        current="$current|$(field "$stats" delegates)|$(field "$stats" icons)"
        if [ "$current" = "$previous" ]; then
            stable=$((stable + 1))
        else
            stable=0
        fi
        previous=$current
        if [ "$stable" -ge 12 ]; then
            return 0
        fi
        i=$((i + 1))
        if [ "$i" -gt 200 ]; then
            printf '%s\n' "$stats" >&2
            fail "timed out waiting for phase 8 lifecycle counters to settle"
        fi
        sleep 0.25
    done
}

phase8_prepare_visible_state() {
    expect "$(call show)" shown "phase 8 show"
    wait_for_call_field_min entries 30 100 grid
    wait_for_call_field_min delegates 15 100 stats
    expect "$(call query theos)" accepted "phase 8 query"
    wait_for_call_text "results=30" 100 status
    expect "$(call select 0)" "selected=0" "phase 8 keyboard selection"
    expect "$(call view power)" power "phase 8 power view"
    must_not_contain "$(call power)" "content=false" "power view was not instantiated"
    expect "$(call view all)" all "phase 8 return to all view"
    phase8_wait_stats_stable
    expect "$(call freezeCatalogWatch)" "catalogWatch=frozen" \
        "phase 8 catalog watch freeze"
}

phase8_expect_set_failure() {
    key=$1
    spec=$2
    if theosctl set "config.launcher.$key" "$spec" --wait-durable \
        > "$stage/phase8-invalid-set.log" 2>&1; then
        cat "$stage/phase8-invalid-set.log" >&2
        fail "invalid canonical write was accepted: $key=$spec"
    fi
}

write_visual_sessiond_fixture() {
    target=$1
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<'EOF'
schema_version: 1
config:
  launcher:
    accent_color: "#4ade80"
    foreground_color: "#cccccc"
    background_color: "#181b22"
    corner_radius: 20
    border_color: "#334455"
    border_width: 2
    panel_padding: 22
    icon_size: 44
    font_size: 13
    blur_enabled: false
    background_opacity: 0.9
    panel_width: 780
    panel_height: 520
    panel_top_margin: 110
    columns: 5
    max_results: 60
    views: [all, favorites, recent, power]
    bottom_actions: [all, favorites, recent, power]
    power_enabled: true
    power_actions: [lock, logout, suspend, reboot, shutdown]
EOF
}

start_visual_sessiond() {
    bindir=$(find_bindir)
    export PATH="$bindir:$PATH"
    write_visual_sessiond_fixture "$stage/config/theos/config.yaml"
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
            fail "visual sessiond did not own org.theos.Session1"
        fi
        sleep 0.1
    done
}

capture_screen() {
    dest=$1
    marker=$(mktemp "${TMPDIR:-/tmp}/theos-shot-marker.XXXXXX")
    niri msg action screenshot-screen >/dev/null 2>&1 \
        || fail "niri screenshot-screen is required for visual evidence"
    i=0
    while :; do
        shot=$(find "${HOME}/Pictures/Screenshots" -maxdepth 1 -type f -name '*.png' \
            -newer "$marker" 2>/dev/null | sort | tail -1)
        [ -n "$shot" ] && break
        i=$((i + 1))
        if [ "$i" -gt 80 ]; then
            fail "timed out waiting for a native Niri screenshot"
        fi
        sleep 0.2
    done
    cp "$shot" "$dest"
    rm -f "$marker"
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
    wait_for_call_text "windowVisible=false" 30 probe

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
    wait_for_call_text "windowVisible=false" 30 probe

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

assert_layout_health() {
    report=$1
    search_bottom=$(field "$report" searchBottom)
    content_top=$(field "$report" contentTop)
    content_bottom=$(field "$report" contentBottom)
    bottom_top=$(field "$report" bottomTop)
    bottom_bottom=$(field "$report" bottomBottom)
    card_y=$(field "$report" y)
    card_size=$(field "$report" card)
    card_h=${card_size#*x}
    card_bottom=$((card_y + card_h))
    padding=$(field "$report" padding)

    [ "$content_top" -gt "$search_bottom" ] \
        || fail "search and content overlap: $report"
    [ "$bottom_top" -gt "$content_bottom" ] \
        || fail "content and bottom navigation overlap: $report"
    [ "$bottom_bottom" -ge "$bottom_top" ] \
        || fail "bottom navigation has negative height: $report"
    [ $((bottom_bottom + padding)) -le "$card_bottom" ] \
        || fail "bottom navigation is clipped by the card edge: $report"
}

inner_layout() {
    write_visual_config "$stage/config.yaml" 1028 562 96 0.90 1 22 28 "#0f171a" "#4ade80" 6 2 false
    generate_apps "$stage/data/applications" 12
    launch_qs "$stage/config.yaml"
    expect "$(call show)" shown "layout show"
    wait_for_call_field_min delegates 1 100 stats

    layout=$(call layout)
    window=$(field "$layout" window)
    card=$(field "$layout" card)
    expect "$card" "1028x562" "configured card size"
    expect "$(field "$layout" radius)" 28 "configured radius"
    expect "$(field "$layout" border)" "1:#2f3642" "configured border"
    expect "$(field "$layout" bg)" "#0f171a" "configured background"
    expect "$(field "$layout" opacity)" "0.9" "configured opacity"
    expect "$(field "$layout" blur)" false "blur off by default"
    expect "$(field "$layout" padding)" 22 "configured padding"
    expect "$(field "$layout" separators)" true "section dividers"

    window_w=${window%%x*}
    window_h=${window#*x}
    card_w=${card%%x*}
    card_h=${card#*x}
    expected_x=$(( (window_w - card_w) / 2 ))
    expected_y=$(( (window_h - card_h) / 2 ))
    actual_x=$(field "$layout" x)
    actual_y=$(field "$layout" y)
    if [ "$actual_x" -ne "$expected_x" ] && [ "$actual_x" -ne "$((expected_x + 1))" ]; then
        fail "card not horizontally centered: x=$actual_x expected=$expected_x"
    fi
    if [ "$actual_y" -ne "$expected_y" ] && [ "$actual_y" -ne "$((expected_y + 1))" ] && [ "$actual_y" -ne "$((expected_y - 1))" ]; then
        fail "card not vertically centered: y=$actual_y expected=$expected_y"
    fi
    search_bottom=$(field "$layout" searchBottom)
    content_top=$(field "$layout" contentTop)
    content_bottom=$(field "$layout" contentBottom)
    bottom_top=$(field "$layout" bottomTop)
    [ "$content_top" -gt "$search_bottom" ] || fail "search and content overlap"
    [ "$bottom_top" -gt "$content_bottom" ] || fail "content and bottom navigation overlap"

    echo "$layout"
    echo "LAUNCHER_LAYOUT_OK"
}

inner_visual_config() {
    write_visual_config "$stage/config.yaml" 700 500 80 0.88 2 16
    generate_apps "$stage/data/applications" 12
    launch_qs "$stage/config.yaml"
    expect "$(call show)" shown "visual config show"
    wait_for_call_field_min delegates 1 100 stats

    before=$(call layout)
    expect "$(field "$before" card)" "700x500" "initial configured size"
    expect "$(field "$before" y)" 80 "initial top margin"
    expect "$(field "$before" border)" "2:#2f3642" "initial border"
    expect "$(field "$before" opacity)" "0.88" "initial opacity"
    expect "$(field "$before" padding)" 16 "initial padding"

    yq -i '.window.width = 820 | .window.height = 560 | .window.top-margin = 120
        | .appearance.border-color = "#445566" | .appearance.border-width = 3
        | .appearance.panel-padding = 24 | .background.opacity = 0.8' "$stage/config.yaml"
    i=0
    while :; do
        after=$(call layout 2>/dev/null || true)
        if [ "$(field "$after" card)" = "820x560" ] \
            && [ "$(field "$after" y)" = 120 ] \
            && [ "$(field "$after" border)" = "3:#445566" ] \
            && [ "$(field "$after" padding)" = 24 ] \
            && [ "$(field "$after" opacity)" = "0.8" ]; then
            break
        fi
        i=$((i + 1))
        if [ "$i" -gt 100 ]; then
            printf '%s\n' "$after" >&2
            fail "timed out waiting for visual config hot reload"
        fi
        sleep 0.1
    done

    cfg=$(call config)
    for token in 'panel=820x560' 'top=120' 'borderColor=#445566' 'borderWidth=3' \
        'padding=24' 'opacity=0.8'; do
        must_contain "$cfg" "$token" "missing $token in config report"
    done

    echo "$before"
    echo "$after"
    echo "$cfg"
    echo "LAUNCHER_VISUAL_CONFIG_OK"
}

inner_visual_sessiond() {
    write_sessiond_selector "$stage/config.yaml"
    generate_apps "$stage/data/applications" 12
    start_visual_sessiond
    launch_qs "$stage/config.yaml"
    wait_for_call_text "status=sessiond-connected" 150 config

    expect "$(call show)" shown "visual sessiond show"
    wait_for_call_field_min delegates 1 100 stats
    layout=$(call layout)
    cfg=$(call config)
    expect "$(field "$layout" card)" "780x520" "canonical card size"
    expect "$(field "$layout" y)" 110 "canonical top margin"
    expect "$(field "$layout" border)" "2:#334455" "canonical border"
    expect "$(field "$layout" padding)" 22 "canonical padding"
    expect "$(field "$layout" opacity)" "0.9" "canonical opacity"
    for token in 'panel=780x520' 'top=110' 'borderColor=#334455' 'padding=22'; do
        must_contain "$cfg" "$token" "missing $token in canonical config report"
    done

    echo "$layout"
    echo "$cfg"
    echo "LAUNCHER_VISUAL_SESSIOND_OK"
}

inner_visual() {
    artifacts="$root/docs/evidence/task-20261129-launcher-redesign-phase2/criteria/crit-visual/artifacts"
    mkdir -p "$artifacts"
    write_visual_config "$stage/config.yaml"
    generate_apps "$stage/data/applications" 12
    launch_qs "$stage/config.yaml"
    capture_screen "$artifacts/hidden.png"

    expect "$(call show)" shown "visual show"
    wait_for_call_field_min delegates 1 100 stats
    sleep 0.4
    layout=$(call layout)
    capture_screen "$artifacts/visible.png"
    {
        echo "head=$(git -C "$root" rev-parse HEAD)"
        echo "layout=$layout"
        echo "status=$(call status)"
        echo "config=$(call config)"
        echo "probe=$(call probe)"
    } > "$artifacts/runtime.log"

    difference=$(compare -metric AE "$artifacts/hidden.png" "$artifacts/visible.png" null: 2>&1 || true)
    difference=${difference%%.*}
    case "$difference" in
        ''|*[!0-9]*) fail "cannot compare visual screenshots: $difference" ;;
    esac
    [ "$difference" -gt 10000 ] \
        || fail "hidden and visible screenshots differ by only $difference pixels"

    printf 'pixel-difference=%s\n' "$difference"
    echo "$layout"
    echo "LAUNCHER_VISUAL_OK"
}

inner_search() {
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["search-height"] = 52 | .appearance["font-family"] = "FiraCode Nerd Font"' \
        "$stage/config.yaml"
    generate_apps "$stage/data/applications" 12
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "search show"
    wait_for_call_field_min delegates 1 100 stats

    search=$(call search)
    layout=$(call layout)
    expect_field "$search" height 52 "configured search height"
    expect_field "$search" radius 16 "rounded search surface"
    expect_field "$search" focused true "automatic input focus"
    expect_field "$search" icon true "search icon"
    expect_field "$search" padding 14 "derived inner padding"
    expect_field "$search" size 16 "readable input text size"
    must_contain "$search" 'placeholder=Search applications...' \
        "missing search placeholder"
    must_contain "$search" 'font=FiraCode Nerd Font' \
        "search font does not match the topbar convention"
    must_contain "$search" 'border=#4ade80' \
        "focused search border does not use the accent colour"
    must_contain "$search" 'surface=#' "search surface has no explicit contrast colour"

    # Query text must follow the shared Controller state in both directions.
    expect "$(call query theos-test-002)" accepted "query"
    wait_for_call_text "results=1" 80 status
    search=$(call search)
    expect_field "$search" text theos-test-002 "query text synchronized into the field"
    expect_field "$search" placeholder - "placeholder hidden while typing"

    # Enter-to-launch and navigation still use the unchanged key path.
    expect "$(call key Down)" "selected=0" "down with one result"
    expect "$(call setDryRun true)" "dryRun=true" "dry-run mode"
    launched=$(call key Return)
    must_contain "$launched" "dry-run:" "Return did not activate selection"
    expect_field "$(call status)" visible false "visibility after launch"

    expect "$(call show)" shown "show after launch"
    expect_field "$(call search)" focused true "focus restored on next activation"

    echo "$layout"
    echo "$search"
    echo "$launched"
    echo "LAUNCHER_SEARCH_OK"
}

inner_search_config() {
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["search-height"] = 40 | .appearance["font-family"] = "Monospace"' \
        "$stage/config.yaml"
    generate_apps "$stage/data/applications" 12
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "search config show"
    wait_for_call_field_min delegates 1 100 stats
    before=$(call search)
    expect_field "$before" height 40 "initial search height"
    must_contain "$before" 'font=Monospace' "initial search font"

    yq -i '.appearance["search-height"] = 60 | .appearance["font-family"] = "FiraCode Nerd Font"' \
        "$stage/config.yaml"
    i=0
    while :; do
        after=$(call search 2>/dev/null || true)
        if [ "$(field "$after" height)" = 60 ] \
            && printf '%s' "$after" | grep -Fq 'font=FiraCode Nerd Font'; then
            break
        fi
        i=$((i + 1))
        if [ "$i" -gt 100 ]; then
            printf '%s\n' "$after" >&2
            fail "timed out waiting for search config hot reload"
        fi
        sleep 0.1
    done

    cfg=$(call config)
    for token in 'searchHeight=60' 'font=FiraCode Nerd Font'; do
        must_contain "$cfg" "$token" "missing $token in config report"
    done

    echo "$before"
    echo "$after"
    echo "$cfg"
    echo "LAUNCHER_SEARCH_CONFIG_OK"
}

inner_search_sessiond() {
    write_sessiond_selector "$stage/config.yaml"
    generate_apps "$stage/data/applications" 12
    write_visual_sessiond_fixture "$stage/config/theos/config.yaml"
    yq -i '.config.launcher.search_height = 56 | .config.launcher.font_family = "DejaVu Sans Mono"' \
        "$stage/config/theos/config.yaml"

    bindir=$(find_bindir)
    export PATH="$bindir:$PATH"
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
            fail "search sessiond did not own org.theos.Session1"
        fi
        sleep 0.1
    done

    launch_qs "$stage/config.yaml"
    wait_for_call_text "status=sessiond-connected" 150 config
    expect "$(call show)" shown "search sessiond show"
    wait_for_call_field_min delegates 1 100 stats

    search=$(call search)
    cfg=$(call config)
    expect_field "$search" height 56 "canonical search height"
    must_contain "$search" 'font=DejaVu Sans Mono' "canonical search font"
    must_contain "$cfg" 'searchHeight=56' "canonical config report height"
    must_contain "$cfg" 'font=DejaVu Sans Mono' "canonical config report font"

    echo "$search"
    echo "$cfg"
    echo "LAUNCHER_SEARCH_SESSIOND_OK"
}

inner_search_visual() {
    artifacts="$root/docs/evidence/task-20261129-launcher-redesign-phase3/criteria/crit-search-visual/artifacts"
    mkdir -p "$artifacts"
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["search-height"] = 60' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 12
    launch_qs "$stage/config.yaml"

    capture_screen "$artifacts/hidden.png"
    expect "$(call show)" shown "search visual show"
    wait_for_call_field_min delegates 1 100 stats
    sleep 0.4
    layout=$(call layout)
    search=$(call search)
    capture_screen "$artifacts/visible.png"
    {
        echo "head=$(git -C "$root" rev-parse HEAD)"
        echo "layout=$layout"
        echo "search=$search"
        echo "status=$(call status)"
        echo "config=$(call config)"
    } > "$artifacts/runtime.log"

    python3 - "$artifacts/hidden.png" "$artifacts/visible.png" "$search" <<'PY'
import subprocess
import sys

hidden, visible, report = sys.argv[1:]


def value(report, key):
    for token in report.split():
        if token.startswith(key + "="):
            return token.split("=", 1)[1]
    return None


height = int(value(report, "height"))
surface = value(report, "surface")
if not surface or not surface.startswith("#"):
    raise SystemExit(f"search diagnostic has no surface colour: {report}")
target = tuple(int(surface[i:i + 2], 16) for i in (1, 3, 5))
width, screen_height = 1366, 768


def pixels(path):
    raw = subprocess.check_output(["magick", path, "-depth", "8", "rgb:-"])
    return raw


def colour(raw, x, y):
    index = (y * width + x) * 3
    return raw[index], raw[index + 1], raw[index + 2]


def panel_bounds(raw):
    def near(x, y):
        r, g, b = colour(raw, x, y)
        return 20 <= r <= 30 and 23 <= g <= 32 and 28 <= b <= 38

    rows = [y for y in range(screen_height)
            if sum(near(x, y) for x in range(200, 1200)) > 700]
    if not rows:
        raise SystemExit("no launcher panel found in the captured screenshot")
    top, bottom = min(rows), max(rows)
    cols = [x for x in range(width)
            if sum(near(x, y) for y in range(top, bottom + 1)) > 400]
    if not cols:
        raise SystemExit("no launcher panel columns found")
    return min(cols), max(cols), top, bottom


def band(raw, bounds):
    left, right, top, bottom = bounds
    counts = []
    start = max(0, top - 60)
    end = min(bottom, top + 220)
    for y in range(start, end):
        matches = sum(
            1 for x in range(left + 80, right - 80)
            if all(abs(colour(raw, x, y)[channel] - target[channel]) <= 3
                   for channel in range(3))
        )
        counts.append((y, matches))
    runs, current = [], []
    for y, matches in counts:
        if matches > 500:
            current.append(y)
        elif current:
            runs.append(current)
            current = []
    if current:
        runs.append(current)
    # Text and glyph rows interrupt the otherwise full-width surface; bridge
    # those short gaps so the whole input is measured as one band.
    merged = []
    for run in runs:
        if merged and run[0] - merged[-1][-1] <= 15:
            merged[-1].extend(run)
        else:
            merged.append(list(run))
    return max(merged, key=len) if merged else []


visible_raw = pixels(visible)
hidden_raw = pixels(hidden)
bounds = panel_bounds(visible_raw)
run = band(visible_raw, bounds)
hidden_run = band(hidden_raw, bounds)
if len(run) < height - 8 or len(run) > height + 4:
    raise SystemExit(
        f"search band height {len(run)} does not match configured {height}"
    )
if len(hidden_run) > 8:
    raise SystemExit(f"search surface also present while hidden: {len(hidden_run)} rows")
print(f"panel={bounds[0]}..{bounds[1]}x{bounds[2]}..{bounds[3]} "
      f"surface={surface} band={run[0]}..{run[-1]} rows={len(run)}")
PY

    echo "$layout"
    echo "$search"
    echo "LAUNCHER_SEARCH_VISUAL_OK"
}

inner_grid() {
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "grid show"
    wait_for_call_field_min delegates 15 100 grid

    grid=$(call grid)
    cfg=$(call config)
    stats=$(call stats)

    expect_field "$grid" columns 5 "grid columns"
    expect_field "$grid" rows 3 "three visible rows at default panel size"
    expect_field "$grid" cellWidth 144 "uniform grid cell width"
    expect_field "$grid" cellHeight 104 "icon-size plus fixed label budget"
    expect_field "$grid" spacing 5 "padding-derived tile spacing"
    expect_field "$grid" tileRadius 12 "derived rounded tile radius"
    expect_field "$grid" iconSize 52 "large default icon"
    expect_field "$grid" entries 30 "catalog entry count"
    expect_field "$grid" visible 15 "bounded visible slice"
    expect_field "$grid" capacity 15 "bounded grid capacity"
    expect_field "$grid" delegates 15 "bounded delegate count"
    expect_field "$grid" selected 0 "initial selection"
    expect_field "$grid" selectionSource keyboard "initial keyboard focus"
    expect_field "$cfg" iconSize 52 "configured icon size"
    expect_field "$cfg" spacing 5 "configured grid spacing"
    expect_field "$cfg" tileRadius 12 "configured tile radius"
    expect_field "$cfg" cellHeight 104 "configured cell height"

    for token in \
        'selectedTile=index=0' \
        'selected=true' \
        'hovered=false' \
        'keyboardFocus=true' \
        'iconAsync=true' \
        'iconReady=true' \
        'nameGap=8' \
        'nameAlign=true' \
        'nameElide=true' \
        'nameLines=1' \
        'accentOpacity=0.14' \
        'borderWidth=1' \
        'focusBar=0.7'
    do
        must_contain "$grid" "$token" "missing tile diagnostic '$token'"
    done
    for token in 'baseSurface=#' 'hoverSurface=#' 'accentSurface=#4ade80' \
        'borderColor=#4ade80'; do
        must_contain "$grid" "$token" "missing tile colour '$token'"
    done
    [ "$(field "$stats" icons)" -lt 30 ] \
        || fail "all catalog icons were decoded"

    expect "$(call key Right)" "selected=1" "keyboard selection movement"
    moved=$(call grid)
    expect_field "$moved" selected 1 "selection after Right"
    expect_field "$moved" selectionSource keyboard "keyboard focus after Right"
    must_contain "$moved" 'selectedTile=index=1' \
        "selection highlight did not move with the keyboard"
    expect_field "$moved" keyboardFocus true "keyboard focus on moved tile"

    echo "$grid"
    echo "$moved"
    echo "$cfg"
    echo "$stats"
    echo "LAUNCHER_GRID_OK"
}

inner_grid_lazy() {
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 60
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "grid lazy show"
    wait_for_call_field_min entries 60 100 catalog
    wait_for_call_field_min delegates 15 100 grid
    sleep 0.4

    first=$(call stats)
    grid=$(call grid)
    delegates=$(field "$first" delegates)
    icons=$(field "$first" icons)
    [ "$delegates" -gt 0 ] || fail "no delegates after activation"
    [ "$delegates" -lt 60 ] || fail "delegates are not bounded by catalog"
    [ "$icons" -gt 0 ] || fail "no icons decoded after activation"
    [ "$icons" -lt 60 ] || fail "icons are not bounded by catalog"
    expect_field "$grid" entries 60 "large catalog entries"
    expect_field "$grid" visible 15 "bounded visible slice"
    expect_field "$grid" capacity 15 "bounded capacity"
    expect_field "$grid" delegates 15 "bounded delegates"

    call resetStats >/dev/null
    baseline=$(call stats)
    expect_field "$baseline" catalogInit 0 "catalog initialized after reset"
    expect_field "$baseline" delegates 0 "delegates created after reset"
    expect_field "$baseline" icons 0 "icons decoded after reset"

    i=1
    while [ "$i" -le 5 ]; do
        expect "$(call hide)" hidden "grid lazy hide $i"
        expect "$(call show)" shown "grid lazy show $i"
        i=$((i + 1))
        sleep 0.1
    done

    final=$(call stats)
    for name in core windows content catalogInit delegates icons searches; do
        expect_field "$final" "$name" "$(field "$baseline" "$name")" \
            "hidden/show cycle changed $name"
    done

    echo "$first"
    echo "$grid"
    echo "$baseline"
    echo "$final"
    echo "LAUNCHER_GRID_LAZY_OK"
}

inner_grid_visual() {
    artifacts="$root/docs/evidence/task-20261130-launcher-redesign-phase4/criteria/crit-grid-visual/artifacts"
    mkdir -p "$artifacts"
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    capture_screen "$artifacts/baseline.png"
    launch_qs "$stage/config.yaml"

    capture_screen "$artifacts/hidden.png"
    expect "$(call show)" shown "grid visual show"
    wait_for_call_field_min delegates 15 100 grid
    expect "$(call key Right)" "selected=1" "grid visual selection"

    i=0
    while [ "$(field "$(call grid)" selected)" != 1 ]; do
        i=$((i + 1))
        if [ "$i" -gt 100 ]; then
            fail "timed out waiting for the grid highlight to move"
        fi
        sleep 0.1
    done
    sleep 0.4

    layout=$(call layout)
    grid=$(call grid)
    search=$(call search)
    cfg=$(call config)
    capture_screen "$artifacts/visible.png"
    {
        echo "head=$(git -C "$root" rev-parse HEAD)"
        echo "layout=$layout"
        echo "grid=$grid"
        echo "search=$search"
        echo "status=$(call status)"
        echo "config=$cfg"
    } > "$artifacts/runtime.log"

    python3 - "$artifacts/baseline.png" "$artifacts/hidden.png" "$artifacts/visible.png" "$grid" "$layout" <<'PY'
import subprocess
import sys

baseline, hidden, visible, grid, layout = sys.argv[1:6]


def value(report, key):
    for token in report.split():
        if token.startswith(key + "="):
            return token.split("=", 1)[1]
    return None


accent = value(grid, "accentSurface")
cell_width = value(grid, "cellWidth")
content_top = value(layout, "contentTop")
if not accent or not accent.startswith("#"):
    raise SystemExit(f"grid diagnostic has no accent colour: {grid}")
if not cell_width or not cell_width.isdigit():
    raise SystemExit(f"grid diagnostic has no cell width: {grid}")
if not content_top or not content_top.isdigit():
    raise SystemExit(f"layout diagnostic has no content top: {layout}")
target = tuple(int(accent[i:i + 2], 16) for i in (1, 3, 5))
width, screen_height = 1366, 768


def pixels(path):
    return subprocess.check_output(["magick", path, "-depth", "8", "rgb:-"])


def colour(raw, x, y):
    index = (y * width + x) * 3
    return raw[index], raw[index + 1], raw[index + 2]


def panel_bounds(raw):
    def near(x, y):
        r, g, b = colour(raw, x, y)
        return 20 <= r <= 30 and 23 <= g <= 32 and 28 <= b <= 38

    rows = [y for y in range(screen_height)
            if sum(near(x, y) for x in range(200, 1200)) > 700]
    if not rows:
        raise SystemExit("no launcher panel found in the captured screenshot")
    top, bottom = min(rows), max(rows)
    cols = [x for x in range(width)
            if sum(near(x, y) for y in range(top, bottom + 1)) > 400]
    if not cols:
        raise SystemExit("no launcher panel columns found")
    return min(cols), max(cols), top, bottom


visible_raw = pixels(visible)
hidden_raw = pixels(hidden)
baseline_raw = pixels(baseline)
left, right, top, bottom = panel_bounds(visible_raw)
region_top = top + int(content_top) + 25
region_bottom = min(bottom - 70, screen_height - 1)


def accent_points(raw, count_only=False):
    points = []
    for y in range(region_top, region_bottom):
        for x in range(left + 10, right - 10):
            r, g, b = colour(raw, x, y)
            if abs(r - target[0]) <= 4 and abs(g - target[1]) <= 4 \
                    and abs(b - target[2]) <= 4:
                if count_only:
                    points.append(1)
                else:
                    points.append((x, y))
    return len(points) if count_only else points


def changed_points(raw_a, raw_b):
    count = 0
    for y in range(region_top, region_bottom):
        for x in range(left + 10, right - 10):
            index = (y * width + x) * 3
            if sum(abs(raw_a[index + channel] - raw_b[index + channel])
                   for channel in range(3)) > 6:
                count += 1
    return count


points = accent_points(visible_raw)
hidden_count = changed_points(hidden_raw, baseline_raw)
if len(points) < 30:
    raise SystemExit(f"selected tile accent is not visible in grid: {len(points)} pixels")
if hidden_count > 10:
    raise SystemExit(f"hidden launcher changed the screen: {hidden_count} pixels")
xs = [x for x, _ in points]
ys = [y for _, y in points]
bbox_width = max(xs) - min(xs) + 1
if bbox_width > int(cell_width) + 24:
    raise SystemExit(
        f"selection accent spans {bbox_width}px, wider than one cell "
        f"({cell_width}px)"
    )
if min(xs) < left + 10 or max(xs) > right - 10:
    raise SystemExit("selection accent escaped the popup card")
print(f"accent={accent} pixels={len(points)} hidden={hidden_count} "
      f"bbox={min(xs)}..{max(xs)}x{min(ys)}..{max(ys)} cell={cell_width}")
PY

    echo "$layout"
    echo "$grid"
    echo "LAUNCHER_GRID_VISUAL_OK"
}

inner_layout_rows() {
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "layout rows show"
    wait_for_call_field_min delegates 15 100 grid

    three=$(call layout)
    grid_three=$(call grid)
    cfg_three=$(call config)
    expect_field "$three" card 760x540 "default three-row card"
    expect_field "$three" configuredRows 3 "default configured rows"
    expect_field "$three" autoHeight true "default auto height"
    expect_field "$grid_three" rows 3 "default rendered rows"
    expect_field "$grid_three" cellHeight 104 "default cell height"
    expect_field "$grid_three" delegates 15 "default bounded delegates"
    expect_field "$grid_three" visible 15 "default visible entries"
    must_contain "$cfg_three" 'panel=760x540' "default config panel"
    assert_layout_health "$three"

    yq -i '.content.rows = 4' "$stage/config.yaml"
    wait_for_call_field_eq card 760x644 100 layout
    wait_for_call_field_eq rows 4 100 grid

    four=$(call layout)
    grid_four=$(call grid)
    cfg_four=$(call config)
    expect_field "$four" card 760x644 "four-row derived card height"
    expect_field "$four" configuredRows 4 "four configured rows"
    expect_field "$four" autoHeight true "auto height after row change"
    expect_field "$grid_four" rows 4 "four rendered rows"
    expect_field "$grid_four" delegates 20 "four-row delegate count"
    expect_field "$grid_four" visible 20 "four-row visible entries"
    expect_field "$grid_four" capacity 20 "four-row capacity"
    must_contain "$cfg_four" 'panel=760x644' "four-row config panel"
    must_contain "$cfg_four" 'rows=4' "four-row config report"
    assert_layout_health "$four"
    [ "$(field "$grid_four" lastTileRight)" -le "$(field "$grid_four" gridWidth)" ] \
        || fail "four-row grid tiles exceed the content width: $grid_four"

    echo "$three"
    echo "$grid_three"
    echo "$four"
    echo "$grid_four"
    echo "LAUNCHER_LAYOUT_ROWS_OK"
}

inner_layout_metrics() {
    write_visual_config "$stage/config.yaml"
    yq -i '
        .appearance["icon-size"] = 56
        | .appearance["grid-spacing"] = 7
        | .appearance["horizontal-spacing"] = 9
        | .appearance["vertical-spacing"] = 4
        | .appearance["cell-width"] = 118
        | .appearance["cell-height"] = 110
        | .content.columns = 4
        | .content.rows = 3
        | .content["max-visible"] = 8
    ' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "layout metrics show"
    wait_for_call_field_min delegates 8 100 grid

    cfg=$(call config)
    grid=$(call grid)
    layout=$(call layout)
    for token in \
        'columns=4' 'effectiveColumns=4' 'rows=3' 'maxVisible=8' \
        'effectiveMaxVisible=8' 'spacing=7' 'hSpacing=9' 'vSpacing=4' \
        'cellHeight=108' 'effectiveCellHeight=110' 'cellWidth=118' \
        'panel=760x540'
    do
        must_contain "$cfg" "$token" "missing config metric '$token'"
    done
    for token in \
        'columns=4' 'effectiveColumns=4' 'rows=3' 'cellWidth=118' \
        'cellHeight=110' 'spacing=7' 'hSpacing=9' 'vSpacing=4' \
        'cellWidthOverride=118' 'cellHeightOverride=110' \
        'maxVisible=8' 'effectiveMaxVisible=8' 'gridOffset=124' \
        'delegates=8' 'visible=8' 'capacity=8'
    do
        must_contain "$grid" "$token" "missing grid metric '$token'"
    done
    must_contain "$grid" 'selectedTile=' "metrics grid has no selected tile"
    must_contain "$grid" 'iconSize=56' "configured icon size not rendered"
    must_contain "$grid" 'hSpacing=9' "horizontal spacing not rendered"
    must_contain "$grid" 'vSpacing=4' "vertical spacing not rendered"
    [ "$(field "$grid" lastTileRight)" -le "$(field "$grid" gridWidth)" ] \
        || fail "capped cell width produced an overflowing tile: $grid"
    assert_layout_health "$layout"

    echo "$cfg"
    echo "$grid"
    echo "$layout"
    echo "LAUNCHER_LAYOUT_METRICS_OK"
}

inner_layout_bounds() {
    write_visual_config "$stage/config.yaml"
    yq -i '
        .appearance["icon-size"] = -5
        | .appearance["grid-spacing"] = -9
        | .appearance["horizontal-spacing"] = 99
        | .appearance["vertical-spacing"] = -2
        | .appearance["cell-width"] = -1
        | .appearance["cell-height"] = 9999
        | .content.rows = 99
        | .content.columns = 0
        | .content["max-visible"] = -7
        | .window["auto-height"] = "yes"
    ' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "layout bounds show"
    wait_for_call_field_min delegates 15 100 grid

    cfg=$(call config)
    grid=$(call grid)
    for token in \
        'iconSize=52' 'spacing=5' 'hSpacing=5' 'vSpacing=5' \
        'cellWidth=0' 'effectiveCellHeight=104' 'rows=3' 'columns=5' \
        'maxVisible=0' 'effectiveMaxVisible=15' 'autoHeight=true' \
        'panel=760x540'
    do
        must_contain "$cfg" "$token" "invalid value did not fall back: '$token'"
    done
    expect_field "$grid" rows 3 "invalid row fallback"
    expect_field "$grid" delegates 15 "invalid value delegate fallback"

    yq -i '.content.rows = 8 | .window["top-margin"] = 320' "$stage/config.yaml"
    wait_for_call_field_eq configuredRows 8 100 layout
    constrained=$(call layout)
    grid_constrained=$(call grid)
    expect_field "$constrained" card 760x428 "screen-clamped card height"
    expect_field "$grid_constrained" configuredRows 8 "constrained configured rows"
    actual_rows=$(field "$grid_constrained" rows)
    [ "$actual_rows" -ge 1 ] || fail "constrained grid has no rows: $grid_constrained"
    [ "$actual_rows" -lt 8 ] || fail "constrained grid did not reduce rows: $grid_constrained"
    delegates=$(field "$grid_constrained" delegates)
    [ "$delegates" -le $((8 * 5)) ] || fail "constrained grid exceeded its viewport"
    [ "$(field "$grid_constrained" lastTileRight)" \
        -le "$(field "$grid_constrained" gridWidth)" ] \
        || fail "constrained grid tiles exceed the content width"
    assert_layout_health "$constrained"

    yq -i '.window["auto-height"] = false | .content.rows = 4 | .window["top-margin"] = 96' \
        "$stage/config.yaml"
    wait_for_call_field_eq autoHeight false 100 layout
    explicit=$(call layout)
    grid_explicit=$(call grid)
    expect_field "$explicit" card 760x540 "explicit height is preserved"
    expect_field "$explicit" configuredRows 4 "explicit height configured rows"
    expect_field "$grid_explicit" rows 3 "explicit height clamps rendered rows"
    assert_layout_health "$explicit"

    if [ -s "$stage/qs.log" ]; then
        must_not_contain "$(cat "$stage/qs.log")" "TypeError" \
            "invalid layout values caused a QML type error"
        must_not_contain "$(cat "$stage/qs.log")" "ReferenceError" \
            "invalid layout values caused a QML reference error"
    fi

    echo "$cfg"
    echo "$constrained"
    echo "$grid_constrained"
    echo "$explicit"
    echo "LAUNCHER_LAYOUT_BOUNDS_OK"
}

inner_layout_lazy() {
    write_visual_config "$stage/config.yaml"
    yq -i '
        .appearance["icon-size"] = 52
        | .content.rows = 4
        | .content["max-visible"] = 18
    ' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 60
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "layout lazy show"
    wait_for_call_field_min entries 60 100 catalog
    wait_for_call_field_min delegates 18 100 grid
    sleep 0.4

    first=$(call stats)
    grid=$(call grid)
    delegates=$(field "$first" delegates)
    icons=$(field "$first" icons)
    [ "$delegates" -gt 0 ] || fail "no delegates were created"
    [ "$delegates" -lt 60 ] || fail "delegates are not bounded by catalog"
    [ "$icons" -gt 0 ] || fail "no icons were decoded"
    [ "$icons" -lt 60 ] || fail "all catalog icons were decoded"
    expect_field "$grid" rows 4 "lazy grid rows"
    expect_field "$grid" delegates 18 "lazy grid delegates"
    expect_field "$grid" visible 18 "lazy grid visible entries"
    expect_field "$grid" capacity 18 "lazy grid capacity"
    expect_field "$grid" effectiveMaxVisible 18 "lazy grid configured cap"

    call resetStats >/dev/null
    baseline=$(call stats)
    expect_field "$baseline" catalogInit 0 "catalog initialized after reset"
    expect_field "$baseline" delegates 0 "delegates created after reset"
    expect_field "$baseline" icons 0 "icons decoded after reset"

    i=1
    while [ "$i" -le 5 ]; do
        expect "$(call hide)" hidden "layout lazy hide $i"
        expect "$(call show)" shown "layout lazy show $i"
        i=$((i + 1))
        sleep 0.1
    done

    final=$(call stats)
    for name in core windows content catalogInit delegates icons searches; do
        expect_field "$final" "$name" "$(field "$baseline" "$name")" \
            "hidden/show cycle changed $name"
    done

    echo "$first"
    echo "$grid"
    echo "$baseline"
    echo "$final"
    echo "LAUNCHER_LAYOUT_LAZY_OK"
}

inner_layout_visual() {
    artifacts="$root/docs/evidence/task-20261130-launcher-redesign-phase5/criteria/crit-visual/artifacts"
    mkdir -p "$artifacts"
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52 | .content.rows = 4' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    capture_screen "$artifacts/baseline.png"
    launch_qs "$stage/config.yaml"

    capture_screen "$artifacts/hidden.png"
    expect "$(call show)" shown "layout visual show"
    wait_for_call_field_min delegates 20 100 grid
    expect "$(call key Right)" "selected=1" "layout visual selection"

    i=0
    while [ "$(field "$(call grid)" selected)" != 1 ]; do
        i=$((i + 1))
        if [ "$i" -gt 100 ]; then
            fail "timed out waiting for the configurable grid highlight"
        fi
        sleep 0.1
    done
    sleep 0.4

    layout=$(call layout)
    grid=$(call grid)
    cfg=$(call config)
    capture_screen "$artifacts/visible.png"
    {
        echo "head=$(git -C "$root" rev-parse HEAD)"
        echo "layout=$layout"
        echo "grid=$grid"
        echo "config=$cfg"
        echo "status=$(call status)"
    } > "$artifacts/runtime.log"

    expect_field "$layout" card 760x644 "visual four-row card"
    expect_field "$grid" rows 4 "visual four-row grid"
    expect_field "$grid" delegates 20 "visual four-row delegates"
    [ "$(field "$grid" lastTileRight)" -le "$(field "$grid" gridWidth)" ] \
        || fail "visual grid tiles exceed the content width"
    assert_layout_health "$layout"
    must_contain "$cfg" 'rows=4' "visual config does not report four rows"

    python3 - "$artifacts/baseline.png" "$artifacts/hidden.png" "$artifacts/visible.png" "$grid" "$layout" <<'PY'
import subprocess
import sys

baseline, hidden, visible, grid, layout = sys.argv[1:6]


def value(report, key):
    for token in report.split():
        if token.startswith(key + "="):
            return token.split("=", 1)[1]
    return None


accent = value(grid, "accentSurface")
cell_width = value(grid, "cellWidth")
content_top = value(layout, "contentTop")
if not accent or not accent.startswith("#"):
    raise SystemExit(f"grid diagnostic has no accent colour: {grid}")
if not cell_width or not cell_width.isdigit():
    raise SystemExit(f"grid diagnostic has no cell width: {grid}")
if not content_top or not content_top.isdigit():
    raise SystemExit(f"layout diagnostic has no content top: {layout}")
target = tuple(int(accent[i:i + 2], 16) for i in (1, 3, 5))
width, screen_height = 1366, 768


def pixels(path):
    return subprocess.check_output(["magick", path, "-depth", "8", "rgb:-"])


def colour(raw, x, y):
    index = (y * width + x) * 3
    return raw[index], raw[index + 1], raw[index + 2]


def panel_bounds(raw):
    def near(x, y):
        r, g, b = colour(raw, x, y)
        return 20 <= r <= 30 and 23 <= g <= 32 and 28 <= b <= 38

    rows = [y for y in range(screen_height)
            if sum(near(x, y) for x in range(200, 1200)) > 700]
    if not rows:
        raise SystemExit("no launcher panel found in the captured screenshot")
    top, bottom = min(rows), max(rows)
    cols = [x for x in range(width)
            if sum(near(x, y) for y in range(top, bottom + 1)) > 400]
    if not cols:
        raise SystemExit("no launcher panel columns found")
    return min(cols), max(cols), top, bottom


visible_raw = pixels(visible)
hidden_raw = pixels(hidden)
baseline_raw = pixels(baseline)
left, right, top, bottom = panel_bounds(visible_raw)
region_top = top + int(content_top) + 25
region_bottom = min(bottom - 70, screen_height - 1)


def accent_points(raw, count_only=False):
    points = []
    for y in range(region_top, region_bottom):
        for x in range(left + 10, right - 10):
            r, g, b = colour(raw, x, y)
            if abs(r - target[0]) <= 4 and abs(g - target[1]) <= 4 \
                    and abs(b - target[2]) <= 4:
                points.append(1 if count_only else (x, y))
    return len(points) if count_only else points


def changed_points(raw_a, raw_b):
    count = 0
    for y in range(region_top, region_bottom):
        for x in range(left + 10, right - 10):
            index = (y * width + x) * 3
            if sum(abs(raw_a[index + channel] - raw_b[index + channel])
                   for channel in range(3)) > 6:
                count += 1
    return count


points = accent_points(visible_raw)
hidden_count = changed_points(hidden_raw, baseline_raw)
if len(points) < 30:
    raise SystemExit(f"selected tile accent is not visible: {len(points)} pixels")
if hidden_count > 10:
    raise SystemExit(f"hidden launcher changed the screen: {hidden_count} pixels")
xs = [x for x, _ in points]
ys = [y for _, y in points]
bbox_width = max(xs) - min(xs) + 1
if bbox_width > int(cell_width) + 24:
    raise SystemExit(
        f"selection accent spans {bbox_width}px, wider than one cell "
        f"({cell_width}px)"
    )
if min(xs) < left + 10 or max(xs) > right - 10:
    raise SystemExit("selection accent escaped the popup card")
print(f"accent={accent} pixels={len(points)} hidden={hidden_count} "
      f"bbox={min(xs)}..{max(xs)}x{min(ys)}..{max(ys)} cell={cell_width}")
PY

    echo "$layout"
    echo "$grid"
    echo "LAUNCHER_LAYOUT_VISUAL_OK"
}

inner_bottom_nav() {
    write_visual_config "$stage/config.yaml" 760 540 96 0.92 1 20 20 "#181b22" "#4ade80" 5 3
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "bottom navigation show"
    wait_for_call_field_min delegates 15 100 grid

    bottom=$(call bottom)
    layout=$(call layout)
    config=$(call config)
    expect_field "$bottom" entries all,favorites,recent,power "bottom navigation entries"
    expect_field "$bottom" count 4 "bottom navigation button count"
    expect_field "$bottom" accent "#4ade80" "bottom navigation accent"
    expect_field "$bottom" active all "bottom navigation active view"
    expect_field "$bottom" spacing 7 "bottom navigation shared spacing"
    expect_field "$bottom" buttonWidth 144 "bottom navigation uniform width"
    expect_field "$bottom" buttonHeight 31 "bottom navigation button height"
    expect_field "$layout" navSpacing 7 "layout navigation spacing"
    expect_field "$layout" navHeight 31 "layout navigation height"
    expect_field "$layout" navActive all "layout active view"
    must_contain "$config" 'bottom=all,favorites,recent,power' "config bottom actions"
    assert_layout_health "$layout"

    expect_field "$bottom" glyphFont FiraCode-Nerd-Font "bottom navigation glyph font"

    for spec in \
        'all|All Applications|view-grid|U+F0570|#4ade80|true' \
        'favorites|Favorites|star|U+F04CE|#cccccc|false' \
        'recent|Recent|view-history|U+F02DA|#cccccc|false' \
        'power|Power|system-shutdown|U+F0425|#cccccc|false'
    do
        action=${spec%%|*}
        rest=${spec#*|}
        label=${rest%%|*}
        rest=${rest#*|}
        icon=${rest%%|*}
        rest=${rest#*|}
        glyph=${rest%%|*}
        rest=${rest#*|}
        surface=${rest%%|*}
        active=${rest##*|}
        part=$(printf '%s\n' "$bottom" | tr '|' '\n' | grep "action=$action," || true)
        [ -n "$part" ] || fail "bottom navigation has no $action button: $bottom"
        must_contain "$part" "label=$label" "wrong $action label"
        must_contain "$part" "icon=$icon" "wrong $action semantic icon"
        must_contain "$part" "glyph=$glyph" "wrong $action glyph"
        must_contain "$part" "glyphFont=FiraCode-Nerd-Font" "wrong $action glyph font"
        must_contain "$part" "glyphReady=true" "$action glyph was not rendered"
        must_contain "$part" "glyphSize=16" "wrong $action glyph size"
        must_contain "$part" "glyphWeight=500" "wrong $action glyph weight"
        must_contain "$part" "surface=$surface" "wrong $action surface"
        must_contain "$part" "active=$active" "wrong $action state"
        must_contain "$part" "width=144" "non-uniform $action width"
        must_contain "$part" "height=31" "non-uniform $action height"
    done

    expect "$(call view favorites)" favorites "switch to favorites"
    wait_for_call_field_eq navActive favorites 100 layout
    switched=$(call bottom)
    expect_field "$switched" active favorites "active view after switch"

    echo "$bottom"
    echo "$layout"
    echo "$switched"
    echo "LAUNCHER_BOTTOM_NAV_OK"
}

inner_bottom_nav_power() {
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    call resetStats >/dev/null
    expect "$(call show)" shown "bottom power show"
    wait_for_call_field_min delegates 15 100 grid

    grid=$(call grid)
    catalog=$(call catalog)
    for action in lock logout suspend reboot shutdown; do
        must_not_contain "$grid" "$action" "$action leaked into the application grid"
        must_not_contain "$catalog" "$action" "$action leaked into the catalog"
    done

    expect "$(call view power)" power "open power view"
    wait_for_stats_contains "views=all:0,favorites:0,recent:0,power:1" 80
    status=$(call status)
    bottom=$(call bottom)
    power_grid=$(call grid)
    expect_field "$status" view power "status after opening power"
    expect_field "$bottom" active power "bottom navigation power state"
    for action in lock logout suspend reboot shutdown; do
        must_not_contain "$power_grid" "$action" "$action leaked into power grid"
    done

    expect "$(call view all)" all "return to applications"
    wait_for_call_text "view=all" 100 status
    restored=$(call bottom)
    final_stats=$(call stats)
    final_grid=$(call grid)
    expect_field "$restored" active all "bottom navigation restored state"
    must_contain "$final_stats" "power:1" "power view was recreated"
    expect_field "$final_grid" delegates 15 "application grid was not restored"

    echo "$bottom"
    echo "$status"
    echo "$final_stats"
    echo "LAUNCHER_BOTTOM_POWER_OK"
}

inner_bottom_nav_visual() {
    artifacts="$root/docs/evidence/task-20261130-launcher-redesign-phase6a/criteria/crit-bottom-visual/artifacts"
    mkdir -p "$artifacts"
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    capture_screen "$artifacts/baseline.png"
    launch_qs "$stage/config.yaml"

    capture_screen "$artifacts/hidden.png"
    expect "$(call show)" shown "bottom visual show"
    wait_for_call_field_min delegates 15 100 grid
    sleep 0.4

    layout=$(call layout)
    bottom=$(call bottom)
    grid=$(call grid)
    capture_screen "$artifacts/visible.png"
    {
        echo "head=$(git -C "$root" rev-parse HEAD)"
        echo "layout=$layout"
        echo "bottom=$bottom"
        echo "grid=$grid"
        echo "status=$(call status)"
    } > "$artifacts/runtime.log"

    expect_field "$layout" card 760x540 "bottom visual card"
    expect_field "$layout" navActive all "bottom visual active view"
    expect_field "$bottom" active all "bottom report active view"
    expect_field "$bottom" buttonWidth 144 "bottom visual button width"
    assert_layout_health "$layout"
    must_contain "$grid" 'selectedTile=' "bottom visual has no selected application"

    python3 - "$artifacts/baseline.png" "$artifacts/hidden.png" "$artifacts/visible.png" "$bottom" "$layout" <<'PY'
import subprocess
import sys

baseline, hidden, visible, bottom, layout = sys.argv[1:6]


def value(report, key):
    for token in report.split():
        if token.startswith(key + "="):
            return token.split("=", 1)[1]
    return None


accent = value(bottom, "accent")
margin = value(bottom, "margin")
spacing = value(bottom, "spacing")
button_width = value(bottom, "buttonWidth")
surface_opacity = value(bottom, "activeSurfaceOpacity")
panel_background = value(layout, "bg")
padding = value(layout, "padding")
bottom_top = value(layout, "bottomTop")
bottom_bottom = value(layout, "bottomBottom")
for name, val in (("accent", accent), ("margin", margin), ("spacing", spacing),
                  ("buttonWidth", button_width), ("surfaceOpacity", surface_opacity),
                  ("bg", panel_background), ("padding", padding),
                  ("bottomTop", bottom_top), ("bottomBottom", bottom_bottom)):
    if val is None:
        raise SystemExit(f"missing {name} in diagnostics")
if not accent.startswith("#") or len(accent) != 7:
    raise SystemExit(f"invalid accent colour: {accent}")
if not panel_background.startswith("#") or len(panel_background) != 7:
    raise SystemExit(f"invalid background colour: {panel_background}")
accent_rgb = tuple(int(accent[i:i + 2], 16) for i in (1, 3, 5))
background_rgb = tuple(int(panel_background[i:i + 2], 16) for i in (1, 3, 5))
alpha = float(surface_opacity)
if not 0 < alpha < 1:
    raise SystemExit(f"invalid active surface opacity: {surface_opacity}")
target = tuple(round(background_rgb[i] * (1 - alpha) + accent_rgb[i] * alpha)
               for i in range(3))
width, screen_height = 1366, 768


def pixels(path):
    return subprocess.check_output(["magick", path, "-depth", "8", "rgb:-"])


def colour(raw, x, y):
    index = (y * width + x) * 3
    return raw[index], raw[index + 1], raw[index + 2]


def panel_bounds(raw):
    def near(x, y):
        r, g, b = colour(raw, x, y)
        return 20 <= r <= 30 and 23 <= g <= 32 and 28 <= b <= 38

    rows = [y for y in range(screen_height)
            if sum(near(x, y) for x in range(200, 1200)) > 700]
    if not rows:
        raise SystemExit("no launcher panel found in the captured screenshot")
    top, bottom_edge = min(rows), max(rows)
    cols = [x for x in range(width)
            if sum(near(x, y) for y in range(top, bottom_edge + 1)) > 400]
    if not cols:
        raise SystemExit("no launcher panel columns found")
    return min(cols), max(cols), top, bottom_edge


visible_raw = pixels(visible)
hidden_raw = pixels(hidden)
baseline_raw = pixels(baseline)
left, right, top, panel_bottom = panel_bounds(visible_raw)
region_top = top + int(bottom_top) + 2
region_bottom = min(top + int(bottom_bottom) - 2, screen_height - 1)
active_left = left + int(padding) + int(margin)
active_right = active_left + int(button_width)
idle_left = active_right + int(spacing)


def surface_points(raw, x0, x1, count_only=False):
    points = []
    for y in range(region_top, region_bottom):
        for x in range(x0, x1):
            r, g, b = colour(raw, x, y)
            if abs(r - target[0]) <= 4 and abs(g - target[1]) <= 4 \
                    and abs(b - target[2]) <= 4:
                points.append(1 if count_only else (x, y))
    return len(points) if count_only else points


def changed_points(raw_a, raw_b):
    count = 0
    for y in range(region_top, region_bottom):
        for x in range(active_left, active_right):
            index = (y * width + x) * 3
            if sum(abs(raw_a[index + channel] - raw_b[index + channel])
                   for channel in range(3)) > 6:
                count += 1
    return count


active_points = surface_points(visible_raw, active_left, active_right)
hidden_count = changed_points(hidden_raw, baseline_raw)
idle_count = surface_points(visible_raw, idle_left, right - int(padding) - int(margin), True)
if len(active_points) < 30:
    raise SystemExit(f"active navigation surface is not visible: {len(active_points)} pixels")
if hidden_count > 10:
    raise SystemExit(f"hidden launcher changed the screen: {hidden_count} pixels")
if idle_count > 10:
    raise SystemExit(f"active surface pixels present on idle navigation: {idle_count}")
xs = [x for x, _ in active_points]
ys = [y for _, y in active_points]
if min(xs) < active_left - 2 or max(xs) > active_right + 2:
    raise SystemExit(
        f"active surface escaped its button: {min(xs)}..{max(xs)} outside "
        f"{active_left}..{active_right}"
    )
print(f"accent={accent} surface={target} pixels={len(active_points)} "
      f"hidden={hidden_count} idle={idle_count} "
      f"bbox={min(xs)}..{max(xs)}x{min(ys)}..{max(ys)} button={button_width}")
PY

    echo "$layout"
    echo "$bottom"
    echo "LAUNCHER_BOTTOM_NAV_VISUAL_OK"
}

inner_keyboard_axis() {
    write_visual_config "$stage/config.yaml"
    yq -i '
        .appearance["icon-size"] = 52
        | .content.columns = 3
        | .content.rows = 2
    ' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "keyboard axis show"
    wait_for_call_field_min entries 30 100 grid
    wait_for_call_field_eq delegates 6 100 grid

    call select 0 >/dev/null
    expect "$(call key Right)" "selected=1" "Right moves one cell"
    expect "$(call key Right)" "selected=2" "Right crosses to the next row"
    expect "$(call key Right)" "selected=3" "Right continues in row-major order"
    expect "$(call key Right)" "selected=4" "Right continues in row-major order"
    expect "$(call key Right)" "selected=5" "Right reaches the last cell of the page"
    expect "$(call key Right)" "selected=6" "Right crosses to the next page"
    wait_for_call_field_eq page 6 100 grid
    wait_for_call_field_eq firstIndex 6 100 grid
    paged=$(call grid)
    expect_field "$paged" firstIndex 6 "next page starts at the first unseen entry"
    expect_field "$paged" displayedPageStart 6 "visible page settled after crossing"
    expect_field "$paged" selected 6 "selected entry after paging"
    expect "$(call key Left)" "selected=5" "Left crosses back to the previous page"

    expect "$(call select 0)" "selected=0" "reset to first cell"
    expect "$(call key Down)" "selected=3" "Down moves one row"
    expect "$(call key Down)" "selected=3" "Down clamps at the page's last row"
    expect "$(call key Up)" "selected=0" "Up returns to the first row"
    expect "$(call key Up)" "selected=0" "Up clamps at the page's first row"

    expect "$(call setDryRun true)" "dryRun=true" "keyboard launch dry run"
    before_launch=$(call grid)
    tile=$(printf '%s\n' "$before_launch" | grep -o 'selectedTile=index=[0-9]* name=Test App [0-9]*' || true)
    [ -n "$tile" ] || fail "no selected tile before launch: $before_launch"
    number=${tile##*Test App }
    expected=$(printf 'theos-test-%03d' "$number")
    launched=$(call key Return)
    echo "expected=$expected launched=$launched"
    must_contain "$launched" "dry-run:" "Enter did not launch the selection"
    must_contain "$launched" "$expected" "Enter launched the wrong result"

    echo "$paged"
    echo "$launched"
    echo "$(call grid)"
    echo "LAUNCHER_KEYBOARD_AXIS_OK"
}

inner_keyboard_escape() {
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "keyboard escape show"
    wait_for_call_field_min delegates 15 100 grid
    wait_for_call_field_eq focused true 100 search

    expect "$(call query theos-test-002)" accepted "escape query"
    wait_for_call_text "results=1" 100 status
    escaped=$(call key Escape)
    expect "$escaped" "search-escaped" "Escape did not escape the focused search"
    visible=$(call status)
    search=$(call search)
    expect_field "$visible" visible true "launcher stayed visible after escaping search"
    expect_field "$visible" query - "query was not cleared"
    expect_field "$search" focused false "search was not blurred"
    expect "$(call key Escape)" hidden "second Escape exits"

    expect "$(call show)" shown "focusless show"
    expect "$(call blur)" blurred "blur search for exit test"
    wait_for_call_field_eq focused false 100 search
    expect "$(call key Escape)" hidden "Escape exits without search focus"

    echo "$escaped"
    echo "$visible"
    echo "$search"
    echo "LAUNCHER_KEYBOARD_ESCAPE_OK"
}

inner_keyboard_wheel() {
    write_visual_config "$stage/config.yaml"
    yq -i '
        .appearance["icon-size"] = 52
        | .content.columns = 3
        | .content.rows = 2
    ' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "keyboard wheel show"
    wait_for_call_field_min entries 30 100 grid
    wait_for_call_field_eq delegates 6 100 grid

    expect "$(call wheel 0 120 false)" "selected=3" "wheel down moves one row"
    expect "$(call wheel 0 120 false)" "selected=3" "wheel down clamps inside the page"
    expect "$(call wheel 0 -120 false)" "selected=0" "wheel up moves one row"
    expect "$(call wheel 0 -120 false)" "selected=0" "wheel up clamps inside the page"
    expect "$(call wheel 120 0 true)" "selected=1" "Shift wheel moves right"
    expect "$(call wheel -120 0 true)" "selected=0" "Shift wheel moves left"
    expect "$(call wheel 120 0 false)" "selected=1" "horizontal wheel delta moves right"

    call select 5 >/dev/null
    expect "$(call wheel 0 120 false)" "selected=5" "vertical wheel never crosses a page"
    expect "$(call wheel 120 0 true)" "selected=6" "horizontal wheel crosses the page boundary"
    wait_for_call_field_eq page 6 100 grid
    wait_for_call_field_eq firstIndex 6 100 grid
    paged=$(call grid)
    expect_field "$paged" firstIndex 6 "wheel paging has no duplicate tail"
    expect_field "$paged" displayedPageStart 6 "wheel page settled visibly"
    expect_field "$paged" page 6 "wheel page offset"
    expect_field "$paged" selected 6 "wheel selected entry after paging"

    expect "$(call wheel -120 0 true)" "selected=5" "horizontal wheel returns across the boundary"
    wait_for_call_field_eq page 0 100 grid
    wait_for_call_field_eq firstIndex 0 100 grid
    returned=$(call grid)
    expect_field "$returned" firstIndex 0 "reverse wheel paging has no duplicate tail"

    echo "$paged"
    echo "$returned"
    echo "LAUNCHER_KEYBOARD_WHEEL_OK"
}

inner_animation_results() {
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    expect "$(call setAnimationDuration 600)" "animationDuration=600" "animation duration override"
    expect "$(call show)" shown "animation results show"
    wait_for_call_field_min entries 30 100 grid
    wait_for_call_text "resultsActive=false" 30 animation

    expect "$(call query theos-test-002)" accepted "animation results query"
    active=$(wait_for_call_text_capture "resultsActive=true" 30 animation)
    must_contain "$active" "duration=600" "unexpected animation duration"
    must_contain "$active" "resultsActive=true" "query did not start the result animation"
    wait_for_call_text "resultsActive=false" 30 animation
    wait_for_call_text "results=1" 100 status

    expect "$(call view favorites)" favorites "animation results view switch"
    active_view=$(wait_for_call_text_capture "resultsActive=true" 30 animation)
    must_contain "$active_view" "resultsActive=true" "view switch did not animate"
    wait_for_call_text "resultsActive=false" 30 animation
    settled=$(call animation)
    must_contain "$settled" "exitActive=false" "result switch started an exit animation"
    sleep 0.3
    expect "$(call animation)" "$settled" "animation kept changing while idle"
    expect "$(call setAnimationDuration 180)" "animationDuration=180" "restore animation duration"

    echo "$active"
    echo "$active_view"
    echo "$settled"
    echo "LAUNCHER_ANIMATION_RESULTS_OK"
}

inner_animation_exit() {
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    expect "$(call setAnimationDuration 600)" "animationDuration=600" "animation duration override"
    expect "$(call show)" shown "animation exit show"
    wait_for_call_field_min entries 30 100 grid

    expect "$(call key Escape)" hidden "Escape starts the exit transition"
    moving=$(wait_for_call_text_capture "exitActive=true" 30 animation)
    must_contain "$moving" "visible=false" "logical visibility changed before exit animation"
    must_contain "$moving" "exitActive=true" "exit animation did not start"
    must_contain "$moving" "windowVisible=true" "window unmapped before the exit animation finished"
    opacity=$(printf '%s\n' "$moving" | sed -n 's/.* cardOpacity=\([0-9.]*\).*/\1/p')
    [ -n "$opacity" ] || fail "no card opacity in animation report: $moving"
    python3 - "$opacity" <<'PY'
import sys
value = float(sys.argv[1])
if not 0 < value < 1:
    raise SystemExit(f"card opacity is not mid-transition: {value}")
PY

    wait_for_call_text "windowVisible=false" 30 probe
    wait_for_call_text "exitActive=false" 30 animation
    finished=$(call animation)
    must_contain "$finished" "cardOpacity=1.00" "card opacity was not reset after exit"
    expect "$(call timers)" "active=false" "exit animation left a timer running"

    expect "$(call show)" shown "show after exit fade"
    expect "$(call hide)" hidden "hide during rapid toggle"
    expect "$(call show)" shown "show cancels exit fade"
    rapid=$(call animation)
    must_contain "$rapid" "exitActive=false" "rapid show did not cancel the exit fade"
    must_contain "$rapid" "cardOpacity=1.00" "rapid show did not restore card opacity"
    must_contain "$rapid" "windowVisible=true" "rapid show did not keep the window mapped"

    expect "$(call setDryRun true)" "dryRun=true" "animation launch dry run"
    call select 0 >/dev/null
    launched=$(call key Return)
    must_contain "$launched" "dry-run:" "launch did not use dry run"
    launch_moving=$(wait_for_call_text_capture "exitActive=true" 30 animation)
    must_contain "$launch_moving" "visible=false" "launch hid before the exit transition"
    wait_for_call_text "windowVisible=false" 30 probe
    expect "$(call setAnimationDuration 180)" "animationDuration=180" "restore animation duration"

    echo "$moving"
    echo "$finished"
    echo "$launch_moving"
    echo "LAUNCHER_ANIMATION_EXIT_OK"
}

inner_visual_language() {
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"

    expect "$(call show)" shown "visual language show"
    wait_for_call_field_min delegates 15 100 grid

    config=$(call config)
    search=$(call search)
    grid=$(call grid)
    bottom=$(call bottom)
    layout=$(call layout)

    must_contain "$config" "font=FiraCode Nerd Font" "config font token"
    expect_field "$config" idleOpacity 0.06 "config idle opacity token"
    expect_field "$config" hoverOpacity 0.12 "config hover opacity token"
    expect_field "$config" selectedOpacity 0.18 "config selected opacity token"
    expect_field "$config" dividerOpacity 0.55 "config divider opacity token"
    expect_field "$config" navGap 7 "config navigation gap token"
    expect_field "$config" navRadius 10 "config navigation radius token"
    expect_field "$config" navHeight 31 "config navigation height token"
    expect_field "$config" navMargin 10 "config navigation margin token"
    expect_field "$config" focusBar 24x2 "config focus bar token"
    must_contain "$config" "tileIdle=#61262b36" "config idle tile surface token"
    must_contain "$config" "tileHover=#8c3d424f" "config hover tile surface token"

    must_contain "$search" "font=FiraCode Nerd Font" "search font does not match the token"
    expect_field "$search" size 16 "search size does not match the token"
    expect_field "$search" radius 16 "search radius scale"
    must_contain "$grid" "tileRadius=12" "grid tile radius does not match the token scale"
    must_contain "$grid" "baseSurface=#61262b36" "grid idle surface does not match the token"
    must_contain "$grid" "hoverSurface=#8c3d424f" "grid hover surface does not match the token"
    must_contain "$grid" "focusBar=0.7" "grid focus bar does not match the token"
    must_contain "$bottom" ",radius=10," "navigation radius does not match the token"
    must_contain "$bottom" ",iconSize=16," "navigation icon size does not match the token"
    must_contain "$bottom" "surface=#4ade80" "active navigation surface does not use the accent token"
    must_contain "$bottom" ",surfaceOpacity=0.18," "navigation selection opacity does not match the token"
    expect_field "$layout" navSpacing 7 "layout navigation spacing does not match the token"
    expect_field "$layout" navHeight 31 "layout navigation height does not match the token"
    expect_field "$layout" separators true "launcher dividers are missing"

    echo "$config"
    echo "$search"
    echo "$grid"
    echo "$bottom"
    echo "LAUNCHER_VISUAL_LANGUAGE_OK"
}

inner_phase8_manual() {
    write_phase8_config "$stage/config.yaml" initial
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"
    phase8_prepare_visible_state
    phase8_snapshot_state before
    initial=$(phase8_check_widgets initial)

    yq -i '.visual["animation-duration"] = 260
        | .visual["results-fade-from"] = 0.46
        | .visual["tile-fade-from"] = 0.34
        | .visual["tile-selected-opacity"] = 0.19
        | .visual["input-surface-opacity"] = 0.87
        | .visual["muted-opacity"] = 0.49
        | .visual["subtle-opacity"] = 0.56
        | .visual["idle-opacity"] = 0.07
        | .visual["hover-opacity"] = 0.14
        | .visual["selected-opacity"] = 0.24
        | .visual["focus-ring-opacity"] = 0.34
        | .visual["glyph-idle-opacity"] = 0.68
        | .visual["inactive-glyph-opacity"] = 0.81
        | .visual["divider-opacity"] = 0.61
        | .visual["focus-bar-opacity"] = 0.73
        | .visual["blur-strength"] = 0.41
        | .visual["tile-idle-surface"] = "#22334455"
        | .visual["tile-hover-surface"] = "#66778899"
        | .visual["tile-idle-border"] = "#aabbccdd"
        | .visual["power-surface"] = "#20304050"
        | .visual["focus-border-width"] = 3
        | .visual["focus-bar-width"] = 34
        | .visual["focus-bar-height"] = 4
        | .visual["name-gap"] = 12
        | .visual["section-gap"] = 14
        | .visual["section-spacing"] = 16
        | .visual["grid-heading-gap"] = 10
        | .visual["nav-area-height"] = 48
        | .visual["result-label-width"] = 120
        | .visual["nav-icon-gap"] = 11
        | .visual["search-glyph-size"] = 24
        | .visual["search-text-gap"] = 14
        | .visual["search-font-offset"] = 5
        | .visual["heading-font-offset"] = 3
        | .visual["nav-icon-offset"] = 5
        | .visual["blur-max"] = 20
        | .visual["power-item-height"] = 48
        | .visual["power-item-radius"] = 12
        | .visual["power-item-gap"] = 12
        | .visual["power-item-inset"] = 44
        | .visual["power-item-padding"] = 18' "$stage/config.yaml"
    wait_for_call_text "animation=260" 100 config
    changed=$(phase8_check_widgets changed)
    phase8_snapshot_state after
    preserved=$(phase8_assert_state_preserved)

    must_not_contain "$(cat "$stage/qs.log")" "theosctl watch config.launcher" \
        "manual visual reload started a sessiond watch"

    echo "$initial"
    echo "$changed"
    echo "$preserved"
    echo "LAUNCHER_PHASE8_MANUAL_OK"
}

inner_phase8_sessiond() {
    write_sessiond_selector "$stage/config.yaml"
    yq -i '.visual["animation-duration"] = 999
        | .visual["tile-idle-surface"] = "#000000"' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    start_phase8_sessiond
    launch_qs "$stage/config.yaml"
    wait_for_call_text "status=sessiond-connected" 200 config
    phase8_prepare_visible_state
    phase8_snapshot_state before
    initial=$(phase8_check_widgets initial)
    must_not_contain "$initial" "#000000" "local visual value leaked into sessiond mode"

    phase8_changed_writes
    wait_for_call_text "animation=260" 200 config
    changed=$(phase8_check_widgets changed)
    phase8_snapshot_state after
    preserved=$(phase8_assert_state_preserved)

    canonical=$(theosctl get config.launcher.animation_duration --json)
    must_contain "$canonical" '"value":260' "canonical animation value was not durable"

    echo "$initial"
    echo "$changed"
    echo "$preserved"
    echo "$canonical"
    echo "LAUNCHER_PHASE8_SESSIOND_OK"
}

inner_phase8_invalid() {
    write_phase8_config "$stage/config.yaml" initial
    generate_apps "$stage/data/applications" 30
    launch_qs "$stage/config.yaml"
    phase8_prepare_visible_state
    phase8_snapshot_state before
    initial=$(phase8_check_widgets initial)

    yq -i '.visual["animation-duration"] = 999999
        | .visual["idle-opacity"] = 2
        | .visual["nav-area-height"] = 4
        | .visual["tile-idle-surface"] = 12345' "$stage/config.yaml"
    wait_for_call_text "animation=180" 100 config
    invalid=$(phase8_check_widgets invalid)
    expect_field "$(call config)" status manual "manual status after invalid values"
    phase8_snapshot_state after
    preserved=$(phase8_assert_state_preserved)

    echo "$initial"
    echo "$invalid"
    echo "$preserved"
    echo "LAUNCHER_PHASE8_INVALID_MANUAL_OK"

    stop_qs
    write_sessiond_selector "$stage/config.yaml"
    start_phase8_sessiond
    launch_qs "$stage/config.yaml"
    wait_for_call_text "status=sessiond-connected" 200 config
    phase8_prepare_visible_state
    phase8_snapshot_state before
    initial=$(phase8_check_widgets initial)

    phase8_expect_set_failure animation_duration int:999999
    phase8_expect_set_failure idle_opacity float:2
    phase8_expect_set_failure nav_area_height int:4
    long_surface=$(python3 -c 'print("a" * 65)')
    phase8_expect_set_failure tile_idle_surface "string:$long_surface"
    invalid=$(phase8_check_widgets initial)
    expect_field "$(call config)" status sessiond-connected \
        "sessiond status after invalid writes"
    phase8_snapshot_state after
    preserved=$(phase8_assert_state_preserved)

    canonical=$(theosctl get config.launcher.animation_duration --json)
    must_contain "$canonical" '"value":220' \
        "canonical animation changed after rejected write"

    echo "$initial"
    echo "$invalid"
    echo "$preserved"
    echo "$canonical"
    echo "LAUNCHER_PHASE8_INVALID_OK"
}

write_single_app() {
    dir=$1
    number=$2
    id=$(printf 'theos-test-%03d' "$number")
    cat > "$dir/$id.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Test App $number
GenericName=Launcher Verification
Comment=Generated launcher criterion entry
Exec=/bin/true $id
Icon=utilities-terminal
Categories=Utility;
Keywords=theos-test launcher $id;
EOF
}

ux_prepare() {
    count=$1
    columns=$2
    rows=$3
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52
        | .content.columns = '"$columns"'
        | .content.rows = '"$rows" "$stage/config.yaml"
    generate_apps "$stage/data/applications" "$count"
    launch_qs "$stage/config.yaml"
    expect "$(call show)" shown "ux show"
    wait_for_call_field_min entries "$count" 100 grid
    expected_delegates=$((columns * rows))
    if [ "$count" -lt "$expected_delegates" ]; then
        expected_delegates=$count
    fi
    wait_for_call_field_eq delegates "$expected_delegates" 100 grid
}

ux_expect_nav() {
    index=$1
    page=$2
    source=$3
    label=$4
    grid=$(call grid)
    expect_field "$grid" selected "$index" "$label selected"
    expect_field "$grid" page "$page" "$label page"
    expect_field "$grid" selectionSource "$source" "$label selection source"
}

inner_ux_keyboard() {
    ux_prepare 30 3 2

    ux_expect_nav 0 0 keyboard "initial selection"

    expect "$(call key Right)" "selected=1" "Right moves one column"
    expect "$(call key Right)" "selected=2" "Right reaches row end"
    expect "$(call key Right)" "selected=3" "Right continues in row-major order"
    expect "$(call key Right)" "selected=4" "Right continues in row-major order"
    expect "$(call key Right)" "selected=5" "Right reaches the page end"
    ux_expect_nav 5 0 keyboard "before horizontal page crossing"
    expect "$(call key Right)" "selected=6" "Right crosses to the next page"
    ux_expect_nav 6 6 keyboard "after horizontal page crossing"
    grid=$(call grid)
    expect_field "$grid" pageIndex 1 "page index after Right"
    expect_field "$grid" pageCount 5 "page count"

    expect "$(call key Left)" "selected=5" "Left returns to previous page last cell"
    ux_expect_nav 5 0 keyboard "after Left page crossing"
    call select 0 >/dev/null
    expect "$(call key Left)" "selected=0" "Left clamps at first cell"

    expect "$(call key Down)" "selected=3" "Down moves one row inside the page"
    expect "$(call key Down)" "selected=3" "Down clamps at the page bottom"
    ux_expect_nav 3 0 keyboard "after Down clamp"
    expect "$(call key Up)" "selected=0" "Up moves one row inside the page"
    expect "$(call key Up)" "selected=0" "Up clamps at the page top"

    call select 5 >/dev/null
    expect "$(call key Down)" "selected=5" "Down does not leave the last row"
    expect "$(call key Up)" "selected=2" "Up stays on the current page"
    call select 6 >/dev/null
    expect "$(call key Up)" "selected=6" "Up does not leave the first row of a page"
    expect "$(call key Down)" "selected=9" "Down stays inside the second page"
    ux_expect_nav 9 6 keyboard "page-local vertical movement"

    expect "$(call key End)" "selected=29" "End selects the real last result"
    ux_expect_nav 29 24 keyboard "final partial page"
    expect "$(call key Down)" "selected=29" "Down clamps in partial page"
    expect "$(call key Right)" "selected=29" "Right clamps in partial page"
    expect "$(call key Left)" "selected=28" "Left moves inside the final page"
    call select 24 >/dev/null
    expect "$(call key Left)" "selected=23" "Left returns to previous page"

    call select 0 >/dev/null
    expect "$(call key PageDown)" "selected=6" "PageDown moves to the next page start"
    expect "$(call key PageUp)" "selected=5" "PageUp moves to the previous page end"

    # A filtered result set produces a real partial final page.
    call select 0 >/dev/null
    expect "$(call query theos-test-01)" accepted "partial page query"
    wait_for_call_field_eq results 10 100 status
    ux_expect_nav 0 0 keyboard "filtered partial page start"
    call select 5 >/dev/null
    expect "$(call key Right)" "selected=6" "Right enters partial page"
    expect "$(call key Down)" "selected=9" "Down respects partial page cells"
    expect "$(call key Down)" "selected=9" "Down clamps in partial page"
    expect "$(call key Right)" "selected=9" "Right clamps in partial page"
    ux_expect_nav 9 6 keyboard "partial page boundary"
    expect "$(call key Left)" "selected=8" "Left stays inside partial page"
    expect "$(call key Left)" "selected=7" "Left stays inside partial page"
    expect "$(call key Left)" "selected=6" "Left reaches partial page start"
    expect "$(call key Left)" "selected=5" "Left returns from partial page"
    expect "$(call query '')" accepted "clear query"
    wait_for_call_field_eq results 30 100 status
    ux_expect_nav 6 6 keyboard "selection restored after clearing query"

    expect "$(call query not-present)" accepted "empty query"
    wait_for_call_field_eq results 0 100 status
    ux_expect_nav 0 0 keyboard "empty result selection"
    grid=$(call grid)
    must_contain "$grid" "selectedTile=none" "empty query selected a tile"
    expect "$(call key Down)" "selected=0" "Down with no results"
    expect "$(call key Right)" "selected=0" "Right with no results"
    expect "$(call query '')" accepted "restore after empty query"
    wait_for_call_field_eq results 30 100 status
    ux_expect_nav 6 6 keyboard "selection restored after empty query"

    echo "$grid"
    echo "LAUNCHER_UX_KEYBOARD_OK"
}

inner_ux_pointer() {
    ux_prepare 30 3 2

    expect "$(call hover 4)" "selected=4" "pointer hover selects"
    grid=$(call grid)
    expect_field "$grid" selectionSource pointer "hover selection source"
    must_contain "$grid" "keyboardFocus=false" "hover used keyboard focus"

    expect "$(call key Right)" "selected=5" "keyboard resumes from hover"
    ux_expect_nav 5 0 keyboard "keyboard after hover"

    expect "$(call hover 6)" "selected=6" "pointer hover crosses page"
    wait_for_call_field_eq pageStart 6 50 pageState
    wait_for_call_field_eq pageTransition false 50 pageState
    ux_expect_nav 6 6 pointer "pointer page crossing"

    expect "$(call pagePrev)" "selected=5" "page control moves left"
    ux_expect_nav 5 0 keyboard "page control previous"
    expect "$(call pageNext)" "selected=6" "page control moves right"
    ux_expect_nav 6 6 keyboard "page control next"
    state=$(call pageState)
    expect_field "$state" pageControls true "page controls visible"
    expect_field "$state" pagePrevEnabled true "previous control enabled"
    expect_field "$state" pageNextEnabled true "next control enabled"

    expect "$(call wheel 0 120 false)" "selected=9" "wheel resumes from pointer"
    expect "$(call wheel -120 0 true)" "selected=8" "horizontal wheel stays row-major"

    expect "$(call setDryRun true)" "dryRun=true" "pointer dry run"
    expect "$(call hover 1)" "selected=1" "pointer selects launch target"
    launched=$(call activate)
    # Results sort by display name, so global index 1 is Test App 10.
    must_contain "$launched" "dry-run:/bin/true theos-test-010" \
        "pointer click parity launched the wrong app"
    stats=$(call stats)
    must_contain "$stats" "lastLaunch=/bin/true theos-test-010" \
        "pointer click parity did not record the selected app"

    expect "$(call view favorites)" "favorites" "bottom view switch"
    bottom=$(call bottom)
    expect_field "$bottom" active favorites "bottom active after view switch"
    expect "$(call view all)" "all" "bottom view return"
    ux_expect_nav 0 0 keyboard "view switch resets selection"

    echo "$bottom"
    echo "$stats"
    echo "LAUNCHER_UX_POINTER_OK"
}

inner_ux_transitions() {
    ux_prepare 30 3 2

    expect "$(call setAnimationDuration 1500)" "animationDuration=1500" \
        "transition sampling duration"
    call resetStats >/dev/null
    before=$(call stats)
    expect "$(call select 5)" "selected=5" "transition starting cell"
    expect "$(call key Right)" "selected=6" "transition crosses the page boundary"

    moving=$(wait_for_call_text_capture "pagePhase=exit" 40 pageState)
    expect_field "$moving" pageStart 6 "moving page start"
    expect_field "$moving" displayedPageStart 0 "old page stays visible during exit"
    slide_x=$(field "$moving" pageSlideX)
    case "$slide_x" in
        ''|0) printf '%s\n' "$moving" >&2; fail "page slide did not move horizontally" ;;
        *[!0-9-]*) printf '%s\n' "$moving" >&2; fail "invalid page slide offset" ;;
    esac
    anim=$(wait_for_call_text_capture "pageActive=true" 40 animation)
    expect_field "$anim" pageActive true "page slide reported by animation"
    wait_for_call_text "pagePhase=enter" 40 pageState
    entering=$(call pageState)
    expect_field "$entering" displayedPageStart 6 "new page visible during enter"

    wait_for_call_field_eq pagePhase idle 60 pageState
    wait_for_call_field_eq pageTransition false 60 pageState
    wait_for_call_field_eq displayedPageStart 6 60 pageState
    settled=$(call pageState)
    expect_field "$settled" pageSlideX 0 "page slide settles at zero"
    expect_field "$settled" pageStart 6 "settled page start"

    after=$(call stats)
    expect_field "$after" delegates "$(field "$before" delegates)" \
        "page transition recreated delegates"
    expect_field "$after" iconFailures 0 "page transition icon failures"
    expect_field "$after" core 1 "page transition core instance"
    expect_field "$after" windows 1 "page transition window instance"

    call hide >/dev/null
    call pagePrev >/dev/null
    wait_for_call_field_eq displayedPageStart 0 30 pageState
    hidden=$(call pageState)
    expect_field "$hidden" pageTransition false "hidden page animation"
    expect_field "$hidden" pageStart 0 "hidden page state updated immediately"
    expect_field "$hidden" displayedPageStart 0 "hidden displayed page updated immediately"

    echo "$moving"
    echo "$settled"
    echo "$after"
    echo "LAUNCHER_UX_TRANSITIONS_OK"
}

inner_ux_preservation() {
    ux_prepare 30 3 2

    expect "$(call select 29)" "selected=29" "final page selection"
    grid=$(call grid)
    expect_field "$grid" page 24 "initial final page start"
    expect_field "$grid" pageIndex 4 "initial final page index"
    expect_field "$grid" pageCount 5 "initial page count"

    yq -i '.content.columns = 5 | .content.rows = 2' "$stage/config.yaml"
    wait_for_call_text "columns=5" 100 config
    wait_for_call_field_eq capacity 10 100 grid
    grid=$(call grid)
    expect_field "$grid" selected 29 "selection preserved across columns change"
    expect_field "$grid" page 20 "page start recomputed after columns change"
    expect_field "$grid" pageIndex 2 "page index recomputed after columns change"
    expect_field "$grid" pageCount 3 "page count recomputed after columns change"
    expect_field "$grid" pageTransition false "config change did not animate"

    yq -i '.content.rows = 1' "$stage/config.yaml"
    wait_for_call_text "rows=1" 100 config
    wait_for_call_field_eq capacity 5 100 grid
    grid=$(call grid)
    expect_field "$grid" selected 29 "selection preserved across rows change"
    expect_field "$grid" page 25 "page start recomputed after rows change"
    expect_field "$grid" pageCount 6 "page count recomputed after rows change"

    # Display-name sorting puts Test App 10 at global index 1.
    expect "$(call select 1)" "selected=1" "catalog change starting selection"
    before_id=$(field "$(call status)" selectedId)
    expect "$before_id" "theos-test-010" "starting selection id"

    rm -f "$stage/data/applications/theos-test-010.desktop"
    wait_for_call_field_eq entries 29 200 grid
    wait_for_call_field_eq results 29 200 status
    grid=$(call grid)
    expect_field "$grid" selected 1 "removed selection clamps to a real result"
    expect_field "$grid" page 0 "clamped selection stays on a valid page"
    clamped_id=$(field "$(call status)" selectedId)
    expect "$clamped_id" "theos-test-011" "clamped selection identity"

    write_single_app "$stage/data/applications" 10
    wait_for_call_field_eq entries 30 200 grid
    grid=$(call grid)
    expect_field "$grid" selected 1 "anchored id restored after catalog change"
    expect_field "$grid" page 0 "restored selection stays on a valid page"
    restored_id=$(field "$(call status)" selectedId)
    expect "$restored_id" "theos-test-010" "restored selection identity"

    rm -f "$stage"/data/applications/*.desktop
    wait_for_call_field_eq entries 0 200 grid
    wait_for_call_field_eq results 0 200 status
    grid=$(call grid)
    expect_field "$grid" selected 0 "empty catalog selection"
    expect_field "$grid" page 0 "empty catalog page"
    expect_field "$grid" pageCount 1 "empty catalog page count"
    must_contain "$grid" "selectedTile=none" "empty catalog selected a tile"
    expect "$(call key Down)" "selected=0" "Down is safe with an empty catalog"
    expect "$(call key Right)" "selected=0" "Right is safe with an empty catalog"

    echo "$grid"
    echo "LAUNCHER_UX_PRESERVATION_OK"
}

inner_ux_performance() {
    ux_prepare 60 5 3
    sleep 0.4
    before=$(call stats)
    max_delegates=15

    # Repeated mixed navigation must reuse the bounded delegate set and must
    # not create a second core, window, or content instance.
    i=0
    while [ "$i" -lt 12 ]; do
        call key Right >/dev/null
        call key Down >/dev/null
        call hover $(( (i * 7) % 60 )) >/dev/null
        call pageNext >/dev/null
        i=$((i + 1))
    done
    navigated=$(call stats)
    delegates=$(field "$navigated" delegates)
    icons=$(field "$navigated" icons)
    [ "$delegates" -le "$max_delegates" ] \
        || fail "repeated navigation grew delegates to $delegates"
    [ "$icons" -le "$max_delegates" ] \
        || fail "repeated navigation grew icon loads to $icons"
    expect_field "$navigated" iconFailures 0 "navigation icon failures"
    expect_field "$navigated" core 1 "navigation core instance"
    expect_field "$navigated" windows 1 "navigation window instance"
    expect_field "$navigated" content 1 "navigation content instance"

    # Sample activation latency through the same persistent socket path used
    # by the established latency check. Let the last bounded page slide settle
    # first so activation does not interleave with an entry replacement.
    wait_for_call_field_eq pagePhase idle 100 pageState
    # Drain icon-status events caused by the preceding navigation and by the
    # hide transition before zeroing counters. The measured activations then
    # start from a settled resident cache, matching the established latency
    # check's warm-up discipline.
    call hide >/dev/null
    call show >/dev/null
    sleep 0.4
    call hide >/dev/null
    sleep 0.4
    call resetStats >/dev/null
    direct=$(python3 "$stage/ipc_direct.py" "$qs_pid" \
        show hide show hide \
        show probe hide show probe hide show probe hide show probe hide show probe hide)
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
        expect "$response" shown "performance show $i"
        i=$((i + 1))
    done
    median=$(python3 -c 'import statistics,sys; print(int(statistics.median(int(x) for x in sys.argv[1:])))' \
        "$ms1" "$ms2" "$ms3" "$ms4" "$ms5")
    if [ "$median" -ge 100 ]; then
        printf 'samples-ms=%s,%s,%s,%s,%s\n' "$ms1" "$ms2" "$ms3" "$ms4" "$ms5" >&2
        fail "median activation latency after navigation is ${median} ms"
    fi

    stats=$(call stats)
    expect_field "$stats" core 1 "performance core instance"
    expect_field "$stats" windows 1 "performance window instance"
    expect_field "$stats" content 1 "performance content instance"
    expect_field "$stats" activations 7 "performance activation count"
    expect_field "$stats" catalogInit 0 "performance catalog reinitialization"
    expect_field "$stats" delegates 0 "performance delegate recreation"
    expect_field "$stats" iconFailures 0 "performance icon failures"
    # Asynchronous icon-ready events can still arrive after resetStats for the
    # bounded resident cache. The invariant is that activation never grows the
    # cache beyond the one bounded delegate set, and never fails an icon load.
    activation_icons=$(field "$stats" icons)
    [ "$activation_icons" -le "$max_delegates" ] \
        || fail "activation icon loads exceeded the bounded cache: $activation_icons"

    printf 'samples-ms=%s,%s,%s,%s,%s median-ms=%s activation-icons=%s\n' \
        "$ms1" "$ms2" "$ms3" "$ms4" "$ms5" "$median" "$activation_icons"
    echo "$navigated"
    echo "$stats"
    echo "LAUNCHER_UX_PERFORMANCE_OK"
}

inner_ux_glyphs() {
    artifacts="$root/docs/evidence/task-20261130-launcher-ux-navigation/criteria/crit-glyph-visual/artifacts"
    mkdir -p "$artifacts"
    write_visual_config "$stage/config.yaml"
    yq -i '.appearance["icon-size"] = 52' "$stage/config.yaml"
    generate_apps "$stage/data/applications" 30
    capture_screen "$artifacts/baseline.png"
    launch_qs "$stage/config.yaml"

    capture_screen "$artifacts/hidden.png"
    expect "$(call show)" shown "glyph visual show"
    wait_for_call_field_min delegates 15 100 grid
    sleep 0.4

    layout=$(call layout)
    bottom=$(call bottom)
    grid=$(call grid)
    capture_screen "$artifacts/visible.png"
    {
        echo "head=$(git -C "$root" rev-parse HEAD)"
        echo "layout=$layout"
        echo "bottom=$bottom"
        echo "grid=$grid"
        echo "status=$(call status)"
    } > "$artifacts/runtime.log"

    expect_field "$layout" navActive all "glyph visual active view"
    assert_layout_health "$layout"
    expect_field "$bottom" glyphFont FiraCode-Nerd-Font "bottom glyph font"

    python3 - "$artifacts/baseline.png" "$artifacts/hidden.png" "$artifacts/visible.png" \
        "$bottom" "$layout" <<'PY'
import subprocess
import sys

baseline_path, hidden_path, visible_path, bottom, layout = sys.argv[1:6]


def value(report, key):
    if key == "buttons" and "buttons=" in report:
        return report.split("buttons=", 1)[1]
    for token in report.split():
        if token.startswith(key + "="):
            return token.split("=", 1)[1]
    return None


def rgb(value_text):
    if not value_text or not value_text.startswith("#") or len(value_text) != 7:
        raise SystemExit(f"invalid colour: {value_text}")
    return tuple(int(value_text[i:i + 2], 16) for i in (1, 3, 5))


expected = [
    ("all", "All Applications", "U+F0570"),
    ("favorites", "Favorites", "U+F04CE"),
    ("recent", "Recent", "U+F02DA"),
    ("power", "Power", "U+F0425"),
]
buttons_raw = value(bottom, "buttons")
if not buttons_raw:
    raise SystemExit("bottom report has no button diagnostics")
buttons = buttons_raw.split("|")
if len(buttons) != len(expected):
    raise SystemExit(f"expected four bottom buttons, got {len(buttons)}")
if value(bottom, "glyphFont") != "FiraCode-Nerd-Font":
    raise SystemExit(f"unexpected glyph font: {value(bottom, 'glyphFont')}")

sizes, weights = set(), set()
for button, (action, label, code) in zip(buttons, expected):
    # Buttons are comma-separated inside one whitespace-free token.
    fields = dict(
        part.split("=", 1) for part in button.strip(",").split(",") if "=" in part
    )
    if fields.get("action") != action:
        raise SystemExit(f"wrong action in {button}")
    if fields.get("label") != label:
        raise SystemExit(f"label missing for {action}: {fields.get('label')}")
    if fields.get("glyph") != code:
        raise SystemExit(f"wrong glyph for {action}: {fields.get('glyph')}")
    if fields.get("glyphFont") != "FiraCode-Nerd-Font":
        raise SystemExit(f"wrong glyph font for {action}: {fields.get('glyphFont')}")
    if fields.get("glyphReady") != "true":
        raise SystemExit(f"glyph not ready for {action}")
    if not fields.get("iconReady") == "true":
        raise SystemExit(f"glyph diagnostic missing for {action}")
    sizes.add(fields.get("glyphSize"))
    weights.add(fields.get("glyphWeight"))

if len(sizes) != 1 or len(weights) != 1:
    raise SystemExit(f"inconsistent glyph size/weight: {sizes} {weights}")

dimensions = subprocess.check_output(
    ["magick", "identify", "-format", "%w %h", visible_path], text=True
).split()
width, height = int(dimensions[0]), int(dimensions[1])


def pixels(path):
    return subprocess.check_output(["magick", path, "-depth", "8", "rgb:-"])


visible_raw = pixels(visible_path)
hidden_raw = pixels(hidden_path)
baseline_raw = pixels(baseline_path)
panel_background = rgb(value(layout, "bg"))


def near_background(raw, x, y):
    index = (y * width + x) * 3
    r, g, b = raw[index], raw[index + 1], raw[index + 2]
    return all(abs(channel - base) <= 8 for channel, base in zip((r, g, b), panel_background))


rows = [y for y in range(height)
        if sum(near_background(visible_raw, x, y) for x in range(200, min(width, 1200))) > 700]
if not rows:
    raise SystemExit("no launcher panel found in the captured screenshot")
panel_top, panel_bottom = min(rows), max(rows)
cols = [x for x in range(width)
        if sum(near_background(visible_raw, x, y) for y in range(panel_top, panel_bottom + 1)) > 400]
if not cols:
    raise SystemExit("no launcher panel columns found")
panel_left = min(cols)

padding = int(value(layout, "padding"))
margin = int(value(bottom, "margin"))
spacing = int(value(bottom, "spacing"))
button_width = int(value(bottom, "buttonWidth"))
bottom_top = int(value(layout, "bottomTop"))

signatures = []
counts = []
for index, button in enumerate(buttons):
    fields = dict(part.split("=", 1) for part in button.strip(",").split(",") if "=" in part)
    text = rgb(fields["textColor"])
    glyph_x = panel_left + padding + margin + index * (button_width + spacing) + int(fields["glyphX"])
    glyph_y = panel_top + bottom_top + int(fields["glyphY"])
    glyph_width = int(fields["glyphWidth"])
    glyph_height = int(fields["glyphHeight"])
    ink = set()
    for y in range(glyph_y, min(height, glyph_y + glyph_height)):
        for x in range(glyph_x, min(width, glyph_x + glyph_width)):
            offset = (y * width + x) * 3
            sample = (visible_raw[offset], visible_raw[offset + 1], visible_raw[offset + 2])
            # Antialiased Nerd Font outlines, especially the thin power
            # glyph, spread colour across many intermediate values.
            if sum(abs(sample[channel] - text[channel]) for channel in range(3)) <= 120:
                ink.add((x - glyph_x, y - glyph_y))
    if len(ink) < 10:
        raise SystemExit(f"{fields['action']} glyph rendered only {len(ink)} pixels")
    signatures.append(frozenset(ink))
    counts.append(len(ink))

if len(set(signatures)) < 3:
    raise SystemExit("bottom glyphs are not visually distinct")

# Desktop chrome outside the launcher may animate independently. Assert only
# that the hidden launcher leaves its own bottom navigation region unchanged.
nav_left = panel_left
nav_right = min(width, panel_left + padding + margin * 2 + 4 * button_width + 3 * spacing)
nav_top = panel_top + bottom_top
nav_bottom = min(height, nav_top + int(value(bottom, "buttonHeight")))
hidden_changed = 0
for y in range(nav_top, nav_bottom):
    for x in range(nav_left, nav_right):
        offset = (y * width + x) * 3
        if sum(abs(hidden_raw[offset + c] - baseline_raw[offset + c]) for c in range(3)) > 6:
            hidden_changed += 1
if hidden_changed > 10:
    raise SystemExit(f"hidden launcher changed its nav region: {hidden_changed} pixels")

print(f"font=FiraCode-Nerd-Font codes={','.join(code for _, _, code in expected)} "
      f"ink={','.join(str(count) for count in counts)} distinct={len(set(signatures))} "
      f"hidden={hidden_changed} size={next(iter(sizes))} weight={next(iter(weights))}")
PY

    echo "$bottom"
    echo "LAUNCHER_UX_GLYPHS_OK"
}

inner_ux_warnings() {
    ux_prepare 30 3 2

    call select 0 >/dev/null
    call key Right >/dev/null
    call key Down >/dev/null
    call hover 9 >/dev/null
    call pagePrev >/dev/null
    call pageNext >/dev/null
    call setAnimationDuration 400 >/dev/null
    call key PageDown >/dev/null
    call key PageUp >/dev/null
    call query theos-test-02 >/dev/null
    sleep 0.3
    call query '' >/dev/null
    sleep 0.3

    log=$(cat "$stage/qs.log")
    for token in 'Warning' 'TypeError' 'ReferenceError' 'is not a function' \
        'Cannot read' 'Unknown' 'failed to load' 'QML'; do
        must_not_contain "$log" "$token" "QML diagnostic '$token'"
    done
    must_contain "$(cat "$stage/qs.log")" "LAUNCHER_CORE_READY" \
        "launcher did not report core readiness"

    echo "launcher-log-lines=$(wc -l < "$stage/qs.log")"
    echo "LAUNCHER_UX_WARNINGS_OK"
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
    layout) run_private_bus inner_layout ;;
    visual-config) run_private_bus inner_visual_config ;;
    visual-sessiond) run_private_bus inner_visual_sessiond ;;
    visual) run_private_bus inner_visual ;;
    search) run_private_bus inner_search ;;
    search-config) run_private_bus inner_search_config ;;
    search-sessiond) run_private_bus inner_search_sessiond ;;
    search-visual) run_private_bus inner_search_visual ;;
    grid) run_private_bus inner_grid ;;
    grid-lazy) run_private_bus inner_grid_lazy ;;
    grid-visual) run_private_bus inner_grid_visual ;;
    layout-rows) run_private_bus inner_layout_rows ;;
    layout-metrics) run_private_bus inner_layout_metrics ;;
    layout-bounds) run_private_bus inner_layout_bounds ;;
    layout-lazy) run_private_bus inner_layout_lazy ;;
    layout-visual) run_private_bus inner_layout_visual ;;
    bottom-nav) run_private_bus inner_bottom_nav ;;
    bottom-nav-power) run_private_bus inner_bottom_nav_power ;;
    bottom-nav-visual) run_private_bus inner_bottom_nav_visual ;;
    keyboard-axis) run_private_bus inner_keyboard_axis ;;
    keyboard-escape) run_private_bus inner_keyboard_escape ;;
    keyboard-wheel) run_private_bus inner_keyboard_wheel ;;
    animation-results) run_private_bus inner_animation_results ;;
    animation-exit) run_private_bus inner_animation_exit ;;
    visual-language) run_private_bus inner_visual_language ;;
    phase8-manual) run_private_bus inner_phase8_manual ;;
    phase8-sessiond) run_private_bus inner_phase8_sessiond ;;
    phase8-invalid) run_private_bus inner_phase8_invalid ;;
    ux-keyboard) run_private_bus inner_ux_keyboard ;;
    ux-pointer) run_private_bus inner_ux_pointer ;;
    ux-transitions) run_private_bus inner_ux_transitions ;;
    ux-preservation) run_private_bus inner_ux_preservation ;;
    ux-glyphs) run_private_bus inner_ux_glyphs ;;
    ux-performance) run_private_bus inner_ux_performance ;;
    ux-warnings) run_private_bus inner_ux_warnings ;;
    inner_core|inner_visibility|inner_latency|inner_idle|inner_catalog|inner_interaction|inner_manual|inner_sessiond|inner_mode|inner_views|inner_failure|inner_layout|inner_visual_config|inner_visual_sessiond|inner_visual|inner_search|inner_search_config|inner_search_sessiond|inner_search_visual|inner_grid|inner_grid_lazy|inner_grid_visual|inner_layout_rows|inner_layout_metrics|inner_layout_bounds|inner_layout_lazy|inner_layout_visual|inner_bottom_nav|inner_bottom_nav_power|inner_bottom_nav_visual|inner_keyboard_axis|inner_keyboard_escape|inner_keyboard_wheel|inner_animation_results|inner_animation_exit|inner_visual_language|inner_phase8_manual|inner_phase8_sessiond|inner_phase8_invalid|inner_ux_keyboard|inner_ux_pointer|inner_ux_transitions|inner_ux_preservation|inner_ux_glyphs|inner_ux_performance|inner_ux_warnings)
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
