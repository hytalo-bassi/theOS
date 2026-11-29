#!/bin/sh
# One-shot migration of the established Quickshell topbar config.yaml into
# theos-sessiond. This script never writes the local config file.
#
# Overrides:
#   TOPBAR_CONFIG  Explicit local config path.
#   XDG_CONFIG_HOME Base for the default local config path.
set -eu

if ! command -v yq >/dev/null 2>&1; then
    echo "error: yq is required to migrate the topbar configuration" >&2
    exit 1
fi
if ! command -v theosctl >/dev/null 2>&1; then
    echo "error: theosctl is required to migrate the topbar configuration" >&2
    exit 1
fi

if [ -n "${TOPBAR_CONFIG:-}" ]; then
    config=$TOPBAR_CONFIG
elif [ -n "${XDG_CONFIG_HOME:-}" ]; then
    config=$XDG_CONFIG_HOME/quickshell/topbar/config.yaml
else
    config=${HOME:-.}/.config/quickshell/topbar/config.yaml
fi

if [ ! -f "$config" ]; then
    echo "error: topbar config not found: $config" >&2
    exit 1
fi

namespace=config.quickshell_topbar
failed=0
transferred=0

transfer() {
    canonical=$1
    expr=$2
    kind=$3

    raw=$(yq -o=json "$expr // null" "$config")
    if [ -z "$raw" ] || [ "$raw" = "null" ]; then
        return 0
    fi

    case "$kind" in
        string) arg="string:$(yq -r "$expr" "$config")" ;;
        bool)   arg="bool:$(yq -r "$expr" "$config")" ;;
        json)   arg="json:$raw" ;;
        *)      arg=$(yq -r "$expr" "$config") ;;
    esac

    if output=$(theosctl set "$canonical" "$arg" --json 2>&1); then
        transferred=$((transferred + 1))
        printf 'ok: %s\n' "$canonical"
    else
        failed=1
        printf 'error: could not transfer %s: %s\n' "$canonical" "$output" >&2
    fi
}

report_unknown() {
    label=$1
    expr=$2
    shift 2
    keys=$(yq -r "$expr | keys | .[]?" "$config" 2>/dev/null || true)
    [ -z "$keys" ] && return 0
    printf '%s\n' "$keys" | while IFS= read -r key; do
        [ -z "$key" ] && continue
        known=no
        for candidate in "$@"; do
            [ "$key" = "$candidate" ] && known=yes
        done
        if [ "$known" = no ]; then
            printf 'warning: untransferred %s: %s\n' "$label" "$key" >&2
        fi
    done
}

report_unknown "top-level key" "." configuration left center right bar modules style icons
report_unknown "bar key" ".bar" height font width-tolerance
report_unknown "module" ".modules" wifi volume battery

for module in wifi volume battery; do
    case "$module" in
        wifi)
            report_unknown "wifi option" ".modules.wifi" interval show-ssid on-click
            ;;
        volume)
            report_unknown "volume option" ".modules.volume" step max-volume
            ;;
        battery)
            report_unknown "battery option" ".modules.battery" low-threshold
            ;;
    esac
done

report_unknown "style key" ".style" foreground accent font-size tooltip-bg \
    tooltip-fg tooltip-margin tooltip-edge-margin tooltip-pad-x tooltip-pad-y \
    tooltip-radius tooltip-slide hover-delay

transfer "$namespace.height" '.bar.height' int
transfer "$namespace.font" '.bar.font' string
transfer "$namespace.width_tolerance" '.bar["width-tolerance"]' int
transfer "$namespace.layout_left" '.left' json
transfer "$namespace.layout_center" '.center' json
transfer "$namespace.layout_right" '.right' json
transfer "$namespace.wifi_interval" '.modules.wifi.interval' int
transfer "$namespace.wifi_show_ssid" '.modules.wifi["show-ssid"]' bool
transfer "$namespace.wifi_on_click" '.modules.wifi["on-click"]' json
transfer "$namespace.volume_step" '.modules.volume.step' float
transfer "$namespace.volume_max_volume" '.modules.volume["max-volume"]' float
transfer "$namespace.battery_low_threshold" '.modules.battery["low-threshold"]' int
transfer "$namespace.foreground" '.style.foreground' string
transfer "$namespace.accent" '.style.accent' string
transfer "$namespace.font_size" '.style["font-size"]' int
transfer "$namespace.tooltip_background" '.style["tooltip-bg"]' string
transfer "$namespace.tooltip_foreground" '.style["tooltip-fg"]' string
transfer "$namespace.tooltip_margin" '.style["tooltip-margin"]' int
transfer "$namespace.tooltip_edge_margin" '.style["tooltip-edge-margin"]' int
transfer "$namespace.tooltip_pad_x" '.style["tooltip-pad-x"]' int
transfer "$namespace.tooltip_pad_y" '.style["tooltip-pad-y"]' int
transfer "$namespace.tooltip_radius" '.style["tooltip-radius"]' int
transfer "$namespace.tooltip_slide" '.style["tooltip-slide"]' int
transfer "$namespace.hover_delay" '.style["hover-delay"]' int
transfer "$namespace.icons" '.icons' json

printf 'migration: %s value(s) transferred\n' "$transferred"
if [ "$failed" -ne 0 ]; then
    echo "error: migration completed with failures" >&2
    exit 1
fi
printf 'MIGRATION_DONE\n'
