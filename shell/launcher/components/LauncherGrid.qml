import QtQuick
import qs.services

// Primary application grid.
//
// A fixed set of viewport delegates is kept alive for the lifetime of the
// content object. Hiding the window only unmaps it; unlike GridView, this does
// not destroy and recreate visible items (and therefore does not trigger a new
// round of icon status events) on every activation. Only the first `capacity()`
// results are represented, so a large catalog does not create a delegate per
// application.
Item {
    id: root

    // First result represented by the viewport. Arrow/page navigation advances
    // this window when the selection moves outside it.
    property int offset: 0
    property var visibleEntries: []

    function capacity() {
        const cellHeight = Config.iconSize + 56;
        const rows = Math.max(1, Math.floor(gridArea.height / cellHeight));
        return Math.max(Config.columns * rows, Config.columns * 2);
    }

    function refreshVisible() {
        const count = Catalog.results.length;
        const limit = Math.min(count, capacity());
        const maxOffset = Math.max(0, count - limit);
        if (root.offset > maxOffset)
            root.offset = maxOffset;
        const slice = [];
        for (let i = 0; i < limit; i++)
            slice.push({ index: root.offset + i, entry: Catalog.results[root.offset + i] });
        root.visibleEntries = slice;
    }

    function ensureVisible(index) {
        const limit = capacity();
        let next = root.offset;
        if (index < next)
            next = index;
        else if (limit > 0 && index >= next + limit)
            next = index - limit + 1;
        if (next !== root.offset) {
            root.offset = Math.max(0, next);
            root.refreshVisible();
        }
    }

    Text {
        id: heading
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.top: parent.top
        anchors.topMargin: 8
        text: "All applications"
        color: Config.accentColor
        font.pixelSize: Config.fontSize + 1
        font.bold: true
    }

    Item {
        id: gridArea
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: heading.bottom
        anchors.topMargin: 8
        anchors.bottom: parent.bottom
        clip: true

        readonly property real cellWidth: width / Math.max(1, Config.columns)
        readonly property real cellHeight: Config.iconSize + 56

        Repeater {
            model: root.visibleEntries

            delegate: AppDelegate {
                entry: modelData.entry
                itemIndex: modelData.index
                width: gridArea.cellWidth
                height: gridArea.cellHeight
                x: ((modelData.index - root.offset) % Math.max(1, Config.columns))
                    * gridArea.cellWidth
                y: Math.floor((modelData.index - root.offset) / Math.max(1, Config.columns))
                    * gridArea.cellHeight
            }
        }
    }

    Connections {
        target: Catalog
        function onResultsChanged() { root.refreshVisible(); }
    }

    Connections {
        target: Controller
        function onSelectedChanged() { root.ensureVisible(Controller.selected); }
    }

    Connections {
        target: Config
        function onColumnsChanged() { root.refreshVisible(); }
        function onIconSizeChanged() { root.refreshVisible(); }
    }

    Component.onCompleted: root.refreshVisible()
}
