import Quickshell.Services.Pipewire
import QtQuick
import qs.components

StyledText {
    id: vol
    property var options: ({})
    property var style: ({})

    // ── Config (override any of these through `options` or parent style) ──
    readonly property color  foreground:    options["color-normal"]        ?? style.foreground ?? "#cccccc"
    readonly property color  accent:        style.accent                  ?? "#d0d0d0"
    readonly property color  colorNormal:   foreground
    readonly property color  colorMuted:    options["color-muted"]         ?? "#888888"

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
        margin: vol.tooltipMargin
        edgeMargin: vol.tooltipEdgeMargin
        padX: vol.tooltipPadX
        padY: vol.tooltipPadY
        radius: vol.tooltipRadius
        slide: vol.tooltipSlide
        hoverDelay: vol.hoverDelay
        background: vol.tooltipBackground

        Text {
            text: vol.muted ? vol.labelMuted : (vol.pct + "%")
            font: vol.font
            color: vol.tooltipForeground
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
