import QtQuick
import qs.services
import qs.components

Row {
    id: ws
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

    readonly property int itemWidth:  options["item-width"]  ?? 22
    readonly property int itemHeight: options["item-height"] ?? 20
    readonly property int labelSize: Math.max(1, fontSize - 1)

    spacing: options.spacing ?? 8

    Repeater {
        model: Niri.workspaces

        Rectangle {
            required property var modelData

            width: ws.itemWidth
            height: ws.itemHeight
            radius: 3
            color: modelData.is_focused ? ws.accent
                 : modelData.is_active  ? "#555555" : "transparent"

            StyledText {
                anchors.centerIn: parent
                text: modelData.name ?? modelData.idx
                font.pixelSize: ws.labelSize
                color: modelData.is_focused ? "#202020"
                     : modelData.is_active  ? ws.accent : ws.foreground
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Niri.focusWorkspace(modelData.name ?? modelData.idx)
            }
        }
    }
}
