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
    // Page feedback is horizontal-only. Vertical selection changes never emit
    // it, and the grid ignores it while hidden.
    signal pageNavigated(int direction)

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
    // Set only around a results replacement/clamp so a derived page move does
    // not trigger the visual slide; normal navigation always animates.
    property bool catalogChangeActive: false
    property string view: "all"
    property string query: ""
    property bool searchFocused: false
    // The single authoritative selection: a global index into Catalog.results.
    // Pointer and keyboard paths both write this property; there is no second
    // selected index.
    property int selected: 0
    // Selection source keeps the pointer and keyboard states visually distinct
    // without adding another path into the shared selection state.
    property string selectionSource: "keyboard"
    // The anchor id is retained across filtering and catalog changes. A result
    // that disappears is clamped to a valid neighbour, and the anchor lets the
    // original selection return when the result is present again.
    property string selectionAnchorId: ""
    property string selectedId: ""
    // The grid reports its measured bounded capacity. Page state is derived
    // from this and the authoritative index; it is never a second cursor.
    property int gridCapacity: 0
    readonly property int pageCapacity: gridCapacity > 0
        ? Math.max(1, gridCapacity)
        : Math.max(1, Config.configuredRows * Config.effectiveColumns)
    readonly property int pageCount: selectionCount > 0
        ? Math.max(1, Math.ceil(selectionCount / pageCapacity)) : 1
    readonly property int pageIndex: selectionCount === 0 ? 0
        : Math.min(pageCount - 1, Math.floor(selected / pageCapacity))
    readonly property int pageStart: pageIndex * pageCapacity
    property int lastPageIndex: 0
    // Views are sticky once opened: each secondary component is instantiated
    // once and then kept resident, so later switches only change visibility.
    property var accessedViews: ({ all: true, favorites: false, recent: false, power: false })

    readonly property int selectionCount: Catalog.results.length
    readonly property bool timersActive: searchTimer.running || focusTimer.running
        || exitAnimation.running

    function resultIdAt(index: int): string {
        const entry = Catalog.results[index];
        return entry ? String(entry.id || "") : "";
    }

    // Central selection writer. `updateAnchor` is false for automatic clamping
    // so a temporary filtered-out result does not replace the user's anchor.
    function assignSelection(index: int, source, updateAnchor: bool): int {
        const count = root.selectionCount;
        root.selectionSource = source === "pointer" ? "pointer"
            : (source === undefined || source === null ? root.selectionSource : "keyboard");
        if (count === 0) {
            root.selected = 0;
            root.selectedId = "";
            if (updateAnchor || root.selectionAnchorId === "")
                root.selectionAnchorId = "";
            return 0;
        }
        root.selected = Math.max(0, Math.min(count - 1, index));
        root.selectedId = root.resultIdAt(root.selected);
        if (updateAnchor || root.selectionAnchorId === "")
            root.selectionAnchorId = root.selectedId;
        return root.selected;
    }

    function select(index, source) {
        return root.assignSelection(Number(index) || 0, source, true);
    }

    function clampSelection(): int {
        const count = root.selectionCount;
        if (count === 0)
            return root.assignSelection(0, root.selectionSource, false);
        if (root.selectionAnchorId !== "") {
            for (let i = 0; i < count; i++) {
                if (root.resultIdAt(i) === root.selectionAnchorId)
                    return root.assignSelection(i, root.selectionSource, false);
            }
        }
        return root.assignSelection(root.selected, root.selectionSource, false);
    }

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
        root.selectionAnchorId = root.resultIdAt(root.selected);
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
            Catalog.setView("all", "");
            root.assignSelection(0, "keyboard", true);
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
        root.assignSelection(0, "keyboard", true);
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
            + " selectedId=" + (root.selectedId || "-")
            + " page=" + root.pageIndex
            + " pageCount=" + root.pageCount
            + " pageStart=" + root.pageStart
            + " capacity=" + root.pageCapacity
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
        if (!root.accessedViews[next]) {
            const accessed = Object.assign({}, root.accessedViews);
            accessed[next] = true;
            root.accessedViews = accessed;
        }
        Catalog.setView(next, root.query);
        // A view switch is an explicit selection reset, so it becomes the new
        // anchor for the destination view.
        root.assignSelection(0, "keyboard", true);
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
        // Do not overwrite the selection here: the filtered result callback
        // clamps it, and clearing the query restores the anchored id.
        searchTimer.restart();
        return "accepted";
    }

    function move(delta) { return root.select(root.selected + delta); }

    // Left/Right follow row-major order. A row end continues on the next row;
    // the final cell of a page continues on the first cell of the next page.
    // Left on the first cell returns to the previous page's last real result.
    function moveHorizontal(delta: int): int {
        const count = root.selectionCount;
        if (count === 0)
            return 0;
        const step = delta > 0 ? 1 : -1;
        const capacity = root.pageCapacity;
        const start = root.pageStart;
        const pageCells = Math.min(capacity, count - start);
        const position = root.selected - start;
        const nextPosition = position + step;
        if (nextPosition >= 0 && nextPosition < pageCells)
            return root.assignSelection(start + nextPosition, "keyboard", true);
        if (step > 0 && start + capacity < count)
            return root.assignSelection(start + capacity, "keyboard", true);
        if (step < 0 && start > 0)
            return root.assignSelection(start - 1, "keyboard", true);
        return root.selected;
    }

    // Up/Down are page-local. They move one configured row only when that cell
    // exists on the current page; no vertical input changes pages or wraps.
    function moveVertical(delta: int): int {
        const count = root.selectionCount;
        if (count === 0)
            return 0;
        const columns = Math.max(1, Config.effectiveColumns);
        const start = root.pageStart;
        const pageCells = Math.min(root.pageCapacity, count - start);
        const position = root.selected - start;
        const nextPosition = position + (delta > 0 ? columns : -columns);
        if (nextPosition >= 0 && nextPosition < pageCells)
            return root.assignSelection(start + nextPosition, "keyboard", true);
        return root.selected;
    }

    // Explicit page movement is horizontal-only and shares the same selection
    // writer as arrows and pointer navigation.
    function movePage(delta: int): int {
        const count = root.selectionCount;
        if (count === 0)
            return 0;
        const step = delta > 0 ? 1 : -1;
        const nextPage = Math.max(0, Math.min(root.pageCount - 1,
            root.pageIndex + step));
        if (nextPage === root.pageIndex)
            return root.selected;
        // Forward paging lands on the first real cell of the next page;
        // backward paging lands on its last real cell, matching Right/Left
        // wrapping at a page boundary.
        const target = step > 0
            ? Math.min(count - 1, nextPage * root.pageCapacity)
            : Math.min(count - 1, (nextPage + 1) * root.pageCapacity - 1);
        return root.assignSelection(target, "keyboard", true);
    }

    function escapeSearch(): string {
        if (root.query !== "")
            root.setQuery("");
        root.searchFocused = false;
        root.searchBlurRequested();
        return "search-escaped";
    }

    // Mouse and trackpad wheel events use the same selection state as keys.
    // Vertical deltas move rows inside the page; Shift or a horizontal delta
    // moves in row-major order and may cross a page boundary.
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
            return "selected=" + root.movePage(1);
        case "PageUp":
            return "selected=" + root.movePage(-1);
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

    onPageIndexChanged: {
        const next = root.pageIndex;
        if (next === root.lastPageIndex)
            return;
        const direction = next > root.lastPageIndex ? 1 : -1;
        root.lastPageIndex = next;
        root.pageNavigated(direction);
    }

    onGridCapacityChanged: root.clampSelection()
}