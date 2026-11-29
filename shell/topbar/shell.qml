import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.services
import qs.components

ShellRoot {
    id: root

    // ---------- tunables ----------
    readonly property int barHeight: Config.barHeight
    property int triggerHeight: 3      // px at the top edge that reveal the bar
    property int hideDelayMs: 400      // grace time after the mouse leaves the bar

    // ---------- global control variable ----------
    // true => bar is always shown, never hides
    property bool forceTopbarInScreen: false

    // ---------- autohide state ----------
    property bool revealedByMouse: false
    readonly property bool barHidden:
        Niri.fullscreenActive && !forceTopbarInScreen && !revealedByMouse

    // forward the config value to the niri service
    Binding {
        target: Niri
        property: "widthTolerance"
        value: Config.widthTolerance
    }

    Connections {
        target: Niri
        function onFullscreenActiveChanged() {
            if (!Niri.fullscreenActive) {
                root.revealedByMouse = false;
                hideTimer.stop();
            }
        }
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
            return "force=" + root.forceTopbarInScreen + " fullscreen=" + Niri.fullscreenActive
                + " hidden=" + root.barHidden
                + " config=" + Config.source + "/" + Config.status;
        }
        function moduleStyle(name: string): string {
            return Config.moduleStyleReport(name);
        }
    }

    // ---------- the bar ----------
    PanelWindow {
        id: bar

        anchors { top: true; left: true; right: true }
        implicitHeight: root.barHeight
        // No reserved space while auto-hiding; reserve it again when the bar is "pinned"
        exclusiveZone: Niri.fullscreenActive && !root.forceTopbarInScreen ? 0 : root.barHeight
        color: "transparent"

        // Above fullscreen windows while they are active, normal layer otherwise
        WlrLayershell.layer: Niri.fullscreenActive ? WlrLayer.Overlay : WlrLayer.Top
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

            // LEFT
            Section {
                names: Config.left
                anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            }

            // CENTER
            Section {
                names: Config.center
                anchors.centerIn: parent
            }

            // RIGHT
            Section {
                names: Config.right
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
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
