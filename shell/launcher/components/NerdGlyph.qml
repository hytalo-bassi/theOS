import QtQuick
import qs.services

// Small reusable Nerd Font glyph renderer.
//
// Launcher chrome uses direct glyph strings from the configured FiraCode Nerd
// Font, matching the topbar's direct-glyph approach. This wrapper only gives
// those glyphs one size, weight, alignment, and diagnostic surface; it does not
// create an icon path or decode an image.
Item {
    id: root

    property string glyph: ""
    property int pixelSize: Config.fontSize
    property color color: Config.foregroundColor

    readonly property string fontFamily: Config.fontFamily
    readonly property int fontWeight: Font.Medium
    readonly property bool glyphReady: root.glyph.length > 0

    function codePoint(): string {
        if (!root.glyph || root.glyph.length === 0)
            return "none";
        const first = root.glyph.charCodeAt(0);
        let code = first;
        if (first >= 0xD800 && first <= 0xDBFF && root.glyph.length > 1)
            code = 0x10000 + ((first - 0xD800) << 10)
                + (root.glyph.charCodeAt(1) - 0xDC00);
        const hex = code.toString(16).toUpperCase();
        return "U+" + ("00000" + hex).slice(-5);
    }

    // Diagnostic-only report mirroring the rendered Text properties.
    function report(): string {
        return "code=" + root.codePoint()
            + " font=" + glyph.font.family
            + " size=" + glyph.font.pixelSize
            + " weight=" + glyph.font.weight
            + " ready=" + root.glyphReady
            + " width=" + Math.round(glyph.width)
            + " height=" + Math.round(glyph.height);
    }

    Text {
        id: glyph
        anchors.fill: parent
        text: root.glyph
        color: root.color
        font.family: Config.fontFamily
        font.pixelSize: root.pixelSize
        font.weight: Font.Medium
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
}