import Quickshell.Services.UPower
import QtQuick
import qs.components

Row {
    id: bat
    property var options: ({})

    spacing: 6

    readonly property var dev: UPower.displayDevice
    readonly property int pct: Math.round((dev?.percentage ?? 0) * 100)
    readonly property bool charging: dev?.state === UPowerDeviceState.Charging
                                  || dev?.state === UPowerDeviceState.FullyCharged
    readonly property int lowAt: options["low-threshold"] ?? 20

    readonly property bool critical: pct <= lowAt

    readonly property string iconName: {
        const chgSuffix = charging ? "-charging" : "";
        if (critical) return "battery-caution" + chgSuffix;
        if (pct >= 90) return "battery-full" + chgSuffix;
        if (pct >= 60) return "battery-good" + chgSuffix;
        if (pct >= 30) return "battery-medium" + chgSuffix;
        return "battery-low" + chgSuffix;
    }

    IconItem {
        name: bat.iconName
        size: 16
        color: bat.critical ? "#e06c75" : "#cccccc"
        fallbackText: bat.charging ? "CHG" : "BAT"
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: bat.pct + "%"
        font.pixelSize: 13
        color: bat.critical ? "#e06c75" : "#cccccc"
    }
}
