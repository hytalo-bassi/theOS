import QtQuick
import qs.services

Loader {
    id: slot
    required property string moduleName

    // "window-name" -> "WindowName"
    function pascal(s) {
        return s.split("-").map(p => p.charAt(0).toUpperCase() + p.slice(1)).join("");
    }

    source: Qt.resolvedUrl("../modules/" + pascal(moduleName) + ".qml")

    onLoaded: item.options = Config.optionsFor(moduleName)
    onStatusChanged: if (status === Loader.Error)
        console.warn("topbar: could not load module '" + moduleName + "'")
}
