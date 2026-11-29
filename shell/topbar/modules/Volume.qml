import Quickshell.Services.Pipewire
import QtQuick
import qs.components

StyledText {
    id: vol
    property var options: ({})

    // ── Config (override any of these through `options`) ──────────────
    readonly property int    fontSize:      options["font-size"]           ?? 13

    readonly property color  colorNormal:   options["color-normal"]        ?? "#cccccc"
    readonly property color  colorMuted:    options["color-muted"]         ?? "#888888"
    readonly property color  tipBackground: options["tooltip-bg"]          ?? "#202020"
    readonly property color  tipForeground: options["tooltip-fg"]          ?? colorNormal

    readonly property int    tipMargin:     options["tooltip-margin"]      ?? 15
    readonly property int    tipEdgeMargin: options["tooltip-edge-margin"] ?? 4
    readonly property int    tipPadX:       options["tooltip-pad-x"]       ?? 10
    readonly property int    tipPadY:       options["tooltip-pad-y"]       ?? 5
    readonly property int    tipRadius:     options["tooltip-radius"]      ?? 8
    readonly property int    tipSlide:      options["tooltip-slide"]       ?? 10
    readonly property int    hoverDelay:    options["hover-delay"]         ?? 400

    readonly property string labelMuted:    options["label-muted"]         ?? "Muted"

    readonly property var    iconsMuted:    options["icons-muted"]         ?? "󰖁"
    readonly property var    iconsLow:      options["icons-low"]           ?? "󰕿"
    readonly property var    iconsMed:      options["icons-med"]           ?? "󰖀"
    readonly property var    iconsHigh:     options["icons-high"]          ?? "󰕾"

    // ── State ─────────────────────────────────────────────────────────
    readonly property var    sink:          Pipewire.defaultAudioSink
    readonly property real   level:         sink?.audio?.volume ?? 0
    readonly property bool   muted:         sink?.audio?.muted ?? false
    readonly property real   step:          options.step ?? 0.05
    readonly property real   maxLevel:      options["max-volume"] ?? 1.0
    readonly property int    pct:           Math.round(level * 100)

    // PipeWire nodes only expose audio properties while tracked
    PwObjectTracker { objects: vol.sink ? [vol.sink] : [] }

    function glyphFor(p, isMuted) {
        if (isMuted || p <= 0) return iconsMuted;
        if (p <= 20) return iconsLow;
        if (p <= 50) return iconsMed;
        return iconsHigh;
    }

    text: glyphFor(pct, muted)
    font.pixelSize: fontSize
    color: muted ? colorMuted : colorNormal

    Tooltip {
        margin: vol.tipMargin
        edgeMargin: vol.tipEdgeMargin
        padX: vol.tipPadX
        padY: vol.tipPadY
        radius: vol.tipRadius
        slide: vol.tipSlide
        hoverDelay: vol.hoverDelay
        background: vol.tipBackground

        Text {
            text: vol.muted ? vol.labelMuted : (vol.pct + "%")
            font: vol.font
            color: vol.tipForeground
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: if (vol.sink?.audio) vol.sink.audio.muted = !vol.muted
        onWheel: wheel => {
            if (!vol.sink?.audio) return;
            const delta = wheel.angleDelta.y > 0 ? vol.step : -vol.step;
            vol.sink.audio.volume = Math.max(0, Math.min(vol.maxLevel, vol.level + delta));
        }
    }
}
