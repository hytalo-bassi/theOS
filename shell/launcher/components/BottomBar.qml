import QtQuick
import qs.services

// Bottom action area. Its contents come from configuration, and each action
// switches the same view state used by keyboard navigation.
Item {
    id: root

    Row {
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Repeater {
            model: Config.bottomActions

            delegate: Item {
                width: label.implicitWidth + 20
                height: 28

                Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: modelData === Controller.view
                        ? Qt.rgba(0.50, 0.78, 1.0, 0.24)
                        : Qt.rgba(0.20, 0.21, 0.24, 0.65)
                }

                Text {
                    id: label
                    anchors.centerIn: parent
                    text: modelData
                    color: Config.foregroundColor
                    font.pixelSize: Config.fontSize
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: Controller.setView(modelData)
                }
            }
        }
    }

    Text {
        anchors.right: parent.right
        anchors.rightMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        text: Controller.selectionCount + " results"
        color: Qt.rgba(0.60, 0.62, 0.66, 0.9)
        font.pixelSize: Config.fontSize
    }
}
