import Quickshell
import QtQuick

Item {
    id: root

    // ── API ───────────────────────────────────────────────────────────
    // Whatever you declare inside Tooltip { } becomes the content.
    default property Component content

    property Item target: parent            // item that triggers the tooltip
    property bool enabled: true

    property int   margin:       15         // gap between target and tooltip
    property int   edgeMargin:   4          // min distance to the window edges
    property int   slide:        10
    property int   padX:         10
    property int   padY:         5
    property int   radius:       8
    property color background:   "#202020"

    property int   hoverDelay:   400
    property int   animDuration: 300
    property int   animEasing:   Easing.OutCubic

    readonly property bool shown: _shown

    // ── Internals ─────────────────────────────────────────────────────
    property bool _shown: false
    property real _progress: _shown ? 1 : 0
    Behavior on _progress {
        NumberAnimation { duration: root.animDuration; easing.type: root.animEasing }
    }

    anchors.fill: parent
    
    HoverHandler {
        id: hover
        enabled: root.enabled
        onHoveredChanged: if (!hovered) root._shown = false
    }

    Timer {
        interval: root.hoverDelay
        running: hover.hovered && root.enabled && !root._shown
        onTriggered: root._shown = true
    }

    LazyLoader {
        active: root._shown || root._progress > 0

        PopupWindow {
            id: popup

            visible: true
            color: "transparent"
            mask: Region {}                 // input-transparent: never steals hover/clicks

            anchor.window: root.target.QsWindow.window
            anchor.edges: Edges.Bottom | Edges.Left
            anchor.gravity: Edges.Bottom | Edges.Right
            anchor.onAnchoring: {
                const win = root.target.QsWindow.window;
                const pos = win.contentItem.mapFromItem(root.target, 0, 0);

                const centered = pos.x + (root.target.width - implicitWidth) / 2;
                const maxX = win.width - implicitWidth - root.edgeMargin;
                const x = Math.max(root.edgeMargin, Math.min(centered, maxX));

                anchor.rect = Qt.rect(x, pos.y + root.margin - root.slide, 1, root.target.height);
            }

            implicitWidth: card.width
            implicitHeight: card.height + root.slide

            Rectangle {
                id: card
                width: body.implicitWidth + root.padX * 2
                height: body.implicitHeight + root.padY * 2
                color: root.background
                radius: root.radius

                opacity: root._progress
                y: root.slide * root._progress

                Loader {
                    id: body
                    x: root.padX
                    y: root.padY
                    sourceComponent: root.content
                }
            }
        }
    }
}
