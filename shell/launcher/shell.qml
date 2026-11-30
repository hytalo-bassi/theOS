import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick.Effects
import qs.services
import qs.components

// Resident launcher shell.
//
// This configuration is loaded once at Quickshell startup. Its core, IPC
// handler, and single PanelWindow object stay alive for the whole session;
// activation only changes window visibility. Content, catalog, and secondary
// views are created lazily after the first activation.
ShellRoot {
    id: root

    Component.onCompleted: {
        Stats.coreInstances += 1;
        console.log("LAUNCHER_CORE_READY");
    }

    // ---------- control: qs ipc call launcher <function> ----------
    IpcHandler {
        target: "launcher"

        function show(): string { return Controller.show(); }
        function hide(): string { return Controller.hide(); }
        function toggle(): string { return Controller.toggle(); }
        function visible(): bool { return Controller.visible; }
        function status(): string { return Controller.status(); }
        function stats(): string { return Stats.report(); }
        function config(): string { return Config.report(); }
        function probe(): string {
            return "core=" + Stats.coreInstances
                + " content=" + Stats.contentInstances
                + " windows=" + Stats.windowInstances
                + " windowVisible=" + launcherWindow.visible;
        }
        function key(value: string): string { return Controller.handleKey(value); }
        function query(value: string): string { return Controller.setQuery(value); }
        function view(name: string): string { return Controller.setView(name); }
        function select(index: int): string { return "selected=" + Controller.select(index); }
        function activate(): string { return Controller.launchSelected(); }
        function setDryRun(value: bool): string {
            Controller.dryRun = value;
            return "dryRun=" + value;
        }
        function resetStats(): string { Controller.resetStats(); return "reset"; }
        function cleanup(): string { return Controller.cleanup(); }
        function catalog(): string {
            return "initialized=" + Catalog.initialized
                + " entries=" + Catalog.entries.length
                + " results=" + Catalog.results.length;
        }
        function viewInstances(): string { return Stats.report(); }
        function timers(): string {
            return "active=" + (Controller.timersActive || focusDelivery.running);
        }
    }

    // ---------- the single persistent window ----------
    PanelWindow {
        id: launcherWindow

        // Full-width transparent surface; the visible card is centred inside
        // it. This avoids window recreation or geometry-dependent anchoring.
        anchors { top: true; left: true; right: true }
        implicitHeight: 520
        color: "transparent"
        exclusiveZone: 0
        visible: Controller.visible

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "launcher"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        WlrLayershell.focusable: true

        Component.onCompleted: Stats.windowInstances += 1
        onVisibleChanged: if (visible) Controller.noteWindowVisible(Date.now())

        Rectangle {
            id: card
            width: Math.min(720, parent.width - 48)
            height: 460
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 28
            radius: Config.cornerRadius
            clip: true

            Rectangle {
                id: backdrop
                anchors.fill: parent
                radius: parent.radius
                color: Config.backgroundColor
                opacity: Config.backgroundOpacity
            }

            // Optional GPU blur, never instantiated on the default fast path.
            Loader {
                id: blurLoader
                anchors.fill: backdrop
                active: Config.blurEnabled
                sourceComponent: Component {
                    MultiEffect {
                        anchors.fill: parent
                        source: backdrop
                        blurEnabled: true
                        blur: 0.35
                        blurMax: 12
                        autoPaddingEnabled: false
                    }
                }
            }

            // Stage 1/2: content is created on first activation, then retained.
            Loader {
                id: contentLoader
                anchors.fill: parent
                active: Controller.contentLoaded
                sourceComponent: Component { LauncherView {} }
            }
        }
    }

    // The focus signal is delivered after the first activation has created the
    // content; SearchField consumes it to focus the query input.
    Connections {
        target: Controller
        function onFocusRequested() {
            // A zero-delay timer lets the loader finish before focusing.
            focusDelivery.restart();
        }
    }

    Timer {
        id: focusDelivery
        interval: 0
        repeat: false
        onTriggered: contentLoader.item?.focusInput()
    }
}
