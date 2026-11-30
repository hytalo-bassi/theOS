import QtQuick
import qs.components
import qs.views
import qs.services

// Stage 2 content. Created on first activation and retained afterwards. Its
// children are grouped by stage: primary grid, then optional secondary views.
// Search, content, and bottom navigation are separated by subtle dividers and
// share the configured panel padding.
FocusScope {
    id: root

    function focusInput() { search.focusInput(); }
    function blurInput() { search.blurInput(); }

    // Animations are one-shot and only start after the first catalogue fill,
    // so activation and hidden-state checks never observe a fade-in delay.
    property bool animationReady: false
    readonly property bool resultsAnimationActive: resultsAnimation.running

    function animationReport(): string {
        return "resultsActive=" + resultsAnimation.running
            + " resultsDuration=" + Config.animationDuration
            + " resultsFadeFrom=" + Config.resultsFadeFrom
            + " pageActive=" + grid.pageTransitionActive
            + " pageX=" + Math.round(grid.pageSlideX);
    }

    function powerReport(): string {
        return powerViewLoader.item
            ? powerViewLoader.item.powerReport() : "content=false";
    }

    PropertyAnimation {
        id: resultsAnimation
        target: contentArea
        property: "opacity"
        from: Config.resultsFadeFrom
        to: 1
        duration: Config.animationDuration
        easing.type: Easing.OutCubic
    }

    Connections {
        target: Catalog
        function onResultsChanged() {
            if (root.animationReady && Controller.visible && Config.animationDuration > 0)
                resultsAnimation.restart();
        }
    }

    // Forward the search and grid diagnostics so IPC can inspect stage-2
    // children without reaching through their internal objects.
    function searchReport(): string { return search.searchReport(); }
    function gridReport(): string { return grid.gridReport(); }
    function pageReport(): string { return grid.pageReport(); }
    function bottomReport(): string { return bottomBar.report(); }

    function layoutReport(): string {
        return "searchTop=" + Math.round(search.y)
            + " searchBottom=" + Math.round(search.y + search.height)
            + " contentTop=" + Math.round(contentArea.y)
            + " contentBottom=" + Math.round(contentArea.y + contentArea.height)
            + " bottomTop=" + Math.round(bottomBar.y)
            + " bottomBottom=" + Math.round(bottomBar.y + bottomBar.height)
            + " gridTop=" + Math.round(contentArea.y + grid.y)
            + " gridBottom=" + Math.round(contentArea.y + grid.y + grid.height)
            + " navSpacing=" + bottomBar.gap
            + " navHeight=" + Math.round(bottomBar.buttonHeight)
            + " navActive=" + Controller.view
            + " separators=" + (topDivider.visible && bottomDivider.visible);
    }

    Component.onCompleted: {
        Stats.contentInstances += 1;
        Catalog.initialize();
        Qt.callLater(() => {
            root.animationReady = true;
            root.focusInput();
        });
    }

    Keys.onPressed: event => {
        const name = Controller.keyFromQt(event.key);
        if (name) {
            Controller.handleKey(name);
            event.accepted = true;
        }
    }

    SearchField {
        id: search
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Config.panelPadding
        height: Config.searchHeight
    }

    Rectangle {
        id: topDivider
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Config.panelPadding
        anchors.rightMargin: Config.panelPadding
        anchors.top: search.bottom
        anchors.topMargin: Config.sectionGap
        height: Config.focusBorderWidth
        color: Config.borderColor
        opacity: Config.dividerOpacity
    }

    Item {
        id: contentArea
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Config.panelPadding
        anchors.rightMargin: Config.panelPadding
        anchors.top: topDivider.bottom
        anchors.topMargin: Config.sectionSpacing
        anchors.bottom: bottomDivider.top
        anchors.bottomMargin: Config.sectionSpacing

        LauncherGrid {
            id: grid
            anchors.fill: parent
            visible: Controller.view === "all"
        }

        Loader {
            anchors.fill: parent
            active: Controller.accessedViews.favorites
            visible: Controller.view === "favorites"
            sourceComponent: Component { FavoritesView {} }
        }

        Loader {
            anchors.fill: parent
            active: Controller.accessedViews.recent
            visible: Controller.view === "recent"
            sourceComponent: Component { RecentView {} }
        }

        Loader {
            id: powerViewLoader
            anchors.fill: parent
            active: Controller.accessedViews.power
            visible: Controller.view === "power"
            sourceComponent: Component { PowerView {} }
        }
    }

    Rectangle {
        id: bottomDivider
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Config.panelPadding
        anchors.rightMargin: Config.panelPadding
        anchors.bottom: bottomBar.top
        anchors.bottomMargin: Config.sectionGap
        height: Config.focusBorderWidth
        color: Config.borderColor
        opacity: Config.dividerOpacity
    }

    BottomBar {
        id: bottomBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Config.panelPadding
        anchors.rightMargin: Config.panelPadding
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Config.panelPadding
        height: Config.navAreaHeight
    }

    // Wheel events are handled above the content so every area of the popup
    // navigates the same selection. No buttons are accepted here, so clicks
    // and hover still reach the tiles and navigation buttons underneath.
    MouseArea {
        anchors.fill: parent
        z: 1000
        acceptedButtons: Qt.NoButton

        onWheel: wheel => {
            const dx = wheel.pixelDelta.x !== 0 ? wheel.pixelDelta.x : wheel.angleDelta.x;
            const dy = wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y : wheel.angleDelta.y;
            Controller.wheel(dx, dy, (wheel.modifiers & Qt.ShiftModifier) !== 0);
            wheel.accepted = true;
        }
    }
}
