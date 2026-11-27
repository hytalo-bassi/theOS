import Quickshell
import Quickshell.Io
import QtQuick
import qs.components
import qs.services

Row {
    id: wifi
    property var options: ({})

    spacing: 6

    property bool connected: false
    property string ssid: ""
    property int signal: 0

    readonly property bool showSsid: options["show-ssid"] ?? true
    readonly property int intervalMs: (options.interval ?? 5) * 1000

    readonly property string iconName: {
        if (!connected) return "network-wireless-disconnected";
        if (signal >= 90) return "network-wireless-signal-excellent";
        if (signal >= 50) return "network-wireless-signal-good";
        if (signal >= 25) return "network-wireless-signal-ok";
        return "network-wireless-signal-weak";
    }

    IconItem {
        name: wifi.iconName
        size: 16
        color: wifi.connected ? "#cccccc" : "#888888"
        fallbackText: "WIFI"
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: !connected ? "off"
            : (showSsid && ssid !== "" ? ssid : signal + "%")
        font.pixelSize: 13
        color: wifi.connected ? "#cccccc" : "#888888"
    }

    function parse(out) {
        let found = false;
        for (const line of out.split("\n")) {
            const m = line.match(/^(\*| ):(\d+):(.*)$/);
            if (m && m[1] === "*") {
                connected = true;
                signal = parseInt(m[2]);
                ssid = m[3].replace(/\\:/g, ":").replace(/\\\\/g, "\\");
                found = true;
                break;
            }
        }
        if (!found) { connected = false; ssid = ""; signal = 0; }
    }

    Process {
        id: proc
        command: ["nmcli", "-t", "-f", "IN-USE,SIGNAL,SSID", "dev", "wifi", "list", "--rescan", "no"]
        stdout: StdioCollector {
            onStreamFinished: wifi.parse(text)
        }
    }

    Timer {
        interval: wifi.intervalMs
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!proc.running) proc.running = true
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            const cmd = wifi.options["on-click"];
            if (cmd) Quickshell.execDetached(cmd);
        }
    }
}
