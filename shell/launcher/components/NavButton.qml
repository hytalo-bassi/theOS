import QtQuick
import qs.services

// Reusable navigation tile for the launcher bottom bar.
//
// The icon is a direct FiraCode Nerd Font glyph rather than a theme-icon path.
// The rounded subtle surface, shared design tokens, label, and one explicit
// click path remain the common part used by every bottom action.
Item {
    id: root

    required property string action
    property string label: root.action
    // Semantic name kept for diagnostics; the rendered glyph is `glyph`.
    property string iconName: ""
    property string glyph: ""
    property bool active: false

    readonly property bool hovered: mouse.containsMouse
    readonly property int iconSize: Math.max(14, Math.min(20,
        Math.round(Config.fontSize + Config.navIconOffset)))
    readonly property int radius: Config.navRadius
    readonly property string surfaceColor: root.active ? Config.accentColor : Config.foregroundColor
    // Active uses a low-opacity accent wash; hover/idle use a neutral wash.
    // No border is drawn, so the active state stays subtle inside the popup.
    readonly property real surfaceOpacity: root.active ? Config.selectedOpacity
        : (root.hovered ? Config.hoverOpacity : Config.idleOpacity)
    readonly property string textColor: root.active ? Config.accentColor : Config.foregroundColor
    readonly property string glyphFont: icon.fontFamily

    signal clicked()

    // Diagnostic-only report used by criterion verification. It mirrors the
    // rendered bindings without adding another input or icon path.
    function report(): string {
        return "action=" + root.action
            + ",label=" + root.label
            + ",icon=" + root.iconName
            + ",iconReady=" + icon.glyphReady
            + ",glyph=" + icon.codePoint()
            + ",glyphFont=" + icon.fontFamily.replace(/ /g, "-")
            + ",glyphSize=" + icon.pixelSize
            + ",glyphWeight=" + icon.fontWeight
            + ",glyphReady=" + icon.glyphReady
            + ",glyphX=" + Math.round(icon.mapToItem(root, 0, 0).x)
            + ",glyphY=" + Math.round(icon.mapToItem(root, 0, 0).y)
            + ",glyphWidth=" + Math.round(icon.width)
            + ",glyphHeight=" + Math.round(icon.height)
            + ",active=" + root.active
            + ",hovered=" + root.hovered
            + ",surface=" + root.surfaceColor
            + ",surfaceOpacity=" + root.surfaceOpacity
            + ",textColor=" + root.textColor
            + ",radius=" + root.radius
            + ",iconSize=" + root.iconSize
            + ",iconGap=" + Config.navIconGap
            + ",inactiveOpacity=" + Config.inactiveGlyphOpacity
            + ",width=" + Math.round(root.width)
            + ",height=" + Math.round(root.height);
    }

    Rectangle {
        id: surface
        anchors.fill: parent
        radius: root.radius
        color: root.surfaceColor
        opacity: root.surfaceOpacity
    }

    Row {
        anchors.centerIn: parent
        spacing: Config.navIconGap

        NerdGlyph {
            id: icon
            width: root.iconSize
            height: root.iconSize
            glyph: root.glyph
            pixelSize: root.iconSize
            color: root.textColor
        }

        Text {
            id: labelText
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, root.width - root.iconSize - 22)
            text: root.label
            color: root.textColor
            opacity: root.active ? 1 : Config.inactiveGlyphOpacity
            elide: Text.ElideRight
            maximumLineCount: 1
            wrapMode: Text.NoWrap
            font.family: Config.fontFamily
            font.pixelSize: Config.fontSize
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}