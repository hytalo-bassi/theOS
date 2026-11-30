import QtQuick
import QtQuick.Shapes
import qs.services

// Keyboard-first query input. All navigation keys are routed through the same
// Controller.handleKey() path used by IPC, so the two paths cannot diverge.
// The visual treatment is a floating-panel input: a vector search glyph, a
// subtle surface, and accent-coloured focus feedback rather than a GTK-like
// permanent blue entry border.
FocusScope {
    id: root

    // Inner inset is derived from the panel's shared padding so the field
    // keeps the same rhythm as the rest of the popup at any density.
    readonly property int innerPadding: Math.round(Config.panelPadding * 0.7)

    function focusInput() { input.forceActiveFocus(); }
    function blurInput() {
        input.focus = false;
        root.focus = false;
    }

    // Diagnostic-only report used by criterion verification. It does not
    // participate in input handling or search.
    function searchReport(): string {
        return "height=" + Math.round(root.height)
            + " radius=" + Math.round(surface.radius)
            + " focused=" + input.activeFocus
            + " icon=" + glyph.visible
            + " placeholder=" + (placeholder.visible ? placeholder.text : "-")
            + " text=" + (input.text.length > 0 ? input.text : "-")
            + " font=" + input.font.family
            + " size=" + input.font.pixelSize
            + " surface=" + surface.color
            + " border=" + surface.border.color
            + " padding=" + root.innerPadding
            + " surfaceOpacity=" + surface.opacity
            + " borderWidth=" + surface.border.width
            + " glyphSize=" + Math.round(glyph.width)
            + " textGap=" + Config.searchTextGap
            + " fontOffset=" + Config.searchFontOffset;
    }

    // Soft outer ring: only rendered while the input owns focus. It is a plain
    // shape, not a timer or animation, so it adds nothing to activation work.
    Rectangle {
        anchors.fill: parent
        anchors.margins: -Config.focusBorderWidth * 2
        radius: surface.radius + Config.focusBorderWidth * 2
        color: "transparent"
        border.width: Config.focusBorderWidth
        border.color: Config.accentColor
        opacity: input.activeFocus ? Config.focusRingOpacity : 0
        visible: opacity > 0
    }

    Rectangle {
        id: surface
        anchors.fill: parent
        radius: Math.max(8, Math.min(Config.cornerRadius, 16))
        // Slightly lifted from the panel so the primary input reads as a
        // distinct surface without looking like a separate window.
        color: Qt.lighter(Config.backgroundColor, 1.18)
        opacity: Config.inputSurfaceOpacity
        border.width: Config.focusBorderWidth
        border.color: input.activeFocus ? Config.accentColor : Config.borderColor
    }

    Shape {
        id: glyph
        anchors.left: parent.left
        anchors.leftMargin: root.innerPadding
        anchors.verticalCenter: parent.verticalCenter
        width: Config.searchGlyphSize
        height: Config.searchGlyphSize
        antialiasing: true
        opacity: input.activeFocus ? 1 : Config.glyphIdleOpacity

        ShapePath {
            strokeColor: input.activeFocus ? Config.accentColor : Config.foregroundColor
            strokeWidth: 1.6
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap

            PathAngleArc {
                centerX: 7.2
                centerY: 7.2
                radiusX: 5.2
                radiusY: 5.2
                startAngle: 0
                sweepAngle: 360
            }
        }

        ShapePath {
            strokeColor: input.activeFocus ? Config.accentColor : Config.foregroundColor
            strokeWidth: 1.6
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            startX: 11
            startY: 11

            PathLine { x: 15.6; y: 15.6 }
        }
    }

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: root.innerPadding + glyph.width + Config.searchTextGap
        anchors.rightMargin: root.innerPadding
        verticalAlignment: TextInput.AlignVCenter
        color: Config.foregroundColor
        font.family: Config.fontFamily
        font.pixelSize: Config.fontSize + Config.searchFontOffset
        font.weight: Font.Medium
        selectByMouse: true
        maximumLength: 128

        onTextChanged: Controller.setQuery(text)
        onActiveFocusChanged: Controller.searchFocused = input.activeFocus

        Keys.onPressed: event => {
            const name = Controller.keyFromQt(event.key);
            if (name) {
                Controller.handleKey(name);
                event.accepted = true;
            }
        }

        Connections {
            target: Controller
            function onQueryChanged() {
                if (input.text !== Controller.query)
                    input.text = Controller.query;
            }
            function onSearchBlurRequested() { root.blurInput(); }
        }
    }

    Text {
        id: placeholder
        anchors.left: input.left
        anchors.verticalCenter: parent.verticalCenter
        visible: input.text.length === 0
        text: "Search applications..."
        color: Config.foregroundColor
        opacity: Config.mutedOpacity
        font.family: Config.fontFamily
        font.pixelSize: Config.fontSize + Config.searchFontOffset
    }
}
