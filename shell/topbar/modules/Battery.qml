import Quickshell.Services.UPower
import QtQuick
import qs.components

StyledText {
    id: bat
    property var options: ({})
    property var style: ({})

    // ── Config (override any of these through `options` or parent style) ──
    readonly property int    lowAt:         options["low-threshold"]       ?? 20

    readonly property color  foreground:    options["color-normal"]        ?? style.foreground ?? "#cccccc"
    readonly property color  accent:        style.accent                  ?? "#d0d0d0"
    readonly property color  colorNormal:   foreground
    readonly property color  colorLow:      options["color-low"]           ?? "#e06c75"

    readonly property int    fontSize:      options["font-size"]           ?? style.fontSize ?? 13

    readonly property color  tooltipBackground: options["tooltip-bg"]     ?? style.tooltipBackground ?? "#202020"
    readonly property color  tooltipForeground: options["tooltip-fg"]     ?? style.tooltipForeground ?? foreground
    readonly property int    tooltipMargin:     options["tooltip-margin"] ?? style.tooltipMargin ?? 15
    readonly property int    tooltipEdgeMargin: options["tooltip-edge-margin"] ?? style.tooltipEdgeMargin ?? 4
    readonly property int    tooltipPadX:       options["tooltip-pad-x"]  ?? style.tooltipPadX ?? 10
    readonly property int    tooltipPadY:       options["tooltip-pad-y"]  ?? style.tooltipPadY ?? 5
    readonly property int    tooltipRadius:     options["tooltip-radius"] ?? style.tooltipRadius ?? 8
    readonly property int    tooltipSlide:      options["tooltip-slide"]  ?? style.tooltipSlide ?? 10
    readonly property int    hoverDelay:        options["hover-delay"]    ?? style.hoverDelay ?? 400

    readonly property string tipSeparator:     options["tooltip-separator"] ?? " • "
    readonly property string labelCharging:    options["label-charging"]    ?? "Charging"
    readonly property string labelFull:        options["label-full"]        ?? "Full"
    readonly property string labelDischarging: options["label-discharging"] ?? "Discharging"

    readonly property var chargingIcons:    options["icons-charging"]
        ?? ["󰢜","󰂆","󰂇","󰂈","󰢝","󰂉","󰢞","󰂊","󰂋","󰂅"]
    readonly property var dischargingIcons: options["icons-discharging"]
        ?? ["󰁺","󰁻","󰁼","󰁽","󰁾","󰁿","󰂀","󰂁","󰂂","󰁹"]

    // ── State ─────────────────────────────────────────────────────────
    readonly property var dev: UPower.displayDevice
    readonly property int pct: Math.round((dev?.percentage ?? 0) * 100)
    readonly property bool full: dev?.state === UPowerDeviceState.FullyCharged
    readonly property bool charging: dev?.state === UPowerDeviceState.Charging || full
    readonly property string stateLabel:
        full ? labelFull : (charging ? labelCharging : labelDischarging)

    function glyphFor(p, chg) {
        const icons = chg ? chargingIcons : dischargingIcons;
        const i = Math.min(Math.floor(p * icons.length / 100), icons.length - 1);
        return icons[i];
    }

    visible: dev?.isPresent ?? false
    text: glyphFor(pct, charging)
    font.pixelSize: fontSize
    color: !charging && pct <= lowAt ? colorLow : colorNormal

    Tooltip {
        margin: bat.tooltipMargin
        edgeMargin: bat.tooltipEdgeMargin
        padX: bat.tooltipPadX
        padY: bat.tooltipPadY
        radius: bat.tooltipRadius
        slide: bat.tooltipSlide
        hoverDelay: bat.hoverDelay
        background: bat.tooltipBackground

        Text {
            text: bat.pct + "%" + bat.tipSeparator + bat.stateLabel
            font: bat.font
            color: bat.tooltipForeground
        }
    }
}
