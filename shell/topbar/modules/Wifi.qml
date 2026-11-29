import Quickshell
import Quickshell.Io
import QtQuick
import qs.components

StyledText {
    id: wifi
    property var options: ({})
    property var style: ({})

    // ── Config (override any of these through `options` or parent style) ──
    readonly property color  foreground:    options["color-normal"]        ?? style.foreground ?? "#cccccc"
    readonly property color  accent:        style.accent                  ?? "#d0d0d0"
    readonly property color  colorNormal:   foreground
    readonly property color  colorOff:      options["color-off"]           ?? "#888888"

    readonly property int    fontSize:      options["font-size"]           ?? style.fontSize ?? 13

    readonly property color  tooltipBackground: options["tooltip-bg"]     ?? style.tooltipBackground ?? "#202020"
    readonly property color  tooltipForeground: options["tooltip-fg"]     ?? style.tooltipForeground ?? foreground
    readonly property int    tooltipMargin:     options["tooltip-margin"] ?? style.tooltipMargin ?? 15
    readonly property int    tooltipEdgeMargin: options["tooltip-edge-margin"] ?? style.tooltipEdgeMargin ?? 4
    readonly property int    tooltipPadX:       options["tooltip-pad-x"]  ?? style.tooltipPadX ?? 10
    readonly property int    tooltipPadY:       options["tooltip-pad-y"]  ?? style.tooltipPadY ?? 5
    readonly property int    tooltipRadius:     options["tooltip-radius"] ?? style.tooltipRadius ?? 8
    readonly property int    tooltipSlide:      options["tooltip-slide"]  ?? style.tooltipSlide ?? 10
    readonly property int    hoverDelay:        options["hover-delay"]    ?? style.hoverDelay ?? 400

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
        margin: wifi.tooltipMargin
        edgeMargin: wifi.tooltipEdgeMargin
        padX: wifi.tooltipPadX
        padY: wifi.tooltipPadY
        radius: wifi.tooltipRadius
        slide: wifi.tooltipSlide
        hoverDelay: wifi.hoverDelay
        background: wifi.tooltipBackground

        Text {
            text: !wifi.connected ? wifi.labelDisconnected : (wifi.ssid !== "" ? wifi.ssid + wifi.tipSeparator : "") + wifi.signal + "%"
            font: wifi.font
            color: wifi.tooltipForeground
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
