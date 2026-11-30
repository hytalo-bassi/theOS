import QtQuick
import qs.services

// Primary application grid.
//
// A fixed set of viewport delegates is kept alive for the lifetime of the
// content object. Hiding the window only unmaps it; unlike GridView, this does
// not destroy and recreate visible items (and therefore does not trigger a new
// round of icon status events) on every activation. Only the bounded visible
// slice is represented, so a large catalog does not create a delegate per
// application.
Item {
    id: root

    // First result represented by the viewport. Arrow/page navigation advances
    // this window when the selection moves outside it.
    property int offset: 0
    // The Repeater model is a fixed set of slots updated in place. A layout-only
    // config change must reposition existing delegates, not recreate them or
    // reload icons, so the model itself is never replaced. Only stable scalar
    // roles live here; entries are resolved from Catalog by index so role types
    // never change. `resultVersion` makes same-index result replacements update
    // the reused delegate's entry binding.
    property int resultVersion: 0
    readonly property int visibleCount: Math.min(Catalog.results.length, capacity())
    ListModel { id: viewportModel }

    function visibleRows() {
        const available = Math.floor(gridArea.height
            / Math.max(1, Config.effectiveCellHeight));
        return Math.max(1, Math.min(Config.configuredRows, available));
    }

    function capacity() {
        const cells = Math.max(1, Config.effectiveColumns) * visibleRows();
        return Math.max(1, Math.min(Config.effectiveMaxVisible, cells));
    }

    function ensureModelSlots() {
        // Create slots only for the current bounded catalog slice. Configured
        // rows/columns can change which slots are visible without changing the
        // slot count, so a visual reload never recreates delegates.
        const slots = Math.min(Catalog.results.length, Config.effectiveMaxVisible);
        while (viewportModel.count < slots)
            viewportModel.append({ entryIndex: -1, visible: false, resultVersion: 0 });
        while (viewportModel.count > slots)
            viewportModel.remove(viewportModel.count - 1);
    }

    function refreshVisible() {
        ensureModelSlots();
        const count = Catalog.results.length;
        const limit = Math.min(count, capacity());
        const maxOffset = Math.max(0, count - limit);
        if (root.offset > maxOffset)
            root.offset = maxOffset;
        for (let i = 0; i < viewportModel.count; i++) {
            const active = i < limit;
            const index = active ? root.offset + i : -1;
            const current = viewportModel.get(i);
            if (current.entryIndex !== index || current.visible !== active
                || current.resultVersion !== root.resultVersion)
                viewportModel.set(i, {
                    entryIndex: index,
                    visible: active,
                    resultVersion: root.resultVersion
                });
        }
    }

    function ensureVisible(index) {
        const limit = Math.max(1, capacity());
        // Page by full viewport so a boundary crossing starts with the first
        // unseen entry instead of repeating the previous page's tail.
        const next = Math.floor(index / limit) * limit;
        const clamped = Math.max(0, Math.min(next, Math.max(0, Catalog.results.length - limit)));
        if (clamped !== root.offset) {
            root.offset = clamped;
            root.refreshVisible();
        }
    }

    // Diagnostic-only report used by criterion verification. It reads the same
    // live properties that drive layout and selection; it does not alter them.
    function gridReport(): string {
        const selectedOffset = Controller.selected - root.offset;
        const selectedItem = selectedOffset >= 0 && selectedOffset < viewport.count
            ? viewport.itemAt(selectedOffset)
            : null;
        const selected = selectedItem ? selectedItem.delegateReport() : "none";
        const lastItem = root.visibleCount > 0
            ? viewport.itemAt(Math.min(root.visibleCount, viewport.count) - 1) : null;
        return "columns=" + Config.columns
            + " effectiveColumns=" + Config.effectiveColumns
            + " configuredRows=" + Config.configuredRows
            + " rows=" + root.visibleRows()
            + " cellWidth=" + Math.round(gridArea.cellWidth)
            + " cellHeight=" + Config.effectiveCellHeight
            + " spacing=" + Config.gridSpacing
            + " hSpacing=" + Config.horizontalSpacing
            + " vSpacing=" + Config.verticalSpacing
            + " cellWidthOverride=" + Config.cellWidthOverride
            + " cellHeightOverride=" + Config.cellHeightOverride
            + " maxVisible=" + Config.maxVisible
            + " effectiveMaxVisible=" + Config.effectiveMaxVisible
            + " autoHeight=" + Config.autoHeight
            + " gridOffset=" + Math.round(gridArea.gridOffset)
            + " gridWidth=" + Math.round(gridArea.width)
            + " lastTileRight=" + (lastItem
                ? Math.round(lastItem.x + lastItem.width) : 0)
            + " tileRadius=" + Config.tileRadius
            + " iconSize=" + Config.iconSize
            + " delegates=" + viewport.count
            + " visible=" + root.visibleCount
            + " capacity=" + root.capacity()
            + " entries=" + Catalog.results.length
            + " page=" + root.offset
            + " firstIndex=" + (root.visibleCount > 0 ? viewportModel.get(0).entryIndex : -1)
            + " selected=" + Controller.selected
            + " selectionSource=" + Controller.selectionSource
            + " selectedTile=" + selected;
    }

    Text {
        id: heading
        anchors.left: parent.left
        anchors.leftMargin: Config.sectionGap
        anchors.top: parent.top
        anchors.topMargin: Config.gridHeadingGap
        text: "All applications"
        color: Config.accentColor
        font.family: Config.fontFamily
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

        // The content area gets its final height after the first layout pass.
        // Refresh once geometry settles so the bounded slice uses the real
        // capacity instead of an early estimate. The visible guard keeps a
        // hidden launcher from rebuilding tiles when the window is clamped.
        onHeightChanged: {
            if (Controller.visible && height > 0)
                root.refreshVisible();
        }

        readonly property real cellWidth: {
            const autoWidth = width / Math.max(1, Config.effectiveColumns);
            return Config.cellWidthOverride > 0
                ? Math.min(autoWidth, Config.cellWidthOverride)
                : autoWidth;
        }
        readonly property real cellHeight: Config.effectiveCellHeight
        readonly property real gridOffset: Math.max(0,
            (width - cellWidth * Config.effectiveColumns) / 2)

        Repeater {
            id: viewport
            model: viewportModel

            delegate: AppDelegate {
                visible: model.visible
                entry: model.resultVersion >= 0
                    && model.entryIndex >= 0
                    && model.entryIndex < Catalog.results.length
                    ? Catalog.results[model.entryIndex] : undefined
                itemIndex: model.entryIndex
                width: gridArea.cellWidth
                height: gridArea.cellHeight
                x: gridArea.gridOffset
                    + ((model.entryIndex - root.offset) % Math.max(1, Config.effectiveColumns))
                    * gridArea.cellWidth
                y: Math.floor((model.entryIndex - root.offset)
                    / Math.max(1, Config.effectiveColumns)) * gridArea.cellHeight
            }
        }
    }

    Connections {
        target: Catalog
        function onResultsChanged() {
            root.resultVersion += 1;
            root.refreshVisible();
        }
    }

    Connections {
        target: Controller
        function onSelectedChanged() { root.ensureVisible(Controller.selected); }
    }

    Connections {
        target: Config
        function onColumnsChanged() { root.refreshVisible(); }
        function onEffectiveColumnsChanged() { root.refreshVisible(); }
        function onConfiguredRowsChanged() { root.refreshVisible(); }
        function onEffectiveMaxVisibleChanged() { root.refreshVisible(); }
        function onIconSizeChanged() { root.refreshVisible(); }
        function onCellWidthOverrideChanged() { root.refreshVisible(); }
        function onCellHeightOverrideChanged() { root.refreshVisible(); }
        function onHorizontalSpacingChanged() { root.refreshVisible(); }
        function onVerticalSpacingChanged() { root.refreshVisible(); }
    }

    Component.onCompleted: root.refreshVisible()
}
