import QtQuick
import qs.components
import qs.services

// Primary application grid.
//
// A fixed set of viewport delegates is kept alive for the lifetime of the
// content object. Hiding the window only unmaps it; unlike GridView, this does
// not destroy and recreate visible items (and therefore does not trigger a new
// round of icon status events) on every activation. Only the bounded visible
// slice is represented, so a large catalog does not create a delegate per
// application.
//
// The page is derived from Controller.selected and the measured capacity. The
// grid reports capacity upward and never stores a second page cursor.
Item {
    id: root

    // First result represented by the authoritative page. Kept as a read-only
    // mirror for layout bindings and diagnostics.
    readonly property int offset: Controller.pageStart
    // During a visible page slide the old page stays on screen until the exit
    // half finishes; this is the page the resident delegates are showing.
    // Owned visual state, not a binding: the derived page may change at the
    // start of a slide while the old slots remain on screen until the exit
    // half finishes. Component.onCompleted assigns the initial value, which
    // breaks any implicit binding.
    property int displayedPageStart: 0
    property bool pageTransitionActive: false
    property string pagePhase: "idle"
    property real pageSlideX: 0
    property real pageExitTarget: 0
    property real pageEnterFrom: 0
    property bool suppressPageAnimation: false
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

    function syncCapacity() {
        const value = root.capacity();
        if (Controller.gridCapacity === value)
            return;
        // A capacity change can move the selected index to another derived
        // page. Apply that immediately; only explicit page navigation slides.
        root.suppressPageAnimation = true;
        Controller.gridCapacity = value;
        root.suppressPageAnimation = false;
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
        root.syncCapacity();
        ensureModelSlots();
        const count = Catalog.results.length;
        const limit = Math.min(count, capacity());
        const maxOffset = Math.max(0, count - limit);
        const displayed = Math.max(0, Math.min(root.displayedPageStart, maxOffset));
        if (displayed !== root.displayedPageStart)
            root.displayedPageStart = displayed;
        for (let i = 0; i < viewportModel.count; i++) {
            const active = i < limit;
            const index = active ? root.displayedPageStart + i : -1;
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

    function applyPageStart() {
        // Immediate path used while hidden, with zero-duration animations, and
        // after an interrupted slide. No delegates are created or destroyed.
        // Use the authoritative selection and this grid's capacity: derived
        // Controller.pageStart can still be one notification behind when this
        // is called from the page-navigated signal.
        pageExit.stop();
        pageEnter.stop();
        const limit = Math.max(1, capacity());
        const start = Math.floor(Math.max(0, Controller.selected) / limit) * limit;
        const maxOffset = Math.max(0, Catalog.results.length - limit);
        root.displayedPageStart = Math.max(0, Math.min(start, maxOffset));
        root.pageSlideX = 0;
        root.pageTransitionActive = false;
        root.pagePhase = "idle";
        root.refreshVisible();
    }

    function beginPageTransition(direction: int) {
        if (!Controller.visible || Config.animationDuration <= 0
            || root.suppressPageAnimation || Controller.catalogChangeActive) {
            root.applyPageStart();
            return;
        }
        // A second page command settles the first slide before starting its
        // own bounded one-shot animation.
        if (root.pageTransitionActive)
            root.applyPageStart();
        const width = Math.max(1, gridArea.width);
        root.pageExitTarget = direction > 0 ? -width : width;
        root.pageEnterFrom = direction > 0 ? width : -width;
        root.pageSlideX = 0;
        root.pageTransitionActive = true;
        root.pagePhase = "exit";
        pageExit.restart();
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
            + " pageIndex=" + Controller.pageIndex
            + " pageCount=" + Controller.pageCount
            + " pageStart=" + Controller.pageStart
            + " displayedPageStart=" + root.displayedPageStart
            + " pageTransition=" + root.pageTransitionActive
            + " pagePhase=" + root.pagePhase
            + " pageSlideX=" + Math.round(root.pageSlideX)
            + " pageControls=" + pageControls.visible
            + " pagePrevEnabled=" + (Controller.pageIndex > 0)
            + " pageNextEnabled=" + (Controller.pageIndex < Controller.pageCount - 1)
            + " firstIndex=" + (root.visibleCount > 0 ? viewportModel.get(0).entryIndex : -1)
            + " selected=" + Controller.selected
            + " selectionSource=" + Controller.selectionSource
            + " selectedTile=" + selected;
    }

    // Focused diagnostic for horizontal page state and the one-shot slide.
    function pageReport(): string {
        return "page=" + root.offset
            + " pageIndex=" + Controller.pageIndex
            + " pageCount=" + Controller.pageCount
            + " pageStart=" + Controller.pageStart
            + " displayedPageStart=" + root.displayedPageStart
            + " pageTransition=" + root.pageTransitionActive
            + " pagePhase=" + root.pagePhase
            + " pageSlideX=" + Math.round(root.pageSlideX)
            + " pageControls=" + pageControls.visible
            + " pagePrevEnabled=" + (Controller.pageIndex > 0)
            + " pageNextEnabled=" + (Controller.pageIndex < Controller.pageCount - 1);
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

    Row {
        id: pageControls
        anchors.right: parent.right
        anchors.rightMargin: Config.sectionGap
        anchors.verticalCenter: heading.verticalCenter
        spacing: Config.navIconGap
        visible: Controller.view === "all" && Controller.pageCount > 1

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "Page " + (Controller.pageIndex + 1) + " / " + Controller.pageCount
            color: Config.foregroundColor
            opacity: Config.subtleOpacity
            font.family: Config.fontFamily
            font.pixelSize: Config.fontSize
        }

        Rectangle {
            width: Config.navHeight
            height: Config.navHeight
            radius: Config.navRadius
            color: Config.foregroundColor
            opacity: prevMouse.containsMouse && Controller.pageIndex > 0
                ? Config.hoverOpacity : Config.idleOpacity
            border.width: Config.focusBorderWidth
            border.color: Config.borderColor
            enabled: Controller.pageIndex > 0

            NerdGlyph {
                anchors.fill: parent
                // nf-md-chevron-left U+F0141
                glyph: String.fromCharCode(0xDB80, 0xDD41)
                pixelSize: Config.fontSize
                color: parent.enabled ? Config.accentColor : Config.foregroundColor
            }

            MouseArea {
                id: prevMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (Controller.pageIndex > 0)
                        Controller.movePage(-1);
                }
            }
        }

        Rectangle {
            width: Config.navHeight
            height: Config.navHeight
            radius: Config.navRadius
            color: Config.foregroundColor
            opacity: nextMouse.containsMouse
                && Controller.pageIndex < Controller.pageCount - 1
                ? Config.hoverOpacity : Config.idleOpacity
            border.width: Config.focusBorderWidth
            border.color: Config.borderColor
            enabled: Controller.pageIndex < Controller.pageCount - 1

            NerdGlyph {
                anchors.fill: parent
                // nf-md-chevron-right U+F0142
                glyph: String.fromCharCode(0xDB80, 0xDD42)
                pixelSize: Config.fontSize
                color: parent.enabled ? Config.accentColor : Config.foregroundColor
            }

            MouseArea {
                id: nextMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (Controller.pageIndex < Controller.pageCount - 1)
                        Controller.movePage(1);
                }
            }
        }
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

        // One bounded surface moves horizontally during a page change. The
        // Repeater's stable delegates are reused; only their scalar slot roles
        // update when the exit half of the slide completes.
        Item {
            id: pageSurface
            anchors.fill: parent
            x: root.pageSlideX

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
                        + ((model.entryIndex - root.displayedPageStart) % Math.max(1, Config.effectiveColumns))
                        * gridArea.cellWidth
                    y: Math.floor((model.entryIndex - root.displayedPageStart)
                        / Math.max(1, Config.effectiveColumns)) * gridArea.cellHeight
                }
            }
        }
    }

    NumberAnimation {
        id: pageExit
        target: root
        property: "pageSlideX"
        from: 0
        to: root.pageExitTarget
        duration: Config.animationDuration
        easing.type: Easing.OutCubic
        onFinished: {
            root.displayedPageStart = Controller.pageStart;
            root.refreshVisible();
            root.pageSlideX = root.pageEnterFrom;
            root.pagePhase = "enter";
            pageEnter.restart();
        }
    }

    NumberAnimation {
        id: pageEnter
        target: root
        property: "pageSlideX"
        from: root.pageEnterFrom
        to: 0
        duration: Config.animationDuration
        easing.type: Easing.OutCubic
        onFinished: {
            root.pageSlideX = 0;
            root.pageTransitionActive = false;
            root.pagePhase = "idle";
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
        function onPageNavigated(direction) { root.beginPageTransition(direction); }
        function onVisibleChanged() {
            if (!Controller.visible)
                root.applyPageStart();
        }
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

    Component.onCompleted: root.applyPageStart()
}