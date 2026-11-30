pragma Singleton
import QtQuick
import QtQml
import Quickshell

// Application metadata index.
//
// DesktopEntries owns discovery and scans XDG application directories on a
// worker thread. This singleton deliberately touches it only after the first
// activation, so a hidden launcher performs no scanning. Icon names are read
// from metadata here; actual decoding happens in visible delegates only.
Singleton {
    id: root

    property bool initialized: false
    property var entries: []
    property var results: []
    property string view: "all"
    property string query: ""

    // A ListModel gives delegates stable roles. The raw results array remains
    // for diagnostics and filtering; the model is only what the view renders.
    readonly property alias resultModel: resultModel
    ListModel { id: resultModel }

    function initialize() {
        if (root.initialized)
            return;
        root.initialized = true;
        Stats.catalogInitializations += 1;
        refresh();
    }

    function refresh() {
        if (!root.initialized)
            return;
        // DesktopEntries may still be scanning. Its model replaces values and
        // emits applicationsChanged, which reloads this array through watcher.
        root.entries = DesktopEntries.applications.values.slice();
        Stats.catalogScans += 1;
        refreshResults();
    }

    function matches(entry, needle) {
        if (!needle)
            return true;
        const haystack = [entry.name, entry.genericName, entry.comment, entry.id]
            .concat(entry.keywords || []).join(" ").toLowerCase();
        return haystack.indexOf(needle) !== -1;
    }

    function order(left, right) {
        return String(left.name || left.id).localeCompare(String(right.name || right.id));
    }

    function refreshResults() {
        if (!root.initialized)
            return;
        Stats.searchRuns += 1;
        const needle = root.query.trim().toLowerCase();
        const limit = Config.maxResults;
        let source = root.entries;

        if (root.view === "favorites") {
            const ids = persisted.favorites || [];
            source = source.filter(entry => ids.indexOf(entry.id) !== -1);
        } else if (root.view === "recent") {
            const ids = persisted.recent || [];
            source = source.filter(entry => ids.indexOf(entry.id) !== -1);
        }

        const filtered = source.filter(entry => matches(entry, needle))
            .sort(order).slice(0, limit);
        Controller.catalogChangeActive = true;
        root.results = filtered;
        resultModel.clear();
        for (const entry of filtered)
            resultModel.append({ entry: entry, name: entry.name || entry.id, icon: entry.icon || "" });
        // Keep the shared selection valid after filtering, view changes, and
        // catalog rescans. Controller restores its anchored id when possible.
        Controller.clampSelection();
        Controller.catalogChangeActive = false;
    }

    function setView(nextView, nextQuery) {
        root.view = nextView;
        root.query = nextQuery;
        refreshResults();
    }

    function toggleFavorite(id) {
        const current = (persisted.favorites || []).slice();
        const index = current.indexOf(id);
        if (index === -1)
            current.push(id);
        else
            current.splice(index, 1);
        persisted.favorites = current;
        if (root.view === "favorites")
            refreshResults();
    }

    function noteLaunch(id) {
        const recent = (persisted.recent || []).filter(value => value !== id);
        recent.unshift(id);
        persisted.recent = recent.slice(0, 16);
        if (root.view === "recent")
            refreshResults();
    }

    PersistentProperties {
        id: persisted
        reloadableId: "launcher-catalog-state"

        property var favorites: []
        property var recent: []
    }

    // The target binding is short-circuited until first activation, so the
    // DesktopEntries singleton (and its filesystem scan) is not touched while
    // the launcher is resident but hidden.
    Connections {
        target: root.initialized && !Controller.catalogWatchFrozen ? DesktopEntries : null
        function onApplicationsChanged() { root.refresh(); }
    }
}
