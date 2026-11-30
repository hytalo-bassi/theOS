import QtQuick
import qs.services

// Keyboard-first query input. All navigation keys are routed through the same
// Controller.handleKey() path used by IPC, so the two paths cannot diverge.
FocusScope {
    id: root

    function focusInput() { input.forceActiveFocus(); }

    Rectangle {
        anchors.fill: parent
        radius: 10
        color: Qt.rgba(0.08, 0.09, 0.11, 0.82)
        border.width: 1
        border.color: Qt.rgba(0.50, 0.78, 1.0, 0.35)
    }

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        verticalAlignment: TextInput.AlignVCenter
        color: Config.foregroundColor
        font.pixelSize: Config.fontSize + 3
        selectByMouse: true
        maximumLength: 128

        onTextChanged: Controller.setQuery(text)

        Keys.onPressed: event => {
            const name = Controller.keyFromQt(event.key);
            if (name) {
                Controller.handleKey(name);
                event.accepted = true;
            }
        }

        Connections {
            target: Controller
            function onQueryChanged() {
                if (input.text !== Controller.query)
                    input.text = Controller.query;
            }
        }
    }

    Text {
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        visible: input.text.length === 0
        text: "Search applications"
        color: Qt.rgba(0.60, 0.62, 0.66, 0.85)
        font.pixelSize: Config.fontSize + 3
    }
}
