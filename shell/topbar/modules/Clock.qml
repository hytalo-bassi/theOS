import QtQuick
import Quickshell
import qs.components

StyledText {
    property var options: ({})

    SystemClock { id: clock; precision: SystemClock.Minutes }

    color: "#cccccc"
    font.pixelSize: 13
    text: Qt.formatDateTime(clock.date, options.format ?? "HH:mm")
}
