import QtQuick
import qs.services

Item {
    id: root
    property string name: ""
    property int size: 16
    property color color: "#cccccc"
    property string fallbackText: ""

    width: (img.visible || textFallback.visible) ? size : 0
    height: size

    readonly property var candidates: Icons.resolve(root.name)
    property int candidateIndex: 0
    readonly property var current: candidates[candidateIndex] ?? null

    onNameChanged: candidateIndex = 0

    Image {
        id: img
        anchors.centerIn: parent
        width: root.size
        height: root.size
        sourceSize.width: root.size
        sourceSize.height: root.size
        source: root.current && (root.current.kind === "theme" || root.current.kind === "file") ? root.current.value : ""
        fillMode: Image.PreserveAspectFit
        visible: status === Image.Ready
        onStatusChanged: {
            if (status === Image.Error && root.candidateIndex < root.candidates.length - 1) {
                root.candidateIndex++;
            }
        }
    }

    // Text glyph/icon fallback (e.g. Nerd Font symbol)
    Text {
        id: glyphFallback
        anchors.centerIn: parent
        visible: !img.visible && root.current && (root.current.kind === "glyph" || root.current.kind === "text")
        text: root.current ? root.current.value : ""
        color: root.color
        font.pixelSize: root.size * 0.8
    }

    // Semantic text fallback when no image/glyph is found
    Text {
        id: textFallback
        anchors.centerIn: parent
        visible: !img.visible && !glyphFallback.visible && root.fallbackText !== ""
        text: root.fallbackText
        color: root.color
        font.pixelSize: root.size * 0.75
    }
}
