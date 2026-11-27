import Quickshell.Services.Pipewire
import QtQuick
import qs.components

StyledText {
    id: vol
    property var options: ({})

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property real level: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property real step: options.step ?? 0.05
    readonly property real maxLevel: options["max-volume"] ?? 1.0

    // PipeWire nodes only expose audio properties while tracked
    PwObjectTracker { objects: vol.sink ? [vol.sink] : [] }

    text: muted ? "VOL muted" : "VOL " + Math.round(level * 100) + "%"
    font.pixelSize: 13
    color: muted ? "#888888" : "#cccccc"

    MouseArea {
        anchors.fill: parent
        onClicked: if (vol.sink?.audio) vol.sink.audio.muted = !vol.muted
        onWheel: wheel => {
            if (!vol.sink?.audio) return;
            const delta = wheel.angleDelta.y > 0 ? vol.step : -vol.step;
            vol.sink.audio.volume = Math.max(0, Math.min(vol.maxLevel, vol.level + delta));
        }
    }
}
