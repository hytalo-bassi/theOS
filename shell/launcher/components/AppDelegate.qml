import QtQuick
import Quickshell
import qs.services

// One application cell. Icons are resolved to a path but decoded only by this
// visible Image with asynchronous=true; there is no eager icon preloading. The
// item is created once by the fixed viewport and reused while the launcher is
// hidden and shown.
Item {
    id: root

    property var entry
    property int itemIndex: 0

    readonly property bool selected: itemIndex === Controller.selected
    readonly property bool hovered: mouse.containsMouse
    readonly property bool keyboardFocused: selected && Controller.selectionSource === "keyboard"
    readonly property int nameGap: Config.nameGap
    readonly property bool appearAnimationActive: appearAnimation.running

    // Reused delegates fade in when a query or page replaces their entry. This
    // is a single bounded transition per change, never a continuous loop.
    NumberAnimation {
        id: appearAnimation
        target: root
        property: "opacity"
        from: Config.tileFadeFrom
        to: 1
        duration: Config.animationDuration
        easing.type: Easing.OutCubic
    }

    onEntryChanged: {
        if (Controller.visible && Config.animationDuration > 0)
            appearAnimation.restart();
    }

    width: 100
    height: 100

    // Diagnostic-only report used by criterion verification. It mirrors the
    // rendered bindings without adding another input or icon path.
    function delegateReport(): string {
        return "index=" + itemIndex
            + " name=" + (root.entry?.name || root.entry?.id || "-")
            + " selected=" + selected
            + " hovered=" + hovered
            + " keyboardFocus=" + keyboardFocused
            + " icon=" + icon.visible
            + " iconAsync=" + icon.asynchronous
            + " iconReady=" + (icon.status === Image.Ready)
            + " iconSize=" + Math.round(iconArea.width)
            + " nameGap=" + root.nameGap
            + " hSpacing=" + Config.horizontalSpacing
            + " vSpacing=" + Config.verticalSpacing
            + " nameAlign=" + (name.horizontalAlignment === Text.AlignHCenter)
            + " nameElide=" + (name.elide === Text.ElideRight)
            + " nameLines=" + name.maximumLineCount
            + " tileRadius=" + tile.radius
            + " baseSurface=" + tile.color
            + " hoverSurface=" + Config.tileHoverSurface
            + " accentSurface=" + Config.accentColor
            + " accentOpacity=" + selectionOverlay.opacity
            + " borderWidth=" + tile.border.width
            + " borderColor=" + tile.border.color
            + " selectedOpacity=" + selectionOverlay.opacity
            + " fadeFrom=" + Config.tileFadeFrom
            + " inactiveOpacity=" + Config.inactiveGlyphOpacity
            + " focusBar=" + focusBar.opacity;
    }

    Rectangle {
        id: tile
        anchors.fill: parent
        anchors.leftMargin: Config.horizontalSpacing
        anchors.rightMargin: Config.horizontalSpacing
        anchors.topMargin: Config.verticalSpacing
        anchors.bottomMargin: Config.verticalSpacing
        radius: Config.tileRadius
        color: hovered && !selected ? Config.tileHoverSurface : Config.tileIdleSurface
        border.width: selected || hovered ? Config.focusBorderWidth : 0
        border.color: selected ? Config.accentColor : Config.tileIdleBorder
    }

    // A low-opacity accent wash, kept inside the border, gives the selected
    // tile its state without turning it into a large bright block.
    Rectangle {
        id: selectionOverlay
        anchors.fill: parent
        anchors.leftMargin: Config.horizontalSpacing + Config.focusBorderWidth
        anchors.rightMargin: Config.horizontalSpacing + Config.focusBorderWidth
        anchors.topMargin: Config.verticalSpacing + Config.focusBorderWidth
        anchors.bottomMargin: Config.verticalSpacing + Config.focusBorderWidth
        radius: Math.max(0, Config.tileRadius - Config.focusBorderWidth)
        color: Config.accentColor
        opacity: root.selected ? Config.tileSelectedOpacity : 0
        visible: opacity > 0
    }

    Item {
        id: iconArea
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Config.verticalSpacing + 4
        width: Config.iconSize
        height: Config.iconSize

        Image {
            id: icon
            anchors.fill: parent
            asynchronous: true
            cache: true
            fillMode: Image.PreserveAspectFit
            source: {
                const name = root.entry?.icon || "";
                return name ? Quickshell.iconPath(name) : "";
            }
            visible: status === Image.Ready

            onStatusChanged: {
                if (status === Image.Ready)
                    Stats.noteIcon(icon.source, false);
                else if (status === Image.Error)
                    Stats.noteIcon(icon.source, true);
            }
        }

        Text {
            anchors.centerIn: parent
            visible: !icon.visible
            text: String(root.entry?.name || root.entry?.id || "?")
                .slice(0, 1).toUpperCase()
            color: Config.accentColor
            font.family: Config.fontFamily
            font.pixelSize: Math.max(14, Config.iconSize / 2)
            font.bold: true
        }
    }

    Text {
        id: name
        anchors.top: iconArea.bottom
        anchors.topMargin: root.nameGap
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Config.horizontalSpacing + 4
        anchors.rightMargin: Config.horizontalSpacing + 4
        height: 18
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        maximumLineCount: 1
        wrapMode: Text.NoWrap
        color: root.selected ? Config.accentColor : Config.foregroundColor
        opacity: root.selected ? 1 : Config.inactiveGlyphOpacity
        font.family: Config.fontFamily
        font.pixelSize: Config.fontSize
        text: root.entry?.name || root.entry?.id || ""
    }

    // A thin underline distinguishes keyboard navigation from pointer hover;
    // it shares the accent colour and stays inside the tile's rounded surface.
    Rectangle {
        id: focusBar
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Config.verticalSpacing + 3
        width: Config.focusBarWidth
        height: Config.focusBarHeight
        radius: Math.max(1, Math.round(Config.focusBarHeight / 2))
        color: Config.accentColor
        opacity: root.keyboardFocused ? Config.focusBarOpacity : 0
        visible: opacity > 0
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        // Hover writes the same authoritative selection used by keys, wheel,
        // and IPC. Leaving the tile does not clear it, so keyboard navigation
        // resumes from the last pointer-selected application.
        onEntered: Controller.select(itemIndex, "pointer")
        onClicked: {
            Controller.select(itemIndex, "pointer");
            Controller.launchSelected();
        }
    }

    Component.onCompleted: Stats.delegateCreations += 1
}
