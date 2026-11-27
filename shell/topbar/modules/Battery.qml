import Quickshell.Services.UPower
import QtQuick
import qs.components

StyledText {
    id: bat
    property var options: ({})

    // ── Config (override any of these through `options`) ──────────────
    readonly property int    lowAt:         options["low-threshold"]       ?? 20
    readonly property int    fontSize:      options["font-size"]           ?? 13

    readonly property color  colorNormal:   options["color-normal"]        ?? "#cccccc"
    readonly property color  colorLow:      options["color-low"]           ?? "#e06c75"
    readonly property color  tipBackground: options["tooltip-bg"]          ?? "#202020"
    readonly property color  tipForeground: options["tooltip-fg"]          ?? colorNormal

    readonly property int    tipMargin:     options["tooltip-margin"]      ?? 15
    readonly property int    tipEdgeMargin: options["tooltip-edge-margin"] ?? 4
    readonly property int    tipPadX:       options["tooltip-pad-x"]       ?? 10
    readonly property int    tipPadY:       options["tooltip-pad-y"]       ?? 5
    readonly property int    tipRadius:     options["tooltip-radius"]      ?? 8
    readonly property int    tipSlide:      options["tooltip-slide"]       ?? 10
    readonly property int    hoverDelay:    options["hover-delay"]         ?? 400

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
        margin: bat.tipMargin
        edgeMargin: bat.tipEdgeMargin
        padX: bat.tipPadX
        padY: bat.tipPadY
        radius: bat.tipRadius
        slide: bat.tipSlide
        hoverDelay: bat.hoverDelay
        background: bat.tipBackground

        Text {
            text: bat.pct + "%" + bat.tipSeparator + bat.stateLabel
            font: bat.font
            color: bat.tipForeground
        }
    }
}
