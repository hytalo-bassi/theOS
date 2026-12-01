import QtQuick
import QtQml
import Quickshell.Io

// Canonical launcher configuration bridge.
//
// This component is instantiated only in sessiond mode. It never reads the
// local launcher config.yaml. The watch process is started first so its D-Bus
// match rule is installed before the initial snapshot; events that arrive
// before that snapshot are buffered and replayed in order.
//
// This mirrors the topbar bridge deliberately: the two shells are independent
// Quickshell configurations, so a crash or reload in one cannot affect the
// other. The canonical transport, ordering, and retry policy stay identical.
Item {
    id: root

    property string canonicalNamespace: "config.launcher"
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

    // Canonical snake_case keys mapped to nested local paths. The launcher
    // namespace maps onto the manual config.yaml shape. A caller may assign a
    // different map to bridge another namespace (for example the global
    // config.ui tokens, whose keys are already flat).
    property var localPath: ({
        accent_color: "appearance.accent-color",
        foreground_color: "appearance.foreground-color",
        background_color: "appearance.background-color",
        corner_radius: "appearance.corner-radius",
        border_color: "appearance.border-color",
        border_width: "appearance.border-width",
        panel_padding: "appearance.panel-padding",
        search_height: "appearance.search-height",
        font_family: "appearance.font-family",
        icon_size: "appearance.icon-size",
        font_size: "appearance.font-size",
        grid_spacing: "appearance.grid-spacing",
        horizontal_spacing: "appearance.horizontal-spacing",
        vertical_spacing: "appearance.vertical-spacing",
        cell_width: "appearance.cell-width",
        cell_height: "appearance.cell-height",
        blur_enabled: "background.blur",
        background_opacity: "background.opacity",
        panel_width: "window.width",
        panel_height: "window.height",
        panel_top_margin: "window.top-margin",
        auto_height: "window.auto-height",
        columns: "content.columns",
        rows: "content.rows",
        max_visible: "content.max-visible",
        max_results: "content.max-results",
        views: "content.views",
        bottom_actions: "content.bottom-actions",
        power_enabled: "features.power",
        power_actions: "features.power-actions",
        animation_duration: "visual.animation-duration",
        results_fade_from: "visual.results-fade-from",
        tile_fade_from: "visual.tile-fade-from",
        tile_selected_opacity: "visual.tile-selected-opacity",
        input_surface_opacity: "visual.input-surface-opacity",
        muted_opacity: "visual.muted-opacity",
        subtle_opacity: "visual.subtle-opacity",
        idle_opacity: "visual.idle-opacity",
        hover_opacity: "visual.hover-opacity",
        selected_opacity: "visual.selected-opacity",
        focus_ring_opacity: "visual.focus-ring-opacity",
        glyph_idle_opacity: "visual.glyph-idle-opacity",
        inactive_glyph_opacity: "visual.inactive-glyph-opacity",
        divider_opacity: "visual.divider-opacity",
        focus_bar_opacity: "visual.focus-bar-opacity",
        blur_strength: "visual.blur-strength",
        tile_idle_surface: "visual.tile-idle-surface",
        tile_hover_surface: "visual.tile-hover-surface",
        tile_idle_border: "visual.tile-idle-border",
        power_surface: "visual.power-surface",
        focus_border_width: "visual.focus-border-width",
        focus_bar_width: "visual.focus-bar-width",
        focus_bar_height: "visual.focus-bar-height",
        name_gap: "visual.name-gap",
        section_gap: "visual.section-gap",
        section_spacing: "visual.section-spacing",
        grid_heading_gap: "visual.grid-heading-gap",
        nav_area_height: "visual.nav-area-height",
        result_label_width: "visual.result-label-width",
        nav_icon_gap: "visual.nav-icon-gap",
        search_glyph_size: "visual.search-glyph-size",
        search_text_gap: "visual.search-text-gap",
        search_font_offset: "visual.search-font-offset",
        heading_font_offset: "visual.heading-font-offset",
        nav_icon_offset: "visual.nav-icon-offset",
        blur_max: "visual.blur-max",
        power_item_height: "visual.power-item-height",
        power_item_radius: "visual.power-item-radius",
        power_item_gap: "visual.power-item-gap",
        power_item_inset: "visual.power-item-inset",
        power_item_padding: "visual.power-item-padding"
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
        // Global config.ui tokens. An empty string means "unset" and is valid.
        case "accent":
        case "foreground":
        case "muted":
        case "background":
        case "border":
            return typeof value === "string" && value.length <= 64;
        case "accent_color":
        case "foreground_color":
        case "background_color":
        case "border_color":
            return typeof value === "string" && value.length > 0 && value.length <= 64;
        case "corner_radius":
            return Number.isInteger(value) && value >= 0 && value <= 64;
        case "border_width":
            return Number.isInteger(value) && value >= 0 && value <= 8;
        case "panel_padding":
            return Number.isInteger(value) && value >= 8 && value <= 48;
        case "search_height":
            return Number.isInteger(value) && value >= 32 && value <= 96;
        case "font_family":
            return typeof value === "string" && value.length > 0 && value.length <= 64;
        case "panel_width":
            return Number.isInteger(value) && value >= 480 && value <= 1920;
        case "panel_height":
            return Number.isInteger(value) && value >= 360 && value <= 1080;
        case "panel_top_margin":
            return Number.isInteger(value) && value >= 0 && value <= 400;
        case "icon_size":
            return Number.isInteger(value) && value >= 16 && value <= 128;
        case "font_size":
            return Number.isInteger(value) && value >= 1 && value <= 72;
        case "grid_spacing":
            return Number.isInteger(value) && value >= 0 && value <= 32;
        case "horizontal_spacing":
        case "vertical_spacing":
            // Zero means inherit grid_spacing.
            return Number.isInteger(value) && value >= 0 && value <= 32;
        case "cell_width":
        case "cell_height":
            // Zero means derive the dimension from the panel and icon metrics.
            return Number.isInteger(value) && value >= 0 && value <= 512;
        case "blur_enabled":
        case "power_enabled":
        case "auto_height":
            return typeof value === "boolean";
        case "background_opacity":
            return typeof value === "number" && Number.isFinite(value)
                && value >= 0.1 && value <= 1.0;
        case "columns":
            return Number.isInteger(value) && value >= 2 && value <= 12;
        case "rows":
            return Number.isInteger(value) && value >= 1 && value <= 8;
        case "max_visible":
            // Zero means rows * columns.
            return Number.isInteger(value) && value >= 0 && value <= 500;
        case "max_results":
            return Number.isInteger(value) && value >= 1 && value <= 500;
        case "views":
        case "bottom_actions":
        case "power_actions":
            return isStringArray(value, 16);
        case "animation_duration":
            return Number.isInteger(value) && value >= 0 && value <= 2000;
        case "results_fade_from":
        case "tile_fade_from":
        case "tile_selected_opacity":
        case "muted_opacity":
        case "subtle_opacity":
        case "idle_opacity":
        case "hover_opacity":
        case "selected_opacity":
        case "focus_ring_opacity":
        case "glyph_idle_opacity":
        case "inactive_glyph_opacity":
        case "divider_opacity":
        case "focus_bar_opacity":
        case "blur_strength":
            return typeof value === "number" && Number.isFinite(value)
                && value >= 0 && value <= 1;
        case "input_surface_opacity":
            return typeof value === "number" && Number.isFinite(value)
                && value >= 0.1 && value <= 1;
        case "tile_idle_surface":
        case "tile_hover_surface":
        case "tile_idle_border":
        case "power_surface":
            return typeof value === "string" && value.length > 0 && value.length <= 64;
        case "focus_border_width":
            return Number.isInteger(value) && value >= 0 && value <= 8;
        case "focus_bar_width":
            return Number.isInteger(value) && value >= 0 && value <= 128;
        case "focus_bar_height":
            return Number.isInteger(value) && value >= 0 && value <= 16;
        case "name_gap":
        case "section_gap":
        case "grid_heading_gap":
        case "nav_icon_gap":
            return Number.isInteger(value) && value >= 0 && value <= 32;
        case "section_spacing":
            return Number.isInteger(value) && value >= 0 && value <= 48;
        case "nav_area_height":
            return Number.isInteger(value) && value >= 24 && value <= 96;
        case "result_label_width":
            return Number.isInteger(value) && value >= 32 && value <= 256;
        case "search_glyph_size":
            return Number.isInteger(value) && value >= 8 && value <= 48;
        case "search_text_gap":
            return Number.isInteger(value) && value >= 0 && value <= 48;
        case "search_font_offset":
            return Number.isInteger(value) && value >= 0 && value <= 16;
        case "heading_font_offset":
        case "nav_icon_offset":
            return Number.isInteger(value) && value >= 0 && value <= 8;
        case "blur_max":
            return Number.isInteger(value) && value >= 0 && value <= 64;
        case "power_item_height":
            return Number.isInteger(value) && value >= 24 && value <= 96;
        case "power_item_radius":
        case "power_item_gap":
            return Number.isInteger(value) && value >= 0 && value <= 32;
        case "power_item_inset":
            return Number.isInteger(value) && value >= 0 && value <= 128;
        case "power_item_padding":
            return Number.isInteger(value) && value >= 0 && value <= 48;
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
        console.warn("launcher: canonical configuration invalid:", message);
    }

    function updateFailed(message) {
        root.status = "sessiond-config-update-failed";
        root.detail = message;
        console.warn("launcher: canonical configuration update failed:", message);
    }

    function scheduleRetry() {
        if (root.retryAttempts >= root.maxRetryAttempts) {
            root.status = "sessiond-retry-limit";
            root.detail = "gave up after " + root.maxRetryAttempts + " reconnect attempts";
            console.warn("launcher:", root.detail);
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
        console.warn("launcher: sessiond snapshot failed:", message);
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
                console.warn("launcher: unsupported canonical key:", path);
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
                console.warn("launcher: unsupported canonical removal:", path);
                continue;
            }
            delete next[key];
        }

        for (const path of Object.keys(changes)) {
            const key = keyFromCanonicalPath(path);
            if (key === null)
                continue;
            if (!root.localPath[key]) {
                console.warn("launcher: unsupported canonical key:", path);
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
        console.warn("launcher: sessiond watch exited:", root.detail);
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
            console.warn("launcher:", root.detail);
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
            console.warn("launcher:", root.detail);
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
