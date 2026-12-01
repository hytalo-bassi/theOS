import QtQuick
import QtQml
import Quickshell.Io

// Canonical topbar configuration bridge.
//
// This component is instantiated only in sessiond mode. It never reads the
// local topbar config.yaml. The watch process is started first so its D-Bus
// match rule is installed before the initial snapshot; events that arrive
// before that snapshot are buffered and replayed in order.
Item {
    id: root

    property string canonicalNamespace: "config.quickshell_topbar"
    property var defaults: ({})
    property var configData: ({})
    property string status: "sessiond-initializing"
    property string detail: ""
    property string instanceId: ""
    property int revision: -1
    property int namespaceRevision: -1

    property bool watchRunning: true
    property bool watchStopping: false
    property bool watchReady: false
    property bool snapshotRunning: false
    property bool snapshotStopping: false
    property bool hasSnapshot: false
    property int snapshotGeneration: 0
    property int retryAttempts: 0
    property var pendingEvents: []
    property bool pendingOverflow: false

    // Bounds mirror the client synchronization limits documented for
    // SessionSync: 64 early events and three consecutive recovery attempts.
    readonly property int maxPendingEvents: 64
    readonly property int maxRetryAttempts: 3
    readonly property int retryDelayMs: 1000
    readonly property int transportTimeoutMs: 5000

    // Canonical snake_case keys mapped to nested local paths. A caller may
    // assign a different map to bridge another namespace (for example the
    // global config.ui tokens, whose keys are already flat).
    property var localPath: ({
        height: "bar.height",
        font: "bar.font",
        width_tolerance: "bar.width-tolerance",
        layout_left: "left",
        layout_center: "center",
        layout_right: "right",
        wifi_interval: "modules.wifi.interval",
        wifi_show_ssid: "modules.wifi.show-ssid",
        wifi_on_click: "modules.wifi.on-click",
        volume_step: "modules.volume.step",
        volume_max_volume: "modules.volume.max-volume",
        battery_low_threshold: "modules.battery.low-threshold",
        foreground: "style.foreground",
        accent: "style.accent",
        font_size: "style.font-size",
        tooltip_background: "style.tooltip-bg",
        tooltip_foreground: "style.tooltip-fg",
        tooltip_margin: "style.tooltip-margin",
        tooltip_edge_margin: "style.tooltip-edge-margin",
        tooltip_pad_x: "style.tooltip-pad-x",
        tooltip_pad_y: "style.tooltip-pad-y",
        tooltip_radius: "style.tooltip-radius",
        tooltip_slide: "style.tooltip-slide",
        hover_delay: "style.hover-delay",
        icons: "icons"
    })

    property var canonicalValues: ({})

    function clone(value) {
        if (value === null || typeof value !== "object")
            return value;
        if (Array.isArray(value))
            return value.map(clone);
        const out = {};
        for (const key of Object.keys(value))
            out[key] = clone(value[key]);
        return out;
    }

    function lastLine(text) {
        const lines = String(text || "").trim().split(/\r?\n/);
        return lines[lines.length - 1] || "";
    }

    function unwrap(variant) {
        if (variant === null || variant === undefined)
            return null;
        if (typeof variant !== "object")
            return variant;
        const keys = Object.keys(variant);
        if (keys.length === 2 && keys.includes("type") && keys.includes("data"))
            return unwrap(variant.data);
        if (Array.isArray(variant))
            return variant.map(unwrap);
        const out = {};
        for (const key of keys)
            out[key] = unwrap(variant[key]);
        return out;
    }

    function setLocalPath(target, path, value) {
        const parts = path.split(".");
        let cursor = target;
        for (let i = 0; i < parts.length - 1; i++) {
            const part = parts[i];
            if (cursor[part] === null || typeof cursor[part] !== "object")
                cursor[part] = {};
            cursor = cursor[part];
        }
        cursor[parts[parts.length - 1]] = value;
    }

    function isStringArray(value, maxItems) {
        return Array.isArray(value) && value.length <= maxItems
            && value.every(item => typeof item === "string" && item.length > 0);
    }

    function isValidValue(key, value) {
        switch (key) {
        case "height":
            return Number.isInteger(value) && value >= 1 && value <= 200;
        case "font":
            return typeof value === "string" && value.length > 0 && value.length <= 256;
        case "width_tolerance":
            return Number.isInteger(value) && value >= 0 && value <= 10000;
        case "layout_left":
        case "layout_center":
        case "layout_right":
            return isStringArray(value, 32);
        case "wifi_interval":
            return Number.isInteger(value) && value >= 1 && value <= 3600;
        case "wifi_show_ssid":
            return typeof value === "boolean";
        case "wifi_on_click":
            return isStringArray(value, 16);
        case "volume_step":
            return typeof value === "number" && Number.isFinite(value)
                && value >= 0.001 && value <= 1.0;
        case "volume_max_volume":
            return typeof value === "number" && Number.isFinite(value)
                && value >= 0.0 && value <= 10.0;
        case "battery_low_threshold":
            return Number.isInteger(value) && value >= 0 && value <= 100;
        case "accent":
        case "foreground":
            // Also used by the global config.ui bridge, where an empty string
            // means "unset" and must be accepted.
            return typeof value === "string" && value.length <= 64;
        case "muted":
        case "background":
        case "border":
            return typeof value === "string" && value.length <= 64;
        case "tooltip_background":
        case "tooltip_foreground":
            return typeof value === "string" && value.length > 0 && value.length <= 64;
        case "font_size":
            return Number.isInteger(value) && value >= 1 && value <= 72;
        case "tooltip_margin":
            return Number.isInteger(value) && value >= 0 && value <= 128;
        case "tooltip_edge_margin":
        case "tooltip_pad_x":
        case "tooltip_pad_y":
        case "tooltip_radius":
            return Number.isInteger(value) && value >= 0 && value <= 64;
        case "tooltip_slide":
            return Number.isInteger(value) && value >= 0 && value <= 128;
        case "hover_delay":
            return Number.isInteger(value) && value >= 0 && value <= 10000;
        case "icons":
            return value !== null && typeof value === "object" && !Array.isArray(value);
        default:
            return false;
        }
    }

    function keyFromCanonicalPath(path) {
        const prefix = root.canonicalNamespace + ".";
        if (typeof path !== "string" || !path.startsWith(prefix))
            return null;
        return path.slice(prefix.length);
    }

    function rebuildData() {
        const next = clone(root.defaults || {});
        for (const key of Object.keys(root.canonicalValues)) {
            const path = root.localPath[key];
            if (path)
                setLocalPath(next, path, clone(root.canonicalValues[key]));
        }
        root.configData = next;
    }

    function invalidConfig(message) {
        root.status = "sessiond-invalid-config";
        root.detail = message;
        console.warn("topbar: canonical configuration invalid:", message);
    }

    function updateFailed(message) {
        root.status = "sessiond-config-update-failed";
        root.detail = message;
        console.warn("topbar: canonical configuration update failed:", message);
    }

    function scheduleRetry() {
        if (root.retryAttempts >= root.maxRetryAttempts) {
            root.status = "sessiond-retry-limit";
            root.detail = "gave up after " + root.maxRetryAttempts + " reconnect attempts";
            console.warn("topbar:", root.detail);
            return;
        }
        root.retryAttempts += 1;
        root.status = "sessiond-reconnecting";
        root.snapshotGeneration += 1;
        watchReadyTimer.stop();
        snapshotTimer.stop();
        root.snapshotStopping = true;
        root.snapshotRunning = false;
        root.watchStopping = true;
        root.watchRunning = false;
        retryTimer.restart();
    }

    function snapshotFailed(code, stderr) {
        const message = lastLine(stderr) || ("busctl GetSnapshot exited with code " + code);
        const activation = /ServiceUnknown|not provided by any .service|Failed to activate|ActivationFailed/i
            .test(message);
        if (activation) {
            root.status = "sessiond-activation-failed";
        } else if (!root.hasSnapshot) {
            root.status = "sessiond-initial-connection-failed";
        } else {
            root.status = "sessiond-unavailable";
        }
        root.detail = message;
        console.warn("topbar: sessiond snapshot failed:", message);
        scheduleRetry();
    }

    function applySnapshot(envelope) {
        if (!envelope || !Array.isArray(envelope.data) || envelope.data.length < 4)
            throw new Error("unexpected GetSnapshot envelope");

        const instance = envelope.data[0];
        const globalRevision = Number(envelope.data[1]);
        const namespaces = envelope.data[2];
        const entries = envelope.data[3];
        if (typeof instance !== "string" || instance.length === 0)
            throw new Error("missing instance ID in snapshot");
        if (!Number.isInteger(globalRevision) || globalRevision < 0)
            throw new Error("invalid global revision in snapshot");
        if (!namespaces || typeof namespaces !== "object"
            || !Number.isInteger(namespaces[root.canonicalNamespace]))
            throw new Error("namespace " + root.canonicalNamespace + " is not served");
        if (!entries || typeof entries !== "object")
            throw new Error("missing values in snapshot");

        const values = {};
        for (const path of Object.keys(entries)) {
            const key = keyFromCanonicalPath(path);
            if (key === null)
                continue;
            if (!root.localPath[key]) {
                console.warn("topbar: unsupported canonical key:", path);
                continue;
            }
            const value = unwrap(entries[path]);
            if (!isValidValue(key, value))
                throw new Error("incompatible value for " + path);
            values[key] = value;
        }

        root.instanceId = instance;
        root.revision = globalRevision;
        root.namespaceRevision = namespaces[root.canonicalNamespace];
        root.canonicalValues = values;
        root.hasSnapshot = true;
        root.retryAttempts = 0;
        rebuildData();

        if (root.pendingOverflow) {
            root.pendingEvents = [];
            root.pendingOverflow = false;
            root.status = "sessiond-synchronizing";
            startSnapshot();
            return;
        }

        root.status = "sessiond-connected";
        root.detail = "";
        const events = root.pendingEvents;
        root.pendingEvents = [];
        for (const line of events)
            handleWatchLine(line);
    }

    function applyEvent(event) {
        const changes = event.changes && typeof event.changes === "object" ? event.changes : {};
        const removed = Array.isArray(event.removed) ? event.removed : [];
        const next = Object.assign({}, root.canonicalValues);

        for (const path of removed) {
            const key = keyFromCanonicalPath(path);
            if (key === null)
                continue;
            if (!root.localPath[key]) {
                console.warn("topbar: unsupported canonical removal:", path);
                continue;
            }
            delete next[key];
        }

        for (const path of Object.keys(changes)) {
            const key = keyFromCanonicalPath(path);
            if (key === null)
                continue;
            if (!root.localPath[key]) {
                console.warn("topbar: unsupported canonical key:", path);
                continue;
            }
            const value = unwrap(changes[path]);
            if (!isValidValue(key, value)) {
                updateFailed("incompatible value for " + path);
                startSnapshot();
                return;
            }
            next[key] = value;
        }

        const to = Number(event.to_revision);
        root.canonicalValues = next;
        root.namespaceRevision = to;
        root.revision = Math.max(root.revision, to);
        rebuildData();
        root.status = "sessiond-connected";
        root.detail = "";
    }

    function handleWatchLine(line) {
        if (typeof line !== "string" || line.trim().length === 0)
            return;
        if (!root.hasSnapshot) {
            if (root.pendingEvents.length >= root.maxPendingEvents) {
                root.pendingEvents = [];
                root.pendingOverflow = true;
            } else {
                root.pendingEvents.push(line);
            }
            return;
        }

        let event = null;
        try {
            event = JSON.parse(line);
        } catch (e) {
            updateFailed("could not parse watch event: " + e);
            startSnapshot();
            return;
        }
        if (event.event !== "ConfigChanged" || event.namespace !== root.canonicalNamespace)
            return;

        if (event.instance_id !== root.instanceId) {
            root.status = "sessiond-restarted";
            root.detail = "daemon instance changed to " + event.instance_id;
            startSnapshot();
            return;
        }

        const from = Number(event.from_revision);
        const to = Number(event.to_revision);
        if (!Number.isInteger(from) || !Number.isInteger(to)) {
            updateFailed("watch event has invalid revisions");
            startSnapshot();
            return;
        }
        if (to <= root.namespaceRevision)
            return;
        if (from !== root.namespaceRevision) {
            root.status = "sessiond-revision-gap";
            root.detail = "expected from_revision " + root.namespaceRevision + ", found " + from;
            startSnapshot();
            return;
        }
        applyEvent(event);
    }

    function startSnapshot() {
        const generation = ++root.snapshotGeneration;
        snapshotTimer.stop();
        root.snapshotStopping = true;
        root.snapshotRunning = false;
        Qt.callLater(() => {
            root.snapshotStopping = false;
            if (root.snapshotGeneration === generation) {
                root.snapshotRunning = true;
                snapshotTimer.restart();
            }
        });
    }

    function onSnapshotExited(code) {
        snapshotTimer.stop();
        if (root.snapshotStopping) {
            root.snapshotStopping = false;
            return;
        }
        root.snapshotRunning = false;
        if (code !== 0) {
            snapshotFailed(code, snapshotStderr.text);
            return;
        }
        try {
            applySnapshot(JSON.parse(lastLine(snapshotStdout.text)));
        } catch (e) {
            invalidConfig(String(e.message || e));
        }
    }

    function onWatchExited(code) {
        if (root.watchStopping) {
            root.watchStopping = false;
            return;
        }
        root.watchReady = false;
        root.status = "sessiond-disconnected";
        root.detail = "theosctl watch exited with code " + code;
        console.warn("topbar: sessiond watch exited:", root.detail);
        scheduleRetry();
    }

    Timer {
        id: retryTimer
        interval: root.retryDelayMs
        repeat: false
        onTriggered: {
            root.watchRunning = false;
            root.snapshotRunning = false;
            Qt.callLater(() => {
                root.watchStopping = false;
                root.snapshotStopping = false;
                root.watchRunning = true;
            });
        }
    }

    Timer {
        id: watchReadyTimer
        interval: root.transportTimeoutMs
        repeat: false
        onTriggered: {
            if (!root.watchRunning || root.watchReady)
                return;
            root.status = "sessiond-initial-connection-failed";
            root.detail = "theosctl watch did not become ready";
            console.warn("topbar:", root.detail);
            scheduleRetry();
        }
    }

    Timer {
        id: snapshotTimer
        interval: root.transportTimeoutMs
        repeat: false
        onTriggered: {
            if (!root.snapshotRunning)
                return;
            root.status = root.hasSnapshot
                ? "sessiond-unavailable"
                : "sessiond-initial-connection-failed";
            root.detail = "busctl GetSnapshot did not complete";
            console.warn("topbar:", root.detail);
            scheduleRetry();
        }
    }

    onWatchRunningChanged: {
        if (root.watchRunning)
            watchReadyTimer.restart();
        else
            watchReadyTimer.stop();
    }

    Process {
        id: watchProc
        running: root.watchRunning
        command: ["theosctl", "watch", root.canonicalNamespace, "--json"]
        stdout: SplitParser {
            onRead: line => root.handleWatchLine(line)
        }
        stderr: StdioCollector {
            id: watchStderr
            waitForEnd: false
            onDataChanged: {
                if (!root.watchReady && /theosctl: watching/.test(text)) {
                    root.watchReady = true;
                    watchReadyTimer.stop();
                    root.status = "sessiond-synchronizing";
                    startSnapshot();
                }
            }
        }
        onExited: code => root.onWatchExited(code)
    }

    Process {
        id: snapshotProc
        running: root.snapshotRunning
        command: [
            "busctl", "--user", "--json=short", "call",
            "org.theos.Session1", "/org/theos/Session1/Manager",
            "org.theos.Session1.Manager", "GetSnapshot", "as", "1",
            root.canonicalNamespace
        ]
        stdout: StdioCollector { id: snapshotStdout }
        stderr: StdioCollector { id: snapshotStderr }
        onExited: code => root.onSnapshotExited(code)
    }

    Component.onCompleted: {
        rebuildData();
        watchReadyTimer.restart();
    }
}
