import QtQuick
import Quickshell
import qs.components

StyledText {
    property var options: ({})
    property var style: ({})

    // ── Config (override any of these through `options` or parent style) ──
    readonly property color foreground: options["color-normal"] ?? style.foreground ?? "#cccccc"
    readonly property color accent: style.accent ?? "#d0d0d0"
    readonly property int fontSize: options["font-size"] ?? style.fontSize ?? 13

    readonly property color tooltipBackground: options["tooltip-bg"] ?? style.tooltipBackground ?? "#202020"
    readonly property color tooltipForeground: options["tooltip-fg"] ?? style.tooltipForeground ?? foreground
    readonly property int tooltipMargin: options["tooltip-margin"] ?? style.tooltipMargin ?? 15
    readonly property int tooltipEdgeMargin: options["tooltip-edge-margin"] ?? style.tooltipEdgeMargin ?? 4
    readonly property int tooltipPadX: options["tooltip-pad-x"] ?? style.tooltipPadX ?? 10
    readonly property int tooltipPadY: options["tooltip-pad-y"] ?? style.tooltipPadY ?? 5
    readonly property int tooltipRadius: options["tooltip-radius"] ?? style.tooltipRadius ?? 8
    readonly property int tooltipSlide: options["tooltip-slide"] ?? style.tooltipSlide ?? 10
    readonly property int hoverDelay: options["hover-delay"] ?? style.hoverDelay ?? 400

    SystemClock { id: clock; precision: SystemClock.Minutes }

    color: foreground
    font.pixelSize: fontSize
    text: Qt.formatDateTime(clock.date, options.format ?? "HH:mm")
}
