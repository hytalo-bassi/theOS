import QtQuick
import qs.components
import qs.views
import qs.services

// Stage 2 content. Created on first activation and retained afterwards. Its
// children are grouped by stage: primary grid, then optional secondary views.
FocusScope {
    id: root

    function focusInput() { search.focusInput(); }

    Component.onCompleted: {
        Stats.contentInstances += 1;
        Catalog.initialize();
        Qt.callLater(root.focusInput);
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
        anchors.margins: 14
        height: 42
    }

    Item {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: search.bottom
        anchors.topMargin: 8
        anchors.bottom: bottomBar.top
        anchors.bottomMargin: 4

        LauncherGrid {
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
            anchors.fill: parent
            active: Controller.accessedViews.power
            visible: Controller.view === "power"
            sourceComponent: Component { PowerView {} }
        }
    }

    BottomBar {
        id: bottomBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 40
    }
}
