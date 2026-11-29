pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property string defaultPath: Quickshell.shellDir + "/config.yaml"
    readonly property string path: Quickshell.env("TOPBAR_CONFIG") || defaultPath

    // The source selector is the only local value consulted in sessiond mode.
    // An absent selector defaults to sessiond; an invalid selector is reported
    // and never causes local values to become authoritative.
    property string source: "sessiond"
    property string selectorStatus: "resolving-source"
    property string manualStatus: "manual-initializing"
    property string detail: ""
    property bool selectorResolved: false
    property bool selectorParseRequested: true
    property bool manualParseRequested: true
    property var manualData: ({})
    property var sessionData: ({})
    property var loadedModules: ({})

    readonly property var builtinDefaults: ({
        left: ["window-name"],
        center: ["workspaces"],
        right: ["wifi", "volume", "battery", "clock"],
        bar: {
            height: 30,
            font: "FiraCode Nerd Font",
            "width-tolerance": 0
        },
        modules: {
            wifi: {
                interval: 5,
                "show-ssid": true,
                "on-click": ["foot", "-e", "nmtui"]
            },
            volume: {
                step: 0.05,
                "max-volume": 1.0
            },
            battery: {
                "low-threshold": 20
            }
        },
        style: {
            foreground: "#cccccc",
            accent: "#d0d0d0",
            "font-size": 13,
            "tooltip-bg": "#202020",
            "tooltip-fg": "#cccccc",
            "tooltip-margin": 15,
            "tooltip-edge-margin": 4,
            "tooltip-pad-x": 10,
            "tooltip-pad-y": 5,
            "tooltip-radius": 8,
            "tooltip-slide": 10,
            "hover-delay": 400
        },
        icons: {}
    })

    // Parent-provided style keys use the config file's hyphenated names.
    // Modules receive camelCase properties so their own defaults stay in QML.
    readonly property var styleKeys: ({
        foreground: "foreground",
        accent: "accent",
        "font-size": "fontSize",
        "tooltip-bg": "tooltipBackground",
        "tooltip-fg": "tooltipForeground",
        "tooltip-margin": "tooltipMargin",
        "tooltip-edge-margin": "tooltipEdgeMargin",
        "tooltip-pad-x": "tooltipPadX",
        "tooltip-pad-y": "tooltipPadY",
        "tooltip-radius": "tooltipRadius",
        "tooltip-slide": "tooltipSlide",
        "hover-delay": "hoverDelay"
    })

    property var data: root.source === "manual"
        ? root.manualData
        : (root.sessionData && Object.keys(root.sessionData).length > 0
            ? root.sessionData
            : root.builtinDefaults)

    readonly property var left: data.left ?? []
    readonly property var center: data.center ?? []
    readonly property var right: data.right ?? []
    readonly property int barHeight: data.bar?.height ?? 30
    readonly property string font: data.bar?.font ?? ""
    readonly property int widthTolerance: data.bar?.["width-tolerance"] ?? 0

    readonly property string status: {
        if (root.selectorStatus === "invalid-source")
            return "invalid-source";
        if (!root.selectorResolved)
            return "resolving-source";
        if (root.source === "manual")
            return root.manualStatus;
        return sessionLoader.item?.status ?? "sessiond-initializing";
    }

    readonly property string statusDetail: {
        if (root.source === "manual")
            return root.manualStatusDetail;
        return sessionLoader.item?.detail ?? "";
    }

    property string manualStatusDetail: ""

    function optionsFor(name) { return data.modules?.[name] ?? ({}); }

    // Only keys actually supplied by the parent are forwarded. Missing keys
    // stay absent so each module's own QML default remains authoritative.
    function styleFor(name) {
        const source = data.style ?? ({});
        const out = {};
        for (const key of Object.keys(root.styleKeys)) {
            if (Object.prototype.hasOwnProperty.call(source, key))
                out[root.styleKeys[key]] = source[key];
        }
        return out;
    }

    function registerModule(name, item) { root.loadedModules[name] = item; }

    function unregisterModule(name, item) {
        if (root.loadedModules[name] === item)
            delete root.loadedModules[name];
    }

    // Stable diagnostic string used by `qs ipc call topbar moduleStyle <name>`.
    function moduleStyleReport(name) {
        const item = root.loadedModules[name];
        if (!item)
            return "unavailable";
        const keys = [
            "foreground", "accent", "fontSize",
            "tooltipBackground", "tooltipForeground",
            "tooltipMargin", "tooltipEdgeMargin", "tooltipPadX", "tooltipPadY",
            "tooltipRadius", "tooltipSlide", "hoverDelay"
        ];
        return keys.map(key => key + "=" + item[key]).join(" ");
    }

    function lastLine(text) {
        const lines = String(text || "").trim().split(/\r?\n/);
        return lines[lines.length - 1] || "";
    }

    function applySelector(code, stdout) {
        if (code !== 0) {
            root.source = "sessiond";
            root.selectorStatus = "default-sessiond";
            root.selectorResolved = true;
            return;
        }
        let selected = null;
        try {
            selected = JSON.parse(lastLine(stdout));
        } catch (e) {
            root.source = "sessiond";
            root.selectorStatus = "invalid-source";
            root.selectorResolved = true;
            console.warn("topbar: invalid configuration.source:", lastLine(stdout));
            return;
        }
        if (selected === null) {
            // An absent selector is the documented sessiond default. It must
            // not leave previously active local values authoritative.
            root.source = "sessiond";
            root.selectorStatus = "default-sessiond";
        } else if (selected === "sessiond" || selected === "manual") {
            root.source = selected;
            root.selectorStatus = selected + "-selected";
        } else {
            root.source = "sessiond";
            root.selectorStatus = "invalid-source";
            console.warn("topbar: unsupported configuration.source:", selected);
        }
        root.selectorResolved = true;
    }

    FileView {
        path: root.path
        watchChanges: true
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
        onExited: code => root.applySelector(code, selectorStdout.text)
    }

    Process {
        id: manualParser
        running: root.manualParseRequested && root.selectorResolved && root.source === "manual"
        command: ["yq", "-o=json", ".", root.path]
        stdout: StdioCollector { id: manualStdout }
        stderr: StdioCollector { id: manualStderr }
        onExited: code => {
            if (code !== 0) {
                root.manualStatus = "manual-parse-failed";
                root.manualStatusDetail = lastLine(manualStderr.text)
                    || "yq exited with code " + code;
                console.warn("topbar: manual config parse failed:", root.manualStatusDetail);
                return;
            }
            try {
                root.manualData = JSON.parse(manualStdout.text);
                root.manualStatus = "manual";
                root.manualStatusDetail = "";
            } catch (e) {
                root.manualStatus = "manual-parse-failed";
                root.manualStatusDetail = String(e.message || e);
                console.warn("topbar: manual config parse failed:", root.manualStatusDetail);
            }
        }
    }

    Loader {
        id: sessionLoader
        active: root.selectorResolved && root.source === "sessiond"
        sourceComponent: Component {
            SessionConfig {
                canonicalNamespace: "config.quickshell_topbar"
                defaults: root.builtinDefaults
                onConfigDataChanged: root.sessionData = configData
            }
        }
    }
}
