import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: root

    // ---------- tunables ----------
    property int barHeight: 30
    property int triggerHeight: 3      // px at the top edge that reveal the bar
    property int hideDelayMs: 400      // grace time after the mouse leaves the bar
    property int widthTolerance: 0     // raise (e.g. 2 * niri gaps) to also catch maximized columns with gaps

    // ---------- global control variable ----------
    // true => bar is always shown, never hides
    property bool forceTopbarInScreen: false

    // ---------- niri state ----------
    property var workspaces: []
    property var windows: ({})
    property var outputs: ({})
    property int focusedWindowId: -1
    property string focusedTitle: "Desktop"
    property string focusedAppId: ""

    property bool fullscreenActive: false
    property bool revealedByMouse: false
    readonly property bool barHidden: fullscreenActive && !forceTopbarInScreen && !revealedByMouse

    onFullscreenActiveChanged: {
        if (!fullscreenActive) {
            revealedByMouse = false;
            hideTimer.stop();
        }
    }

    function updateFocused() {
        const w = windows[focusedWindowId];
        focusedTitle = w ? (w.title ?? "") : "Desktop";
        focusedAppId = w ? (w.app_id ?? "") : "";
    }

    function recompute() {
        updateFocused();
        let result = false;
        const w = windows[focusedWindowId];
        if (w && !w.is_floating && w.layout && w.layout.window_size) {
            const ws = workspaces.find(x => x.id === w.workspace_id);
            const out = ws ? outputs[ws.output] : null;
            if (ws && ws.is_focused && out && out.logical)
                result = w.layout.window_size[0] >= out.logical.width - widthTolerance;
        }
        fullscreenActive = result;
    }

    function refreshOutputs() {
        if (!outputsProc.running) outputsProc.running = true;
    }

    function handleEvent(ev) {
        if (ev.WorkspacesChanged) {
            workspaces = ev.WorkspacesChanged.workspaces.slice().sort(
                (a, b) => a.output === b.output ? a.idx - b.idx : a.output.localeCompare(b.output));
            refreshOutputs();
        } else if (ev.WorkspaceActivated) {
            const id = ev.WorkspaceActivated.id;
            const focused = ev.WorkspaceActivated.focused;
            const target = workspaces.find(w => w.id === id);
            workspaces = workspaces.map(w => {
                const c = Object.assign({}, w);
                if (target && w.output === target.output)
                    c.is_active = (w.id === id);
                if (focused)
                    c.is_focused = (w.id === id);
                return c;
            });
        } else if (ev.WindowsChanged) {
            const map = {};
            for (const w of ev.WindowsChanged.windows) {
                map[w.id] = w;
                if (w.is_focused) focusedWindowId = w.id;
            }
            windows = map;
        } else if (ev.WindowOpenedOrChanged) {
            const w = ev.WindowOpenedOrChanged.window;
            const map = Object.assign({}, windows);
            map[w.id] = w;
            windows = map;
            if (w.is_focused) focusedWindowId = w.id;
        } else if (ev.WindowClosed) {
            const id = ev.WindowClosed.id;
            const map = Object.assign({}, windows);
            delete map[id];
            windows = map;
            if (focusedWindowId === id) focusedWindowId = -1;
        } else if (ev.WindowFocusChanged) {
            focusedWindowId = ev.WindowFocusChanged.id ?? -1;
        } else if (ev.WindowLayoutsChanged) {
            const map = Object.assign({}, windows);
            for (const change of ev.WindowLayoutsChanged.changes) {
                const id = change[0];
                if (map[id]) map[id] = Object.assign({}, map[id], { layout: change[1] });
            }
            windows = map;
        } else {
            return; // irrelevant event
        }
        recompute();
    }

    // ---------- mouse reveal ----------
    function reveal() {
        revealedByMouse = true;
        hideTimer.restart();
    }
    function onBarHover(hovered) {
        if (hovered) hideTimer.stop();
        else hideTimer.restart();
    }
    Timer {
        id: hideTimer
        interval: root.hideDelayMs
        onTriggered: root.revealedByMouse = false
    }

    // ---------- IPC: qs ipc call topbar ... ----------
    IpcHandler {
        target: "topbar"
        function setForce(value: bool): void { root.forceTopbarInScreen = value; }
        function toggleForce(): void { root.forceTopbarInScreen = !root.forceTopbarInScreen; }
        function status(): string {
            return "force=" + root.forceTopbarInScreen + " fullscreen=" + root.fullscreenActive
                + " hidden=" + root.barHidden;
        }
    }

    // ---------- niri processes ----------
    Process {
        command: ["niri", "msg", "--json", "event-stream"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                try { root.handleEvent(JSON.parse(line)); }
                catch (e) { console.error("Niri event parse error:", e, line); }
            }
        }
        onExited: console.warn("niri event-stream exited")
    }

    Process {
        id: outputsProc
        command: ["niri", "msg", "--json", "outputs"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.outputs = JSON.parse(text); root.recompute(); }
                catch (e) { console.error("Niri outputs parse error:", e); }
            }
        }
    }

    SystemClock {
        id: sysClock
        precision: SystemClock.Minutes
    }

    // ---------- the bar ----------
    PanelWindow {
        id: bar

        anchors { top: true; left: true; right: true }
        implicitHeight: root.barHeight
        // No reserved space while auto-hiding; reserve it again when the bar is "pinned"
        exclusiveZone: root.fullscreenActive && !root.forceTopbarInScreen ? 0 : root.barHeight
        color: "transparent"

        // Above fullscreen windows while they are active, normal layer otherwise
        WlrLayershell.layer: root.fullscreenActive ? WlrLayer.Overlay : WlrLayer.Top
        WlrLayershell.namespace: "topbar"

        // Unmap only once the slide-up has finished
        visible: !(root.barHidden && content.y <= -root.barHeight)

        Rectangle {
            id: content
            width: parent.width
            height: root.barHeight
            color: "#202020"

            y: root.barHidden ? -root.barHeight : 0
            Behavior on y {
                NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
            }

            HoverHandler {
                onHoveredChanged: root.onBarHover(hovered)
            }

            // LEFT: icon + title
            Row {
                anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 8

                Image {
                    id: appIcon
                    width: 16; height: 16
                    sourceSize.width: 16; sourceSize.height: 16
                    source: root.focusedAppId !== "" ? Quickshell.iconPath(root.focusedAppId, true) : ""
                    visible: source !== ""
                }
                Text {
                    visible: !appIcon.visible
                    text: "▣"
                    color: "#bdbdbd"
                    font.pixelSize: 13
                }
                Text {
                    text: root.focusedTitle
                    color: "#cccccc"
                    font.pixelSize: 13
                    elide: Text.ElideRight
                    width: 250
                }
            }

            // CENTER: workspaces
            Row {
                anchors.centerIn: parent
                spacing: 8

                Repeater {
                    model: root.workspaces

                    Rectangle {
                        required property var modelData
                        width: 22; height: 20; radius: 3
                        color: modelData.is_focused ? "#d0d0d0"
                             : modelData.is_active ? "#555555" : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: modelData.name ?? modelData.idx
                            color: modelData.is_focused ? "#202020"
                                 : modelData.is_active ? "#eeeeee" : "#888888"
                            font.pixelSize: 12
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Quickshell.execDetached([
                                "niri", "msg", "action", "focus-workspace",
                                String(modelData.name ?? modelData.idx)
                            ])
                        }
                    }
                }
            }

            // RIGHT: clock
            Text {
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                color: "#cccccc"
                font.pixelSize: 13
                text: Qt.formatDateTime(sysClock.date, "HH:mm")
            }
        }
    }

    // ---------- thin hover strip, exists only while the bar is hidden ----------
    PanelWindow {
        anchors { top: true; left: true; right: true }
        implicitHeight: root.triggerHeight
        exclusiveZone: 0
        color: "transparent"
        visible: root.barHidden

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "topbar-trigger"

        HoverHandler {
            onHoveredChanged: if (hovered) root.reveal()
        }
    }
}
