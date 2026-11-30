pragma Singleton
import QtQuick
import Quickshell

// Lightweight runtime counters used by diagnostics and criterion verification.
// No timer and no periodic work: values only change in response to real events.
Singleton {
    id: root

    property int coreInstances: 0
    property int contentInstances: 0
    property int windowInstances: 0
    property int catalogInitializations: 0
    property int catalogScans: 0
    property int searchRuns: 0
    property int delegateCreations: 0
    property int iconLoads: 0
    property int iconFailures: 0
    // `resetStats()` clears counters but not this cache of decoded sources.
    // An asynchronous Image can report Ready again after a reset without a new
    // decode, so counting only first-seen sources keeps the icon counters a
    // truthful measure of cache growth rather than of status-change timing.
    property var decodedIcons: ({})
    property int activations: 0
    property int launches: 0
    property var secondaryViews: ({ all: 0, favorites: 0, recent: 0, power: 0 })

    property real lastActivationMs: 0
    property string lastLaunch: ""

    function noteIcon(source, failed) {
        const key = String(source || "");
        if (root.decodedIcons[key])
            return;
        const seen = Object.assign({}, root.decodedIcons);
        seen[key] = true;
        root.decodedIcons = seen;
        if (failed)
            root.iconFailures += 1;
        else
            root.iconLoads += 1;
    }

    function noteView(name) {
        const next = Object.assign({}, root.secondaryViews);
        next[name] = (next[name] || 0) + 1;
        root.secondaryViews = next;
    }

    function report() {
        return "core=" + root.coreInstances
            + " content=" + root.contentInstances
            + " windows=" + root.windowInstances
            + " catalogInit=" + root.catalogInitializations
            + " catalogScans=" + root.catalogScans
            + " searches=" + root.searchRuns
            + " delegates=" + root.delegateCreations
            + " icons=" + root.iconLoads
            + " iconFailures=" + root.iconFailures
            + " activations=" + root.activations
            + " launches=" + root.launches
            + " views=" + Object.keys(root.secondaryViews)
                .map(key => key + ":" + root.secondaryViews[key]).join(",")
            + " lastActivationMs=" + root.lastActivationMs.toFixed(2)
            + " lastLaunch=" + root.lastLaunch;
    }
}
