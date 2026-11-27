import QtQuick
import qs.services
import qs.components

Row {
    id: ws
    property var options: ({})

    readonly property int itemWidth:  options["item-width"]  ?? 22
    readonly property int itemHeight: options["item-height"] ?? 20

    spacing: options.spacing ?? 8

    Repeater {
        model: Niri.workspaces

        Rectangle {
            required property var modelData

            width: ws.itemWidth
            height: ws.itemHeight
            radius: 3
            color: modelData.is_focused ? "#d0d0d0"
                 : modelData.is_active  ? "#555555" : "transparent"

            StyledText {
                anchors.centerIn: parent
                text: modelData.name ?? modelData.idx
                font.pixelSize: 12
                color: modelData.is_focused ? "#202020"
                     : modelData.is_active  ? "#eeeeee" : "#888888"
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Niri.focusWorkspace(modelData.name ?? modelData.idx)
            }
        }
    }
}
