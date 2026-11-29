import Quickshell
import Quickshell.Io
import QtQuick
import qs.components

StyledText {
    id: wifi
    property var options: ({})

    // ── Config (override any of these through `options`) ──────────────
    readonly property int    fontSize:      options["font-size"]           ?? 13

    readonly property color  colorNormal:   options["color-normal"]        ?? "#cccccc"
    readonly property color  colorOff:      options["color-off"]           ?? "#888888"
    readonly property color  tipBackground: options["tooltip-bg"]          ?? "#202020"
    readonly property color  tipForeground: options["tooltip-fg"]          ?? colorNormal

    readonly property int    tipMargin:     options["tooltip-margin"]      ?? 15
    readonly property int    tipEdgeMargin: options["tooltip-edge-margin"] ?? 4
    readonly property int    tipPadX:       options["tooltip-pad-x"]       ?? 10
    readonly property int    tipPadY:       options["tooltip-pad-y"]       ?? 5
    readonly property int    tipRadius:     options["tooltip-radius"]      ?? 8
    readonly property int    tipSlide:      options["tooltip-slide"]       ?? 10
    readonly property int    hoverDelay:    options["hover-delay"]         ?? 400

    readonly property string labelDisconnected: options["label-disconnected"] ?? "Disconnected"
    readonly property string tipSeparator:     options["tooltip-separator"]  ?? " • "

    readonly property bool   showSsid:      options["show-ssid"]          ?? true
    readonly property int    intervalMs:    (options.interval ?? 5)       * 1000

    readonly property string iconsDisconnected: options["icons-disconnected"] ?? "󰤯"
    readonly property var    iconsSignal:       options["icons-signal"]       ?? ["󰤟", "󰤢", "󰤥", "󰤨"]

    // ── State ─────────────────────────────────────────────────────────
    property bool connected: false
    property string ssid: ""
    property int signal: 0

    function glyphFor(sig, isConnected) {
        if (!isConnected || sig <= 0) return iconsDisconnected;
        const icons = iconsSignal;
        const i = Math.min(Math.floor((sig - 1) / (100 / icons.length)), icons.length - 1);
        return icons[Math.max(0, i)];
    }

    text: glyphFor(signal, connected)
    font.pixelSize: fontSize
    color: connected ? colorNormal : colorOff

    Tooltip {
        margin: wifi.tipMargin
        edgeMargin: wifi.tipEdgeMargin
        padX: wifi.tipPadX
        padY: wifi.tipPadY
        radius: wifi.tipRadius
        slide: wifi.tipSlide
        hoverDelay: wifi.hoverDelay
        background: wifi.tipBackground

        Text {
            text: !wifi.connected ? wifi.labelDisconnected : (wifi.ssid !== "" ? wifi.ssid + wifi.tipSeparator : "") + wifi.signal + "%"
            font: wifi.font
            color: wifi.tipForeground
        }
    }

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
