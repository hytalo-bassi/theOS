pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property string defaultPath: Quickshell.env("HOME") + "/.config/topbar/config.yaml"
    readonly property string path: Quickshell.env("TOPBAR_CONFIG") || defaultPath

    property var data: ({})
    readonly property var left:   data.left   ?? []
    readonly property var center: data.center ?? []
    readonly property var right:  data.right  ?? []
    readonly property int barHeight: data.bar?.height ?? 30

    function optionsFor(name) { return data.modules?.[name] ?? ({}); }

    // live reload when the file changes
    FileView {
        path: root.path
        watchChanges: true
        onFileChanged: parser.running = true
    }

    Process {
        id: parser
        running: true
        command: ["yq", "-o=json", ".", root.path]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.data = JSON.parse(text); }
                catch (e) { console.error("config parse error:", e); }
            }
        }
    }
}
