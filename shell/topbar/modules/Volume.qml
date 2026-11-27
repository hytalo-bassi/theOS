import Quickshell.Services.Pipewire
import QtQuick
import qs.components

Row {
    id: vol
    property var options: ({})

    spacing: 6

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property real level: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property real step: options.step ?? 0.05
    readonly property real maxLevel: options["max-volume"] ?? 1.0

    PwObjectTracker { objects: vol.sink ? [vol.sink] : [] }

    readonly property string iconName: {
        if (muted || level <= 0.0) return "audio-volume-muted";
        if (level < 0.33) return "audio-volume-low";
        if (level < 0.66) return "audio-volume-medium";
        return "audio-volume-high";
    }

    IconItem {
        name: vol.iconName
        size: 16
        color: vol.muted ? "#888888" : "#cccccc"
        fallbackText: "VOL"
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: vol.muted ? "muted" : Math.round(vol.level * 100) + "%"
        font.pixelSize: 13
        color: vol.muted ? "#888888" : "#cccccc"
    }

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
