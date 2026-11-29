import Quickshell
import QtQuick
import qs.services
import qs.components

Row {
    id: wn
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

    readonly property int  maxWidth: options["max-width"] ?? 250
    readonly property bool showIcon: options["show-icon"] ?? true

    spacing: 8

    Image {
        id: appIcon
        anchors.verticalCenter: parent.verticalCenter
        width: 16; height: 16
        sourceSize.width: 16; sourceSize.height: 16
        source: wn.showIcon && Niri.focusedAppId !== ""
                ? Quickshell.iconPath(Niri.focusedAppId, true) : ""
        visible: source !== ""
    }

    // fallback glyph when there is no icon
    StyledText {
        anchors.verticalCenter: parent.verticalCenter
        visible: wn.showIcon && !appIcon.visible
        text: "▣"
        color: wn.accent
        font.pixelSize: wn.fontSize
    }

    StyledText {
        anchors.verticalCenter: parent.verticalCenter
        text: Niri.focusedTitle
        color: wn.foreground
        font.pixelSize: wn.fontSize
        elide: Text.ElideRight
        width: Math.min(implicitWidth, wn.maxWidth)
    }
}
