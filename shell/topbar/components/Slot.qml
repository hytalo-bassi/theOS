import QtQuick
import qs.services

Loader {
    id: slot
    required property string moduleName

    // The parent forwards only the style keys it actually has. Modules keep
    // their own defaults for every key missing from this object.
    property var style: Config.styleFor(moduleName)

    // "window-name" -> "WindowName"
    function pascal(s) {
        return s.split("-").map(p => p.charAt(0).toUpperCase() + p.slice(1)).join("");
    }

    source: Qt.resolvedUrl("../modules/" + pascal(moduleName) + ".qml")

    onLoaded: {
        item.options = Config.optionsFor(moduleName);
        item.style = slot.style;
        Config.registerModule(moduleName, item);
    }
    onStyleChanged: if (slot.item) slot.item.style = slot.style

    Component.onDestruction: {
        if (slot.item)
            Config.unregisterModule(moduleName, slot.item);
    }

    onStatusChanged: if (status === Loader.Error)
        console.warn("topbar: could not load module '" + moduleName + "'")
}
