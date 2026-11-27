import Quickshell.Services.UPower
import QtQuick
import qs.components

StyledText {
    id: bat
    property var options: ({})

    readonly property var dev: UPower.displayDevice
    readonly property int pct: Math.round((dev?.percentage ?? 0) * 100)
    readonly property bool charging: dev?.state === UPowerDeviceState.Charging
                                  || dev?.state === UPowerDeviceState.FullyCharged
    readonly property int lowAt: options["low-threshold"] ?? 20

    text: (charging ? "CHG " : "BAT ") + pct + "%"
    font.pixelSize: 13
    color: !charging && pct <= lowAt ? "#e06c75" : "#cccccc"
}
