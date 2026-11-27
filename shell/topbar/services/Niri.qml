pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property var workspaces: []
    property var windows: ({})
    property var outputs: ({})
    property int focusedWindowId: -1
    property string focusedTitle: "Desktop"
    property string focusedAppId: ""

    property bool fullscreenActive: false
    property int widthTolerance: 0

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

    function focusWorkspace(ref) {
        Quickshell.execDetached(["niri", "msg", "action", "focus-workspace", String(ref)]);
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
            return;
        }
        recompute();
    }

    Process {
        running: true
        command: ["niri", "msg", "--json", "event-stream"]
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
        running: true
        command: ["niri", "msg", "--json", "outputs"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.outputs = JSON.parse(text); root.recompute(); }
                catch (e) { console.error("Niri outputs parse error:", e); }
            }
        }
    }
}
