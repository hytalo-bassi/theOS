pragma Singleton
import QtQuick
import Quickshell

// Launcher state and command handling.
//
// All control paths (IPC, keys, and clicks) call the same functions. The core
// is created once with the shell and never destroyed; hiding only unmaps the
// window and stops interaction timers.
Singleton {
    id: root

    signal focusRequested()

    property bool visible: false
    property bool contentLoaded: false
    property bool dryRun: false
    property string view: "all"
    property string query: ""
    property int selected: 0
    // Views are sticky once opened: each secondary component is instantiated
    // once and then kept resident, so later switches only change visibility.
    property var accessedViews: ({ all: true, favorites: false, recent: false, power: false })

    readonly property int selectionCount: Catalog.results.length
    readonly property bool timersActive: searchTimer.running || focusTimer.running

    function resetStats() {
        // Resident instance counters are deliberately preserved; they must stay
        // at one for the whole lifetime of the shell process.
        Stats.catalogInitializations = 0;
        Stats.catalogScans = 0;
        Stats.searchRuns = 0;
        Stats.delegateCreations = 0;
        Stats.iconLoads = 0;
        Stats.iconFailures = 0;
        Stats.activations = 0;
        Stats.launches = 0;
        Stats.lastActivationMs = 0;
        Stats.lastLaunch = "";
        const views = {};
        for (const name of ["all", "favorites", "recent", "power"])
            views[name] = 0;
        Stats.secondaryViews = views;
        root.accessedViews = { all: true, favorites: false, recent: false, power: false };
    }

    // Stage 4: release transient state without destroying the resident core or
    // its single window. Triggered explicitly by `cleanup`, never by a timer.
    function cleanup() {
        if (!root.visible) {
            root.query = "";
            root.selected = 0;
            Catalog.setView("all", "");
            const views = {};
            for (const name of Object.keys(root.accessedViews))
                views[name] = name === "all";
            root.accessedViews = views;
            return "cleaned";
        }
        return "skipped-visible";
    }

    function show() {
        if (root.visible)
            return "already-visible";
        // Record the start before the window.visible binding is evaluated;
        // bindings run before the property's change handler.
        root.activationStarted = Date.now();
        root.visible = true;
        Stats.activations += 1;
        if (!root.contentLoaded)
            root.contentLoaded = true;
        else
            focusTimer.restart();
        return "shown";
    }

    function hide() {
        if (!root.visible)
            return "already-hidden";
        root.visible = false;
        searchTimer.stop();
        root.selected = 0;
        return "hidden";
    }

    function toggle() { return root.visible ? root.hide() : root.show(); }
    function isVisible() { return root.visible; }

    function status() {
        return "visible=" + root.visible
            + " view=" + root.view
            + " query=" + (root.query || "-")
            + " selected=" + root.selected
            + " results=" + root.selectionCount
            + " content=" + root.contentLoaded
            + " config=" + Config.source + "/" + Config.status;
    }

    function noteWindowVisible(timestamp) {
        // The window's visible property can change before the Controller's own
        // property change handler runs, so key off the recorded start instead.
        if (root.activationStarted > 0)
            Stats.lastActivationMs = Math.max(0, timestamp - root.activationStarted);
    }

    function setView(name) {
        const views = Config.views;
        const next = views.indexOf(name) !== -1 ? name : views[0] || "all";
        if (next === root.view)
            return next;
        root.view = next;
        root.selected = 0;
        if (!root.accessedViews[next]) {
            const accessed = Object.assign({}, root.accessedViews);
            accessed[next] = true;
            root.accessedViews = accessed;
        }
        Catalog.setView(next, root.query);
        // View instances count themselves in Component.onCompleted, so an
        // opened view increments exactly once no matter how often it is shown.
        return next;
    }

    function cycleView() {
        const views = Config.views;
        const index = views.indexOf(root.view);
        return root.setView(views[(index + 1) % views.length]);
    }

    function setQuery(value) {
        if (!root.visible)
            return "ignored";
        root.query = String(value || "").slice(0, 128);
        root.selected = 0;
        searchTimer.restart();
        return "accepted";
    }

    function select(index) {
        const count = root.selectionCount;
        if (count === 0) {
            root.selected = 0;
            return 0;
        }
        root.selected = ((index % count) + count) % count;
        return root.selected;
    }

    function move(delta) { return root.select(root.selected + delta); }

    function launchSelected() {
        if (!root.visible || root.selectionCount === 0)
            return "no-selection";
        const entry = Catalog.results[root.selected];
        if (!entry || !entry.command || entry.command.length === 0)
            return "no-command";
        const command = Array.from(entry.command).join(" ");
        Stats.lastLaunch = command;
        Stats.launches += 1;
        Catalog.noteLaunch(entry.id);
        if (!root.dryRun)
            Quickshell.execDetached({
                command: entry.command,
                workingDirectory: entry.workingDirectory
            });
        root.hide();
        return root.dryRun ? "dry-run:" + command : "launched:" + command;
    }

    // Translate a Qt key code to the same names accepted by handleKey(), so a
    // real keypress and an IPC-injected key cannot diverge.
    function keyFromQt(code: int): string {
        switch (code) {
        case Qt.Key_Escape: return "Escape";
        case Qt.Key_Down: return "Down";
        case Qt.Key_Up: return "Up";
        case Qt.Key_Right: return "Right";
        case Qt.Key_Left: return "Left";
        case Qt.Key_Return:
        case Qt.Key_Enter: return "Return";
        case Qt.Key_Tab: return "Tab";
        case Qt.Key_Home: return "Home";
        case Qt.Key_End: return "End";
        case Qt.Key_PageDown: return "PageDown";
        case Qt.Key_PageUp: return "PageUp";
        default: return "";
        }
    }

    // One keyboard path for real key events and `qs ipc call launcher key`.
    function handleKey(key) {
        if (!root.visible)
            return "not-visible";
        switch (String(key)) {
        case "Escape":
            root.hide();
            return "hidden";
        case "Down":
        case "Right":
            return "selected=" + root.move(1);
        case "Up":
        case "Left":
            return "selected=" + root.move(-1);
        case "PageDown":
            return "selected=" + root.move(Config.columns * 2);
        case "PageUp":
            return "selected=" + root.move(-Config.columns * 2);
        case "Return":
            return root.launchSelected();
        case "Tab":
            return "view=" + root.cycleView();
        case "Home":
            return "selected=" + root.select(0);
        case "End":
            return "selected=" + root.select(root.selectionCount - 1);
        default:
            return "unhandled:" + key;
        }
    }

    // Date.now() exceeds 32-bit int; real avoids modulo overflow.
    property real activationStarted: 0

    Timer {
        id: searchTimer
        interval: 60
        repeat: false
        onTriggered: Catalog.setView(root.view, root.query)
    }

    Timer {
        id: focusTimer
        interval: 0
        repeat: false
        onTriggered: root.focusRequested()
    }

    onVisibleChanged: {
        if (root.visible) {
            if (!root.activationStarted)
                root.activationStarted = Date.now();
        } else {
            root.activationStarted = 0;
        }
    }
}
