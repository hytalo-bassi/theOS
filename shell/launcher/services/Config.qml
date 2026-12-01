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
    // Global config.ui tokens, bridged separately from the launcher namespace.
    property var uiData: ({})

    readonly property var builtinDefaults: ({
        appearance: {
            "accent-color": "#7fc8ff",
            "foreground-color": "#cccccc",
            "background-color": "#181b22",
            "corner-radius": 20,
            "border-color": "#2f3642",
            "border-width": 1,
            "panel-padding": 20,
            "search-height": 52,
            "font-family": "FiraCode Nerd Font",
            "icon-size": 52,
            "font-size": 13,
            "grid-spacing": 5,
            "horizontal-spacing": 0,
            "vertical-spacing": 0,
            "cell-width": 0,
            "cell-height": 0
        },
        background: {
            // Disabled by default: an optional GPU effect must never be on the
            // critical path for the sub-100 ms activation budget.
            blur: false,
            opacity: 0.92
        },
        window: {
            width: 760,
            // Base height for the default three-row grid. With auto-height
            // enabled, row changes add or remove one cell height from this base.
            height: 540,
            "top-margin": 96,
            "auto-height": true
        },
        content: {
            columns: 5,
            rows: 3,
            "max-visible": 0,
            "max-results": 60,
            views: ["all", "favorites", "recent", "power"],
            "bottom-actions": ["all", "favorites", "recent", "power"]
        },
        features: {
            power: true,
            "power-actions": ["lock", "logout", "suspend", "reboot", "shutdown"]
        },
        // Named visual tokens. Defaults match sessiond/schemas/config.launcher.json
        // and the visual block in the shipped manual config so both sources are
        // symmetric. Alpha-prefixed hex colours are used for translucent surfaces.
        visual: {
            "animation-duration": 180,
            "results-fade-from": 0.55,
            "tile-fade-from": 0.35,
            "tile-selected-opacity": 0.14,
            "input-surface-opacity": 0.92,
            "muted-opacity": 0.55,
            "subtle-opacity": 0.6,
            "idle-opacity": 0.06,
            "hover-opacity": 0.12,
            "selected-opacity": 0.18,
            "focus-ring-opacity": 0.3,
            "glyph-idle-opacity": 0.7,
            "inactive-glyph-opacity": 0.88,
            "divider-opacity": 0.55,
            "focus-bar-opacity": 0.7,
            "blur-strength": 0.35,
            "tile-idle-surface": "#61262b36",
            "tile-hover-surface": "#8c3d424f",
            "tile-idle-border": "#1fffffff",
            "power-surface": "#bf33363d",
            "focus-border-width": 1,
            "focus-bar-width": 24,
            "focus-bar-height": 2,
            "name-gap": 8,
            "section-gap": 8,
            "section-spacing": 10,
            "grid-heading-gap": 6,
            "nav-area-height": 40,
            "result-label-width": 96,
            "nav-icon-gap": 6,
            "search-glyph-size": 18,
            "search-text-gap": 10,
            "search-font-offset": 3,
            "heading-font-offset": 1,
            "nav-icon-offset": 3,
            "blur-max": 12,
            "power-item-height": 38,
            "power-item-radius": 8,
            "power-item-gap": 8,
            "power-item-inset": 36,
            "power-item-padding": 14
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
        merged.appearance["border-color"] = text(merged.appearance["border-color"], 64, d.appearance["border-color"]);
        merged.appearance["border-width"] = integer(merged.appearance["border-width"], 0, 8, d.appearance["border-width"]);
        merged.appearance["panel-padding"] = integer(merged.appearance["panel-padding"], 8, 48, d.appearance["panel-padding"]);
        merged.appearance["search-height"] = integer(merged.appearance["search-height"], 32, 96, d.appearance["search-height"]);
        merged.appearance["font-family"] = text(merged.appearance["font-family"], 64, d.appearance["font-family"]);
        merged.appearance["icon-size"] = integer(merged.appearance["icon-size"], 16, 128, d.appearance["icon-size"]);
        merged.appearance["font-size"] = integer(merged.appearance["font-size"], 1, 72, d.appearance["font-size"]);
        merged.appearance["grid-spacing"] = integer(merged.appearance["grid-spacing"], 0, 32, d.appearance["grid-spacing"]);
        // Zero on an axis means "inherit grid-spacing"; it is not a request to
        // remove all padding. This keeps a single base knob useful.
        merged.appearance["horizontal-spacing"] = integer(merged.appearance["horizontal-spacing"], 0, 32, d.appearance["horizontal-spacing"]);
        merged.appearance["vertical-spacing"] = integer(merged.appearance["vertical-spacing"], 0, 32, d.appearance["vertical-spacing"]);
        // Zero cell dimensions mean automatic layout from panel size, columns,
        // icon size, and spacing. Positive values are used as caps so a narrow
        // screen can still clamp them without overlapping cells.
        merged.appearance["cell-width"] = integer(merged.appearance["cell-width"], 0, 512, d.appearance["cell-width"]);
        merged.appearance["cell-height"] = integer(merged.appearance["cell-height"], 0, 512, d.appearance["cell-height"]);
        merged.background.blur = flag(merged.background.blur, d.background.blur);
        merged.background.opacity = decimal(merged.background.opacity, 0.1, 1.0, d.background.opacity);
        merged.window.width = integer(merged.window.width, 480, 1920, d.window.width);
        merged.window.height = integer(merged.window.height, 360, 1080, d.window.height);
        merged.window["top-margin"] = integer(merged.window["top-margin"], 0, 400, d.window["top-margin"]);
        merged.window["auto-height"] = flag(merged.window["auto-height"], d.window["auto-height"]);
        merged.content.columns = integer(merged.content.columns, 2, 12, d.content.columns);
        merged.content.rows = integer(merged.content.rows, 1, 8, d.content.rows);
        merged.content["max-visible"] = integer(merged.content["max-visible"], 0, 500, d.content["max-visible"]);
        merged.content["max-results"] = integer(merged.content["max-results"], 1, 500, d.content["max-results"]);
        merged.content.views = list(merged.content.views, root.knownViews, d.content.views);
        merged.content["bottom-actions"] = list(merged.content["bottom-actions"], root.knownBottomActions, d.content["bottom-actions"]);
        merged.features.power = flag(merged.features.power, d.features.power);
        merged.features["power-actions"] = list(merged.features["power-actions"], root.knownPowerActions, d.features["power-actions"]);

        const v = merged.visual;
        const vd = d.visual;
        v["animation-duration"] = integer(v["animation-duration"], 0, 2000, vd["animation-duration"]);
        v["results-fade-from"] = decimal(v["results-fade-from"], 0, 1, vd["results-fade-from"]);
        v["tile-fade-from"] = decimal(v["tile-fade-from"], 0, 1, vd["tile-fade-from"]);
        v["tile-selected-opacity"] = decimal(v["tile-selected-opacity"], 0, 1, vd["tile-selected-opacity"]);
        v["input-surface-opacity"] = decimal(v["input-surface-opacity"], 0.1, 1, vd["input-surface-opacity"]);
        v["muted-opacity"] = decimal(v["muted-opacity"], 0, 1, vd["muted-opacity"]);
        v["subtle-opacity"] = decimal(v["subtle-opacity"], 0, 1, vd["subtle-opacity"]);
        v["idle-opacity"] = decimal(v["idle-opacity"], 0, 1, vd["idle-opacity"]);
        v["hover-opacity"] = decimal(v["hover-opacity"], 0, 1, vd["hover-opacity"]);
        v["selected-opacity"] = decimal(v["selected-opacity"], 0, 1, vd["selected-opacity"]);
        v["focus-ring-opacity"] = decimal(v["focus-ring-opacity"], 0, 1, vd["focus-ring-opacity"]);
        v["glyph-idle-opacity"] = decimal(v["glyph-idle-opacity"], 0, 1, vd["glyph-idle-opacity"]);
        v["inactive-glyph-opacity"] = decimal(v["inactive-glyph-opacity"], 0, 1, vd["inactive-glyph-opacity"]);
        v["divider-opacity"] = decimal(v["divider-opacity"], 0, 1, vd["divider-opacity"]);
        v["focus-bar-opacity"] = decimal(v["focus-bar-opacity"], 0, 1, vd["focus-bar-opacity"]);
        v["blur-strength"] = decimal(v["blur-strength"], 0, 1, vd["blur-strength"]);
        for (const key of ["tile-idle-surface", "tile-hover-surface",
            "tile-idle-border", "power-surface"])
            v[key] = text(v[key], 64, vd[key]);
        v["focus-border-width"] = integer(v["focus-border-width"], 0, 8, vd["focus-border-width"]);
        v["focus-bar-width"] = integer(v["focus-bar-width"], 0, 128, vd["focus-bar-width"]);
        v["focus-bar-height"] = integer(v["focus-bar-height"], 0, 16, vd["focus-bar-height"]);
        v["name-gap"] = integer(v["name-gap"], 0, 32, vd["name-gap"]);
        v["section-gap"] = integer(v["section-gap"], 0, 32, vd["section-gap"]);
        v["section-spacing"] = integer(v["section-spacing"], 0, 48, vd["section-spacing"]);
        v["grid-heading-gap"] = integer(v["grid-heading-gap"], 0, 32, vd["grid-heading-gap"]);
        v["nav-area-height"] = integer(v["nav-area-height"], 24, 96, vd["nav-area-height"]);
        v["result-label-width"] = integer(v["result-label-width"], 32, 256, vd["result-label-width"]);
        v["nav-icon-gap"] = integer(v["nav-icon-gap"], 0, 32, vd["nav-icon-gap"]);
        v["search-glyph-size"] = integer(v["search-glyph-size"], 8, 48, vd["search-glyph-size"]);
        v["search-text-gap"] = integer(v["search-text-gap"], 0, 48, vd["search-text-gap"]);
        v["search-font-offset"] = integer(v["search-font-offset"], 0, 16, vd["search-font-offset"]);
        v["heading-font-offset"] = integer(v["heading-font-offset"], 0, 8, vd["heading-font-offset"]);
        v["nav-icon-offset"] = integer(v["nav-icon-offset"], 0, 8, vd["nav-icon-offset"]);
        v["blur-max"] = integer(v["blur-max"], 0, 64, vd["blur-max"]);
        v["power-item-height"] = integer(v["power-item-height"], 24, 96, vd["power-item-height"]);
        v["power-item-radius"] = integer(v["power-item-radius"], 0, 32, vd["power-item-radius"]);
        v["power-item-gap"] = integer(v["power-item-gap"], 0, 32, vd["power-item-gap"]);
        v["power-item-inset"] = integer(v["power-item-inset"], 0, 128, vd["power-item-inset"]);
        v["power-item-padding"] = integer(v["power-item-padding"], 0, 48, vd["power-item-padding"]);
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

    // A token is only "set" when it is a non-empty string. The sessiond schemas
    // materialise their defaults in snapshots, so an app value is treated as an
    // app-level override only when it differs from that app default; otherwise
    // the session-wide config.ui token applies.
    function tokenValue(value) {
        return typeof value === "string" && value.length > 0 ? value : null;
    }

    function resolveColor(appValue, appDefault, globalValue) {
        const app = root.tokenValue(appValue);
        if (app !== null && app !== appDefault)
            return app;
        const global = root.tokenValue(globalValue);
        if (global !== null)
            return global;
        return appDefault;
    }

    readonly property string accentColor: root.source === "manual"
        ? root.resolveColor(root.manualData?.appearance?.["accent-color"],
            root.builtinDefaults.appearance["accent-color"], null)
        : root.resolveColor(sessionLoader.item?.canonicalValues?.["accent_color"],
            root.builtinDefaults.appearance["accent-color"], root.uiData?.accent)
    readonly property string foregroundColor: root.source === "manual"
        ? root.resolveColor(root.manualData?.appearance?.["foreground-color"],
            root.builtinDefaults.appearance["foreground-color"], null)
        : root.resolveColor(sessionLoader.item?.canonicalValues?.["foreground_color"],
            root.builtinDefaults.appearance["foreground-color"], root.uiData?.foreground)
    readonly property string backgroundColor: data.appearance["background-color"]
    readonly property int cornerRadius: data.appearance["corner-radius"]
    readonly property string borderColor: data.appearance["border-color"]
    readonly property int borderWidth: data.appearance["border-width"]
    readonly property int panelPadding: data.appearance["panel-padding"]
    readonly property int searchHeight: data.appearance["search-height"]
    readonly property string fontFamily: data.appearance["font-family"]
    readonly property int iconSize: data.appearance["icon-size"]
    readonly property int fontSize: data.appearance["font-size"]
    // One-shot transition length shared by result and exit animations. The
    // verification-only override takes precedence so criterion checks can widen
    // the sampling window; normal UI paths never write it. Zero disables
    // transitions whether it comes from config or the override.
    property int animationDurationOverride: 0
    readonly property int animationDuration: animationDurationOverride > 0
        ? animationDurationOverride : data.visual["animation-duration"]

    // Phase 8 visual token layer. Component files consume these named values
    // instead of private colours, radii, or state opacities, so one config
    // change reaches search, grid, navigation, and secondary views together.
    readonly property real resultsFadeFrom: data.visual["results-fade-from"]
    readonly property real tileFadeFrom: data.visual["tile-fade-from"]
    readonly property real tileSelectedOpacity: data.visual["tile-selected-opacity"]
    readonly property real inputSurfaceOpacity: data.visual["input-surface-opacity"]
    readonly property real mutedOpacity: data.visual["muted-opacity"]
    readonly property real subtleOpacity: data.visual["subtle-opacity"]
    readonly property real idleOpacity: data.visual["idle-opacity"]
    readonly property real hoverOpacity: data.visual["hover-opacity"]
    readonly property real selectedOpacity: data.visual["selected-opacity"]
    readonly property real focusRingOpacity: data.visual["focus-ring-opacity"]
    readonly property real glyphIdleOpacity: data.visual["glyph-idle-opacity"]
    readonly property real inactiveGlyphOpacity: data.visual["inactive-glyph-opacity"]
    readonly property real dividerOpacity: data.visual["divider-opacity"]
    readonly property real focusBarOpacity: data.visual["focus-bar-opacity"]
    readonly property real blurStrength: data.visual["blur-strength"]
    readonly property color tileIdleSurface: data.visual["tile-idle-surface"]
    readonly property color tileHoverSurface: data.visual["tile-hover-surface"]
    readonly property color tileIdleBorder: data.visual["tile-idle-border"]
    readonly property color powerSurface: data.visual["power-surface"]
    readonly property int focusBorderWidth: data.visual["focus-border-width"]
    readonly property int focusBarWidth: data.visual["focus-bar-width"]
    readonly property int focusBarHeight: data.visual["focus-bar-height"]
    readonly property int nameGap: data.visual["name-gap"]
    readonly property int sectionGap: data.visual["section-gap"]
    readonly property int sectionSpacing: data.visual["section-spacing"]
    readonly property int gridHeadingGap: data.visual["grid-heading-gap"]
    readonly property int navAreaHeight: data.visual["nav-area-height"]
    readonly property int resultLabelWidth: data.visual["result-label-width"]
    readonly property int navIconGap: data.visual["nav-icon-gap"]
    readonly property int searchGlyphSize: data.visual["search-glyph-size"]
    readonly property int searchTextGap: data.visual["search-text-gap"]
    readonly property int searchFontOffset: data.visual["search-font-offset"]
    readonly property int headingFontOffset: data.visual["heading-font-offset"]
    readonly property int navIconOffset: data.visual["nav-icon-offset"]
    readonly property int blurMax: data.visual["blur-max"]
    readonly property int powerItemHeight: data.visual["power-item-height"]
    readonly property int powerItemRadius: data.visual["power-item-radius"]
    readonly property int powerItemGap: data.visual["power-item-gap"]
    readonly property int powerItemInset: data.visual["power-item-inset"]
    readonly property int powerItemPadding: data.visual["power-item-padding"]

    // Derived rhythm stays tied to the base metrics, as in Phase 7.
    readonly property int navGap: Math.max(6, Math.min(12, gridSpacing + 2))
    readonly property int navRadius: Math.max(6, Math.min(12, Math.round(cornerRadius * 0.5)))
    readonly property int navHeight: Math.max(28, Math.min(36, Math.round(searchHeight * 0.6)))
    readonly property int navMargin: Math.max(8, Math.min(16, Math.round(panelPadding / 2)))

    // Configurable grid metrics. `gridSpacing` remains the base spacing; the
    // axis overrides use zero to mean "inherit the base". Cell overrides are
    // caps, not forced sizes, so a small screen never produces overlapping or
    // clipped columns.
    readonly property int gridSpacing: data.appearance["grid-spacing"]
    readonly property int horizontalSpacing: data.appearance["horizontal-spacing"] > 0
        ? data.appearance["horizontal-spacing"] : gridSpacing
    readonly property int verticalSpacing: data.appearance["vertical-spacing"] > 0
        ? data.appearance["vertical-spacing"] : gridSpacing
    readonly property int tileRadius: Math.max(8, Math.min(14, Math.round(cornerRadius * 0.6)))
    readonly property int gridCellHeight: iconSize + 52
    readonly property int minimumCellHeight: iconSize + 2 * verticalSpacing + 34
    readonly property int cellHeightOverride: data.appearance["cell-height"]
    readonly property int effectiveCellHeight: cellHeightOverride > 0
        ? Math.max(cellHeightOverride, minimumCellHeight)
        : Math.max(gridCellHeight, minimumCellHeight)
    readonly property int cellWidthOverride: data.appearance["cell-width"]
    readonly property bool blurEnabled: data.background.blur
    readonly property real backgroundOpacity: data.background.opacity
    readonly property int panelWidth: data.window.width
    // The configured window height is the base for the default grid. Auto mode
    // adds or removes one effective cell per row change, so the panel grows for
    // four rows without changing the meaning of an explicit window.height.
    readonly property bool autoHeight: data.window["auto-height"]
    readonly property int defaultRows: 3
    readonly property int configuredRows: data.content.rows
    readonly property int panelHeight: {
        if (!autoHeight)
            return data.window.height;
        const adjusted = data.window.height
            + (configuredRows - defaultRows) * effectiveCellHeight;
        return Math.max(360, Math.min(1080, adjusted));
    }
    readonly property int panelTopMargin: data.window["top-margin"]
    readonly property int columns: data.content.columns
    readonly property int minimumCellWidth: Math.max(72,
        iconSize + 2 * horizontalSpacing + 16)
    readonly property int effectiveColumns: Math.max(1, Math.min(columns,
        Math.floor((panelWidth - 2 * panelPadding) / minimumCellWidth)))
    readonly property int maxResults: data.content["max-results"]
    readonly property int maxVisible: data.content["max-visible"]
    readonly property int effectiveMaxVisible: Math.min(
        maxVisible > 0 ? maxVisible : configuredRows * effectiveColumns,
        configuredRows * effectiveColumns)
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
            + " borderColor=" + root.borderColor
            + " borderWidth=" + root.borderWidth
            + " padding=" + root.panelPadding
            + " searchHeight=" + root.searchHeight
            + " font=" + root.fontFamily
            + " animation=" + root.animationDuration
            + " iconSize=" + root.iconSize
            + " spacing=" + root.gridSpacing
            + " hSpacing=" + root.horizontalSpacing
            + " vSpacing=" + root.verticalSpacing
            + " tileRadius=" + root.tileRadius
            + " cellHeight=" + root.gridCellHeight
            + " effectiveCellHeight=" + root.effectiveCellHeight
            + " cellWidth=" + root.cellWidthOverride
            + " blur=" + root.blurEnabled
            + " opacity=" + root.backgroundOpacity
            + " panel=" + root.panelWidth + "x" + root.panelHeight
            + " configuredPanel=" + root.panelWidth + "x" + data.window.height
            + " autoHeight=" + root.autoHeight
            + " top=" + root.panelTopMargin
            + " columns=" + root.columns
            + " effectiveColumns=" + root.effectiveColumns
            + " rows=" + root.configuredRows
            + " maxVisible=" + root.maxVisible
            + " effectiveMaxVisible=" + root.effectiveMaxVisible
            + " maxResults=" + root.maxResults
            + " views=" + root.views.join(",")
            + " bottom=" + root.bottomActions.join(",")
            + " power=" + root.powerEnabled
            + " powerActions=" + root.powerActions.join(",")
            + " navGap=" + root.navGap
            + " navRadius=" + root.navRadius
            + " navHeight=" + root.navHeight
            + " navMargin=" + root.navMargin
            + " idleOpacity=" + root.idleOpacity
            + " hoverOpacity=" + root.hoverOpacity
            + " selectedOpacity=" + root.selectedOpacity
            + " dividerOpacity=" + root.dividerOpacity
            + " tileIdle=" + root.tileIdleSurface
            + " tileHover=" + root.tileHoverSurface
            + " tileIdleBorder=" + root.tileIdleBorder
            + " powerSurface=" + root.powerSurface
            + " focusBar=" + root.focusBarWidth + "x" + root.focusBarHeight
            + " resultsFadeFrom=" + root.resultsFadeFrom
            + " tileFadeFrom=" + root.tileFadeFrom
            + " tileSelectedOpacity=" + root.tileSelectedOpacity
            + " inputSurfaceOpacity=" + root.inputSurfaceOpacity
            + " mutedOpacity=" + root.mutedOpacity
            + " subtleOpacity=" + root.subtleOpacity
            + " focusRingOpacity=" + root.focusRingOpacity
            + " glyphIdleOpacity=" + root.glyphIdleOpacity
            + " inactiveGlyphOpacity=" + root.inactiveGlyphOpacity
            + " focusBarOpacity=" + root.focusBarOpacity
            + " blurStrength=" + root.blurStrength
            + " blurMax=" + root.blurMax
            + " focusBorderWidth=" + root.focusBorderWidth
            + " focusBarWidth=" + root.focusBarWidth
            + " focusBarHeight=" + root.focusBarHeight
            + " nameGap=" + root.nameGap
            + " sectionGap=" + root.sectionGap
            + " sectionSpacing=" + root.sectionSpacing
            + " gridHeadingGap=" + root.gridHeadingGap
            + " navAreaHeight=" + root.navAreaHeight
            + " resultLabelWidth=" + root.resultLabelWidth
            + " navIconGap=" + root.navIconGap
            + " searchGlyphSize=" + root.searchGlyphSize
            + " searchTextGap=" + root.searchTextGap
            + " searchFontOffset=" + root.searchFontOffset
            + " headingFontOffset=" + root.headingFontOffset
            + " navIconOffset=" + root.navIconOffset
            + " powerItemHeight=" + root.powerItemHeight
            + " powerItemRadius=" + root.powerItemRadius
            + " powerItemGap=" + root.powerItemGap
            + " powerItemInset=" + root.powerItemInset
            + " powerItemPadding=" + root.powerItemPadding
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

    // Session-wide UI tokens. This bridge is independent of config.launcher:
    // the daemon serves config.ui, so the values hot-reload through the same
    // snapshot + watch transport as app configuration.
    Loader {
        id: uiLoader
        active: root.selectorResolved && root.source === "sessiond"
        sourceComponent: Component {
            SessionConfig {
                canonicalNamespace: "config.ui"
                localPath: ({
                    accent: "accent",
                    foreground: "foreground",
                    muted: "muted",
                    background: "background",
                    border: "border"
                })
                defaults: ({})
                onConfigDataChanged: root.uiData = configData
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
