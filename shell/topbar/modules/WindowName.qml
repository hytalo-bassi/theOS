import Quickshell
import QtQuick
import qs.services
import qs.components

Row {
    id: wn
    property var options: ({})

    spacing: 8

    readonly property int  maxWidth: options["max-width"] ?? 250
    readonly property bool showIcon: options["show-icon"] ?? true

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
        color: "#bdbdbd"
        font.pixelSize: 13
    }

    StyledText {
        anchors.verticalCenter: parent.verticalCenter
        text: Niri.focusedTitle
        color: "#cccccc"
        font.pixelSize: 13
        elide: Text.ElideRight
        width: Math.min(implicitWidth, wn.maxWidth)
    }
}
