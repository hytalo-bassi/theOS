import QtQuick
import qs.services

// Bottom action area. Its contents come from configuration, and every button
// switches the same view state used by keyboard navigation and IPC. Power is
// only an entry here; its actions remain in the independent PowerView.
Item {
    id: bar

    readonly property var actions: Config.bottomActions
    readonly property int gap: Config.navGap
    readonly property int margin: Config.navMargin
    readonly property int buttonHeight: Config.navHeight
    readonly property real buttonWidth: Math.max(88, Math.min(152,
        (bar.width - 2 * bar.margin - 96 - bar.gap * 4)
        / Math.max(1, buttons.count)))

    function labelFor(action: string): string {
        switch (action) {
        case "all": return "All Applications";
        case "favorites": return "Favorites";
        case "recent": return "Recent";
        case "power": return "Power";
        default: return action;
        }
    }

    function iconFor(action: string): string {
        switch (action) {
        case "all": return "view-grid";
        case "favorites": return "star";
        case "recent": return "view-history";
        case "power": return "system-shutdown";
        default: return "";
        }
    }

    // Direct FiraCode Nerd Font code points. Surrogate pairs are used because
    // all four glyphs live above the BMP; NerdGlyph reports the decoded code
    // point for verification.
    function glyphFor(action: string): string {
        switch (action) {
        case "all": return String.fromCharCode(0xDB81, 0xDD70); // nf-md-view-grid U+F0570
        case "favorites": return String.fromCharCode(0xDB81, 0xDCCE); // nf-md-star U+F04CE
        case "recent": return String.fromCharCode(0xDB80, 0xDEDA); // nf-md-history U+F02DA
        case "power": return String.fromCharCode(0xDB81, 0xDC25); // nf-md-power U+F0425
        default: return "";
        }
    }

    // Diagnostic-only report used by criterion verification. It mirrors the
    // live navigation geometry, mappings, surfaces, and active view.
    function report(): string {
        const parts = [];
        for (let i = 0; i < buttons.count; i++)
            parts.push(buttons.itemAt(i).report());
        return "entries=" + Config.bottomActions.join(",")
            + " count=" + buttons.count
            + " accent=" + Config.accentColor
            + " glyphFont=" + (buttons.count > 0
                ? buttons.itemAt(0).glyphFont.replace(/ /g, "-") : "-")
            + " activeSurfaceOpacity=" + (buttons.count > 0 ? buttons.itemAt(0).surfaceOpacity : 0)
            + " active=" + Controller.view
            + " spacing=" + bar.gap
            + " margin=" + bar.margin
            + " buttonWidth=" + Math.round(bar.buttonWidth)
            + " buttonHeight=" + bar.buttonHeight
            + " areaHeight=" + Math.round(bar.height)
            + " resultWidth=" + resultLabel.width
            + " results=" + Controller.selectionCount
            + " buttons=" + parts.join("|");
    }

    Row {
        id: navRow
        anchors.left: parent.left
        anchors.leftMargin: bar.margin
        anchors.verticalCenter: parent.verticalCenter
        spacing: bar.gap

        Repeater {
            id: buttons
            model: bar.actions

            // Keep the model role in an inline wrapper: Quickshell does not
            // inject Repeater roles into an external component's own scope.
            delegate: Item {
                id: wrapper
                width: bar.buttonWidth
                height: bar.buttonHeight

                readonly property string navAction: modelData
                property alias surfaceOpacity: tile.surfaceOpacity
                property alias glyphFont: tile.glyphFont
                function report(): string { return tile.report(); }

                NavButton {
                    id: tile
                    anchors.fill: parent
                    action: wrapper.navAction
                    label: bar.labelFor(wrapper.navAction)
                    iconName: bar.iconFor(wrapper.navAction)
                    glyph: bar.glyphFor(wrapper.navAction)
                    active: wrapper.navAction === Controller.view
                    onClicked: Controller.setView(wrapper.navAction)
                }
            }
        }
    }

    Text {
        id: resultLabel
        anchors.right: parent.right
        anchors.rightMargin: bar.margin
        anchors.verticalCenter: parent.verticalCenter
        width: Config.resultLabelWidth
        horizontalAlignment: Text.AlignRight
        text: Controller.selectionCount + " results"
        color: Config.foregroundColor
        opacity: Config.subtleOpacity
        font.family: Config.fontFamily
        font.pixelSize: Config.fontSize
    }
}
