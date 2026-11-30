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
    signal searchBlurRequested()

    property bool visible: false
    // `rendered` keeps the single window mapped for one bounded exit fade while
    // `visible` changes immediately, so IPC state stays deterministic.
    property bool rendered: false
    property real cardOpacity: 1
    property bool transitionActive: false
    property bool contentLoaded: false
    property bool dryRun: false
    // Verification-only: suspends the DesktopEntries watcher so a config reload
    // comparison is not disturbed by unrelated filesystem scan bursts. It never
    // changes catalog contents or launcher state and is restored after the check.
    property bool catalogWatchFrozen: false
    property string view: "all"
    property string query: ""
    property bool searchFocused: false
    property int selected: 0
    // Selection source keeps the pointer and keyboard states visually distinct
    // without adding another path into the shared selection state.
    property string selectionSource: "keyboard"
    // Views are sticky once opened: each secondary component is instantiated
    // once and then kept resident, so later switches only change visibility.
    property var accessedViews: ({ all: true, favorites: false, recent: false, power: false })

    readonly property int selectionCount: Catalog.results.length
    readonly property bool timersActive: searchTimer.running || focusTimer.running
        || exitAnimation.running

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
        root.selectionSource = "keyboard";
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
        // A show during an exit fade cancels it. The card is restored to full
        // opacity immediately, so activation never waits on an animation.
        exitAnimation.stop();
        root.transitionActive = false;
        root.cardOpacity = 1;
        root.rendered = true;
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
        if (root.rendered && Config.animationDuration > 0) {
            root.cardOpacity = 1;
            root.transitionActive = true;
            exitAnimation.restart();
        } else {
            exitAnimation.stop();
            root.transitionActive = false;
            root.cardOpacity = 1;
            root.rendered = false;
        }
        return "hidden";
    }

    function toggle() { return root.visible ? root.hide() : root.show(); }
    function isVisible() { return root.visible; }

    function status() {
        return "visible=" + root.visible
            + " rendered=" + root.rendered
            + " transition=" + root.transitionActive
            + " view=" + root.view
            + " query=" + (root.query || "-")
            + " searchFocused=" + root.searchFocused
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

    function select(index, source) {
        const count = root.selectionCount;
        root.selectionSource = source === "pointer" ? "pointer" : "keyboard";
        if (count === 0) {
            root.selected = 0;
            return 0;
        }
        root.selected = ((index % count) + count) % count;
        return root.selected;
    }

    function move(delta) { return root.select(root.selected + delta); }

    // Horizontal arrows stay inside the current row. They clamp at the row
    // edge instead of wrapping into an unrelated row.
    function moveHorizontal(delta: int): int {
        const count = root.selectionCount;
        if (count === 0)
            return 0;
        const columns = Math.max(1, Config.effectiveColumns);
        const row = Math.floor(root.selected / columns);
        const column = root.selected % columns;
        const nextColumn = column + delta;
        if (nextColumn < 0 || nextColumn >= columns)
            return root.selected;
        const next = Math.min(count - 1, row * columns + nextColumn);
        return root.select(next);
    }

    // Vertical arrows move one full row. The bounded grid pages by full
    // viewport, so crossing the boundary starts with the first unseen entry.
    function moveVertical(delta: int): int {
        const count = root.selectionCount;
        if (count === 0)
            return 0;
        const columns = Math.max(1, Config.effectiveColumns);
        const next = root.selected + delta * columns;
        if (next < 0 || next >= count)
            return root.selected;
        return root.select(next);
    }

    function escapeSearch(): string {
        if (root.query !== "")
            root.setQuery("");
        root.searchFocused = false;
        root.searchBlurRequested();
        return "search-escaped";
    }

    // Mouse and trackpad wheel events use the same selection state as keys.
    // Vertical deltas move rows; Shift or a horizontal delta moves columns.
    function wheel(deltaX: real, deltaY: real, horizontal: bool): string {
        if (!root.visible)
            return "not-visible";
        const dx = Number.isFinite(deltaX) ? deltaX : 0;
        const dy = Number.isFinite(deltaY) ? deltaY : 0;
        const useHorizontal = horizontal || Math.abs(dx) > Math.abs(dy);
        if (useHorizontal) {
            const axis = Math.abs(dx) > 0 ? dx : dy;
            if (axis === 0)
                return "selected=" + root.selected;
            return "selected=" + root.moveHorizontal(axis > 0 ? 1 : -1);
        }
        if (dy === 0)
            return "selected=" + root.selected;
        return "selected=" + root.moveVertical(dy > 0 ? 1 : -1);
    }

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
            if (root.searchFocused && root.query !== "")
                return root.escapeSearch();
            root.hide();
            return "hidden";
        case "Down":
            return "selected=" + root.moveVertical(1);
        case "Up":
            return "selected=" + root.moveVertical(-1);
        case "Right":
            return "selected=" + root.moveHorizontal(1);
        case "Left":
            return "selected=" + root.moveHorizontal(-1);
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

    // One-shot popup exit. The window stays mapped only until this finishes;
    // no repeating animation or idle timer is introduced.
    NumberAnimation {
        id: exitAnimation
        target: root
        property: "cardOpacity"
        from: 1
        to: 0
        duration: Config.animationDuration
        easing.type: Easing.OutQuad
        onFinished: {
            root.rendered = false;
            root.transitionActive = false;
            root.cardOpacity = 1;
        }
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
