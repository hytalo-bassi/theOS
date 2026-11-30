import QtQuick
import Quickshell
import qs.services

// Stage 3 view: created once, on first access to the power view. Power actions
// are opt-in through config and never run from verification (dryRun mode).
Item {
    id: root
    anchors.fill: parent

    Component.onCompleted: Stats.noteView("power")

    function command(name: string): var {
        switch (name) {
        case "lock": return ["loginctl", "lock-session"];
        case "logout": return ["loginctl", "terminate-session"];
        case "suspend": return ["systemctl", "suspend"];
        case "reboot": return ["systemctl", "reboot"];
        case "shutdown": return ["systemctl", "poweroff"];
        default: return [];
        }
    }

    function trigger(name: string) {
        const cmd = root.command(name);
        if (cmd.length === 0)
            return;
        Stats.lastLaunch = cmd.join(" ");
        Stats.launches += 1;
        if (!Controller.dryRun)
            Quickshell.execDetached(cmd);
        Controller.hide();
    }

    Text {
        id: heading
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.top: parent.top
        anchors.topMargin: 8
        text: "Power"
        color: Config.accentColor
        font.pixelSize: Config.fontSize + 1
        font.bold: true
    }

    Column {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: heading.bottom
        anchors.topMargin: 12
        spacing: 8

        Repeater {
            model: Config.powerActions

            delegate: Item {
                width: parent.width - 36
                anchors.horizontalCenter: parent.horizontalCenter
                height: 38

                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: Qt.rgba(0.20, 0.21, 0.24, 0.75)
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData
                    color: Config.foregroundColor
                    font.pixelSize: Config.fontSize + 1
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.trigger(modelData)
                }
            }
        }
    }
}
