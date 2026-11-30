import QtQuick
import Quickshell
import qs.services

// Reusable navigation tile for the launcher bottom bar.
//
// This is the small, genuinely shared part of the old inline bottom buttons:
// icon resolution with a semantic fallback, a rounded subtle surface, and one
// explicit click path. It uses launcher design tokens rather than a private
// palette so a configuration change reaches every navigation button at once.
Item {
    id: root

    required property string action
    property string label: root.action
    property string iconName: ""
    property bool active: false

    readonly property bool hovered: mouse.containsMouse
    readonly property int iconSize: Math.max(14, Math.min(20,
        Math.round(Config.fontSize + Config.navIconOffset)))
    readonly property int radius: Config.navRadius
    readonly property string surfaceColor: root.active ? Config.accentColor : Config.foregroundColor
    // Active uses a low-opacity accent wash; hover/idle use a neutral wash.
    // No border is drawn, so the active state stays subtle inside the popup.
    readonly property real surfaceOpacity: root.active ? Config.selectedOpacity
        : (root.hovered ? Config.hoverOpacity : Config.idleOpacity)
    readonly property string textColor: root.active ? Config.accentColor : Config.foregroundColor

    signal clicked()

    // Diagnostic-only report used by criterion verification. It mirrors the
    // rendered bindings without adding another input or icon path.
    function report(): string {
        return "action=" + root.action
            + ",label=" + root.label
            + ",icon=" + root.iconName
            + ",iconReady=" + (icon.status === Image.Ready)
            + ",active=" + root.active
            + ",hovered=" + root.hovered
            + ",surface=" + root.surfaceColor
            + ",surfaceOpacity=" + root.surfaceOpacity
            + ",textColor=" + root.textColor
            + ",radius=" + root.radius
            + ",iconSize=" + root.iconSize
            + ",iconGap=" + Config.navIconGap
            + ",inactiveOpacity=" + Config.inactiveGlyphOpacity
            + ",width=" + Math.round(root.width)
            + ",height=" + Math.round(root.height);
    }

    Rectangle {
        id: surface
        anchors.fill: parent
        radius: root.radius
        color: root.surfaceColor
        opacity: root.surfaceOpacity
    }

    Row {
        anchors.centerIn: parent
        spacing: Config.navIconGap

        Item {
            width: root.iconSize
            height: root.iconSize

            Image {
                id: icon
                anchors.fill: parent
                asynchronous: true
                cache: true
                fillMode: Image.PreserveAspectFit
                source: root.iconName ? Quickshell.iconPath(root.iconName) : ""
                visible: status === Image.Ready
            }

            Text {
                anchors.centerIn: parent
                visible: !icon.visible
                text: root.label.slice(0, 1).toUpperCase()
                color: root.textColor
                font.family: Config.fontFamily
                font.pixelSize: Math.max(12, Math.round(root.iconSize * 0.8))
                font.bold: true
            }
        }

        Text {
            id: labelText
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, root.width - root.iconSize - 22)
            text: root.label
            color: root.textColor
            opacity: root.active ? 1 : Config.inactiveGlyphOpacity
            elide: Text.ElideRight
            maximumLineCount: 1
            wrapMode: Text.NoWrap
            font.family: Config.fontFamily
            font.pixelSize: Config.fontSize
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
