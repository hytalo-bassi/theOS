import QtQuick
import qs.components
import qs.services

// Stage 3 view: created once, on first access to the recent view.
Item {
    id: root
    anchors.fill: parent

    Component.onCompleted: Stats.noteView("recent")

    Text {
        id: heading
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.top: parent.top
        anchors.topMargin: 8
        text: "Recently launched"
        color: Config.accentColor
        font.pixelSize: Config.fontSize + 1
        font.bold: true
    }

    GridView {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: heading.bottom
        anchors.topMargin: 8
        anchors.bottom: parent.bottom
        clip: true
        cacheBuffer: 0
        cellWidth: width / Config.columns
        cellHeight: Config.iconSize + 56
        model: Catalog.resultModel
        delegate: Component { AppDelegate { entry: model.entry } }
    }
}
