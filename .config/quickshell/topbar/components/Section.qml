import QtQuick

Row {
    id: section
    property var names: []
    spacing: 8

    Repeater {
        model: section.names
        Slot {
            required property string modelData
            moduleName: modelData
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
