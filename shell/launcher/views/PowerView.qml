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

    function powerReport(): string {
        return "height=" + Math.round(actionRepeater.itemAt(0)?.height ?? 0)
            + " radius=" + (actionRepeater.count > 0
                ? actionRepeater.itemAt(0).surfaceRadius : 0)
            + " gap=" + actions.spacing
            + " inset=" + Config.powerItemInset
            + " padding=" + Config.powerItemPadding
            + " surface=" + Config.powerSurface;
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
        anchors.leftMargin: Config.sectionGap
        anchors.top: parent.top
        anchors.topMargin: Config.gridHeadingGap
        text: "Power"
        color: Config.accentColor
        font.pixelSize: Config.fontSize + Config.headingFontOffset
        font.bold: true
    }

    Column {
        id: actions
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: heading.bottom
        anchors.topMargin: Config.sectionSpacing
        spacing: Config.powerItemGap

        Repeater {
            id: actionRepeater
            model: Config.powerActions

            delegate: Item {
                width: parent.width - Config.powerItemInset
                anchors.horizontalCenter: parent.horizontalCenter
                height: Config.powerItemHeight

                readonly property int surfaceRadius: surface.radius

                Rectangle {
                    id: surface
                    anchors.fill: parent
                    radius: Config.powerItemRadius
                    color: Config.powerSurface
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Config.powerItemPadding
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData
                    color: Config.foregroundColor
                    font.pixelSize: Config.fontSize + Config.headingFontOffset
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.trigger(modelData)
                }
            }
        }
    }
}
