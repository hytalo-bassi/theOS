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
        function layout(): string {
            const content = contentLoader.item ? contentLoader.item.layoutReport() : "content=false";
            return "window=" + launcherWindow.width + "x" + launcherWindow.height
                + " card=" + Math.round(card.width) + "x" + Math.round(card.height)
                + " x=" + Math.round(card.x) + " y=" + Math.round(card.y)
                + " cardBottom=" + Math.round(card.y + card.height)
                + " configuredRows=" + Config.configuredRows
                + " autoHeight=" + Config.autoHeight
                + " cellHeight=" + Config.effectiveCellHeight
                + " radius=" + card.radius
                + " border=" + card.border.width + ":" + card.border.color
                + " bg=" + backdrop.color
                + " opacity=" + backdrop.opacity
                + " blur=" + blurLoader.active
                + " padding=" + Config.panelPadding
                + " " + content;
        }
        function search(): string {
            return contentLoader.item ? contentLoader.item.searchReport() : "content=false";
        }
        function grid(): string {
            return contentLoader.item ? contentLoader.item.gridReport() : "content=false";
        }
        function pageState(): string {
            return contentLoader.item ? contentLoader.item.pageReport() : "content=false";
        }
        function bottom(): string {
            return contentLoader.item ? contentLoader.item.bottomReport() : "content=false";
        }
        function power(): string {
            return contentLoader.item ? contentLoader.item.powerReport() : "content=false";
        }
        function probe(): string {
            return "core=" + Stats.coreInstances
                + " content=" + Stats.contentInstances
                + " windows=" + Stats.windowInstances
                + " windowVisible=" + launcherWindow.visible;
        }
        function key(value: string): string { return Controller.handleKey(value); }
        function wheel(deltaX: real, deltaY: real, horizontal: bool): string {
            return Controller.wheel(deltaX, deltaY, horizontal);
        }
        function blur(): string {
            contentLoader.item?.blurInput();
            return "blurred";
        }
        function query(value: string): string { return Controller.setQuery(value); }
        function view(name: string): string { return Controller.setView(name); }
        function select(index: int): string { return "selected=" + Controller.select(index); }
        // Verification-only source-aware entry point: hover and keyboard use
        // the same Controller.select() writer in production. The IPC variant
        // lets a private bus assert pointer state without pointer injection.
        function hover(index: int): string {
            return "selected=" + Controller.select(index, "pointer");
        }
        function activate(): string { return Controller.launchSelected(); }
        function pagePrev(): string { return "selected=" + Controller.movePage(-1); }
        function pageNext(): string { return "selected=" + Controller.movePage(1); }
        function setDryRun(value: bool): string {
            Controller.dryRun = value;
            return "dryRun=" + value;
        }
        function setAnimationDuration(value: int): string {
            // Verification-only override: it widens the sampling window for
            // one-shot animations without changing the production default.
            Config.animationDurationOverride = Math.max(0, Math.min(2000, value));
            return "animationDuration=" + Config.animationDuration;
        }
        function freezeCatalogWatch(): string {
            // Verification-only: suppresses unrelated DesktopEntries scan bursts
            // while a criterion compares lifecycle counters across a config reload.
            Controller.catalogWatchFrozen = true;
            return "catalogWatch=frozen";
        }
        function unfreezeCatalogWatch(): string {
            Controller.catalogWatchFrozen = false;
            return "catalogWatch=live";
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
        function animation(): string {
            const results = contentLoader.item
                ? contentLoader.item.animationReport() : "resultsActive=false";
            return "duration=" + Config.animationDuration
                + " visible=" + Controller.visible
                + " exitActive=" + Controller.transitionActive
                + " cardOpacity=" + Number(Controller.cardOpacity).toFixed(2)
                + " windowVisible=" + launcherWindow.visible
                + " " + results;
        }
    }

    // ---------- the single persistent window ----------
    PanelWindow {
        id: launcherWindow

        // Full-screen transparent surface. The popup card is centred inside
        // it and is the only input region, so the rest of the desktop stays
        // interactive. Keeping one surface avoids window recreation when the
        // configured panel size or position changes.
        anchors { top: true; left: true; right: true; bottom: true }
        color: "transparent"
        exclusiveZone: 0
        visible: Controller.rendered
        mask: Region {
            item: card
            radius: Config.cornerRadius
        }

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "launcher"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        WlrLayershell.focusable: true

        Component.onCompleted: Stats.windowInstances += 1
        onVisibleChanged: if (visible) Controller.noteWindowVisible(Date.now())

        Rectangle {
            id: card
            width: Math.min(Config.panelWidth, parent.width - 2 * Config.panelPadding)
            height: Math.min(Config.panelHeight,
                parent.height - Config.panelTopMargin - Config.panelPadding)
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: Math.min(Config.panelTopMargin,
                Math.max(0, parent.height - height - Config.panelPadding))
            color: "transparent"
            opacity: Controller.cardOpacity
            radius: Config.cornerRadius
            border.width: Config.borderWidth
            border.color: Config.borderColor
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
                        blur: Config.blurStrength
                        blurMax: Config.blurMax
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
