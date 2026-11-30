import QtQuick
import Quickshell
import qs.services

// One application cell. Icons are resolved to a path but decoded only by this
// visible Image with asynchronous=true; there is no eager icon preloading. The
// item is created once by the fixed viewport and reused while the launcher is
// hidden and shown.
Item {
    id: root

    property var entry
    property int itemIndex: 0

    width: 100
    height: 100

    Rectangle {
        anchors.fill: parent
        anchors.margins: 5
        radius: 10
        color: itemIndex === Controller.selected
            ? Qt.rgba(0.50, 0.78, 1.0, 0.22)
            : "transparent"
        border.width: itemIndex === Controller.selected ? 1 : 0
        border.color: Config.accentColor
    }

    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 10
        width: Config.iconSize
        height: Config.iconSize

        Image {
            id: icon
            anchors.fill: parent
            asynchronous: true
            cache: true
            fillMode: Image.PreserveAspectFit
            source: {
                const name = root.entry?.icon || "";
                return name ? Quickshell.iconPath(name) : "";
            }
            visible: status === Image.Ready

            onStatusChanged: {
                if (status === Image.Ready)
                    Stats.iconLoads += 1;
                else if (status === Image.Error)
                    Stats.iconFailures += 1;
            }
        }

        Text {
            anchors.centerIn: parent
            visible: !icon.visible
            text: String(root.entry?.name || root.entry?.id || "?")
                .slice(0, 1).toUpperCase()
            color: Config.accentColor
            font.pixelSize: Math.max(14, Config.iconSize / 2)
            font.bold: true
        }
    }

    Text {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        color: itemIndex === Controller.selected ? Config.accentColor : Config.foregroundColor
        font.pixelSize: Config.fontSize
        text: root.entry?.name || root.entry?.id || ""
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {
            Controller.select(index);
            Controller.activate();
        }
    }

    Component.onCompleted: Stats.delegateCreations += 1
}
