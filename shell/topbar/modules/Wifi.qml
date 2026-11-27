import Quickshell
import Quickshell.Io
import QtQuick
import qs.components

StyledText {
    id: wifi
    property var options: ({})

    property bool connected: false
    property string ssid: ""
    property int signal: 0

    readonly property bool showSsid: options["show-ssid"] ?? true
    readonly property int intervalMs: (options.interval ?? 5) * 1000

    text: !connected ? "WIFI off"
        : (showSsid && ssid !== "" ? ssid + " " : "WIFI ") + signal + "%"
    font.pixelSize: 13
    color: connected ? "#cccccc" : "#888888"

    function parse(out) {
        let found = false;
        for (const line of out.split("\n")) {
            // terse format: IN-USE:SIGNAL:SSID  (":" inside the SSID is escaped as "\:")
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
