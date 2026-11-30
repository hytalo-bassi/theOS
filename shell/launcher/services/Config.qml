pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Resolved launcher configuration.
//
// The selector file is the only local value consulted in sessiond mode; an
// absent selector defaults to sessiond and an invalid selector is reported but
// never makes local values authoritative. Manual mode parses only this file and
// does not start any sessiond transport.
Singleton {
    id: root

    readonly property string defaultPath: Quickshell.shellDir + "/config.yaml"
    readonly property string path: Quickshell.env("LAUNCHER_CONFIG") || defaultPath

    property string source: "sessiond"
    property string selectorStatus: "resolving-source"
    property string selectorDetail: ""
    property string manualStatus: "manual-initializing"
    property string manualStatusDetail: ""
    property bool selectorResolved: false
    property bool selectorParseRequested: true
    property bool manualParseRequested: true
    property var manualData: ({})
    property var sessionData: ({})

    readonly property var builtinDefaults: ({
        appearance: {
            "accent-color": "#7fc8ff",
            "foreground-color": "#cccccc",
            "background-color": "#16181c",
            "corner-radius": 14,
            "icon-size": 44,
            "font-size": 13
        },
        background: {
            // Disabled by default: an optional GPU effect must never be on the
            // critical path for the sub-100 ms activation budget.
            blur: false,
            opacity: 0.94
        },
        content: {
            columns: 5,
            "max-results": 60,
            views: ["all", "favorites", "recent", "power"],
            "bottom-actions": ["all", "favorites", "recent", "power"]
        },
        features: {
            power: true,
            "power-actions": ["lock", "logout", "suspend", "reboot", "shutdown"]
        }
    })

    function merge(base, override) {
        const out = {};
        for (const key of Object.keys(base || {}))
            out[key] = cloneValue(base[key]);
        for (const key of Object.keys(override || {})) {
            const value = override[key];
            if (value !== null && typeof value === "object" && !Array.isArray(value)
                && out[key] !== null && typeof out[key] === "object" && !Array.isArray(out[key]))
                out[key] = merge(out[key], value);
            else
                out[key] = cloneValue(value);
        }
        return out;
    }

    function cloneValue(value) {
        if (value === null || typeof value !== "object")
            return value;
        if (Array.isArray(value))
            return value.map(cloneValue);
        const out = {};
        for (const key of Object.keys(value))
            out[key] = cloneValue(value[key]);
        return out;
    }

    // Every resolved value is coerced to the documented type and range so a
    // missing or invalid optional key cannot prevent the launcher from loading.
    function integer(value, min, max, fallback) {
        return Number.isInteger(value) && value >= min && value <= max ? value : fallback;
    }

    function decimal(value, min, max, fallback) {
        return typeof value === "number" && Number.isFinite(value) && value >= min && value <= max
            ? value : fallback;
    }

    function text(value, maxLength, fallback) {
        return typeof value === "string" && value.length > 0 && value.length <= maxLength
            ? value : fallback;
    }

    function flag(value, fallback) {
        return typeof value === "boolean" ? value : fallback;
    }

    function list(value, allowed, fallback) {
        if (!Array.isArray(value) || value.length > 16)
            return fallback;
        const filtered = value.filter(item => typeof item === "string"
            && item.length > 0 && item.length <= 32
            && (allowed === null || allowed.indexOf(item) !== -1));
        return filtered.length === value.length ? filtered : fallback;
    }

    readonly property var knownViews: ["all", "favorites", "recent", "power"]
    readonly property var knownBottomActions: ["all", "favorites", "recent", "power"]
    readonly property var knownPowerActions: ["lock", "logout", "suspend", "reboot", "shutdown"]

    readonly property var data: {
        const raw = root.source === "manual"
            ? root.manualData
            : root.sessionData;
        const merged = merge(root.builtinDefaults, raw);
        const d = root.builtinDefaults;
        merged.appearance["accent-color"] = text(merged.appearance["accent-color"], 64, d.appearance["accent-color"]);
        merged.appearance["foreground-color"] = text(merged.appearance["foreground-color"], 64, d.appearance["foreground-color"]);
        merged.appearance["background-color"] = text(merged.appearance["background-color"], 64, d.appearance["background-color"]);
        merged.appearance["corner-radius"] = integer(merged.appearance["corner-radius"], 0, 64, d.appearance["corner-radius"]);
        merged.appearance["icon-size"] = integer(merged.appearance["icon-size"], 16, 128, d.appearance["icon-size"]);
        merged.appearance["font-size"] = integer(merged.appearance["font-size"], 1, 72, d.appearance["font-size"]);
        merged.background.blur = flag(merged.background.blur, d.background.blur);
        merged.background.opacity = decimal(merged.background.opacity, 0.1, 1.0, d.background.opacity);
        merged.content.columns = integer(merged.content.columns, 2, 12, d.content.columns);
        merged.content["max-results"] = integer(merged.content["max-results"], 1, 500, d.content["max-results"]);
        merged.content.views = list(merged.content.views, root.knownViews, d.content.views);
        merged.content["bottom-actions"] = list(merged.content["bottom-actions"], root.knownBottomActions, d.content["bottom-actions"]);
        merged.features.power = flag(merged.features.power, d.features.power);
        merged.features["power-actions"] = list(merged.features["power-actions"], root.knownPowerActions, d.features["power-actions"]);
        return merged;
    }

    readonly property string status: {
        if (root.selectorStatus === "config-parse-failed")
            return "config-parse-failed";
        if (root.selectorStatus === "invalid-source")
            return "invalid-source";
        if (root.source === "manual")
            return root.manualStatus;
        return sessionLoader.item?.status ?? "sessiond-initializing";
    }

    readonly property string accentColor: data.appearance["accent-color"]
    readonly property string foregroundColor: data.appearance["foreground-color"]
    readonly property string backgroundColor: data.appearance["background-color"]
    readonly property int cornerRadius: data.appearance["corner-radius"]
    readonly property int iconSize: data.appearance["icon-size"]
    readonly property int fontSize: data.appearance["font-size"]
    readonly property bool blurEnabled: data.background.blur
    readonly property real backgroundOpacity: data.background.opacity
    readonly property int columns: data.content.columns
    readonly property int maxResults: data.content["max-results"]
    readonly property var views: data.content.views
    readonly property var bottomActions: data.content["bottom-actions"]
    readonly property bool powerEnabled: data.features.power
    readonly property var powerActions: data.features["power-actions"]

    // Stable diagnostic string consumed by `qs ipc call launcher config`.
    function report() {
        return "source=" + root.source
            + " status=" + root.status
            + " accent=" + root.accentColor
            + " foreground=" + root.foregroundColor
            + " background=" + root.backgroundColor
            + " radius=" + root.cornerRadius
            + " blur=" + root.blurEnabled
            + " opacity=" + root.backgroundOpacity
            + " columns=" + root.columns
            + " maxResults=" + root.maxResults
            + " views=" + root.views.join(",")
            + " bottom=" + root.bottomActions.join(",")
            + " power=" + root.powerEnabled
            + " powerActions=" + root.powerActions.join(",")
            + " detail=" + (root.selectorDetail || root.manualStatusDetail || "-");
    }

    function lastLine(value) {
        const lines = String(value || "").trim().split(/\r?\n/);
        return lines[lines.length - 1] || "";
    }

    function applySelector(code, stdout, stderr) {
        if (code !== 0) {
            // A malformed or unreadable local file cannot select manual mode.
            // Keep the safe sessiond source and report the parse failure instead
            // of pretending the default selector was successfully loaded.
            root.source = "sessiond";
            root.selectorStatus = "config-parse-failed";
            root.selectorDetail = lastLine(stderr) || "configuration file could not be parsed";
            root.selectorResolved = true;
            return;
        }
        root.selectorDetail = "";
        let selected = null;
        try {
            selected = JSON.parse(lastLine(stdout));
        } catch (error) {
            root.source = "sessiond";
            root.selectorStatus = "invalid-source";
            root.selectorResolved = true;
            console.warn("launcher: invalid configuration.source:", lastLine(stdout));
            return;
        }
        if (selected === null) {
            root.source = "sessiond";
            root.selectorStatus = "default-sessiond";
        } else if (selected === "sessiond" || selected === "manual") {
            root.source = selected;
            root.selectorStatus = selected + "-selected";
        } else {
            root.source = "sessiond";
            root.selectorStatus = "invalid-source";
            console.warn("launcher: unsupported configuration.source:", selected);
        }
        root.selectorResolved = true;
    }

    FileView {
        path: root.path
        watchChanges: true
        printErrors: false
        onFileChanged: {
            root.selectorParseRequested = false;
            root.manualParseRequested = false;
            Qt.callLater(() => {
                root.selectorParseRequested = true;
                root.manualParseRequested = true;
            });
        }
    }

    Process {
        id: selectorParser
        running: root.selectorParseRequested
        command: ["yq", "-o=json", '.configuration.source // "sessiond"', root.path]
        stdout: StdioCollector { id: selectorStdout }
        stderr: StdioCollector { id: selectorStderr }
        onExited: code => root.applySelector(code, selectorStdout.text, selectorStderr.text)
    }

    Process {
        id: manualParser
        running: root.manualParseRequested && root.selectorResolved && root.source === "manual"
        command: ["yq", "-o=json", ".", root.path]
        stdout: StdioCollector { id: manualStdout }
        stderr: StdioCollector { id: manualStderr }
        onExited: code => {
            if (code !== 0) {
                root.manualData = ({});
                root.manualStatus = "manual-parse-failed";
                root.manualStatusDetail = lastLine(manualStderr.text) || "yq exited with code " + code;
                console.warn("launcher: manual config parse failed:", root.manualStatusDetail);
                return;
            }
            try {
                root.manualData = JSON.parse(manualStdout.text);
                root.manualStatus = "manual";
                root.manualStatusDetail = "";
            } catch (error) {
                root.manualData = ({});
                root.manualStatus = "manual-parse-failed";
                root.manualStatusDetail = String(error.message || error);
                console.warn("launcher: manual config parse failed:", root.manualStatusDetail);
            }
        }
    }

    Loader {
        id: sessionLoader
        active: root.selectorResolved && root.source === "sessiond"
        sourceComponent: Component {
            SessionConfig {
                canonicalNamespace: "config.launcher"
                defaults: root.builtinDefaults
                onConfigDataChanged: root.sessionData = configData
            }
        }
    }
}
