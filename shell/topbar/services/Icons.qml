pragma Singleton
import Quickshell
import QtQuick

Singleton {
    id: root

    readonly property var cfg: Config.data.icons ?? ({})
    readonly property var map: cfg.map ?? ({})
    readonly property string dir: (cfg.dir ?? (Quickshell.shellDir + "/icons"))
        .replace(/^~/, Quickshell.env("HOME"))
    readonly property var exts: ["svg", "png", "webp", "gif"]

    readonly property string fontFamily:
        loader.status === FontLoader.Ready ? loader.name : (cfg.font ?? "Symbols Nerd Font")

    FontLoader {
        id: loader
        source: root.cfg["font-file"] ? "file://" + root.cfg["font-file"] : ""
    }

    function fileCandidates(path, out) {
        const abs = path.startsWith("/") ? path : dir + "/" + path;
        if (/\.\w+$/.test(abs)) out.push({ kind: "file", value: "file://" + abs });
        else for (const e of exts) out.push({ kind: "file", value: "file://" + abs + "." + e });
    }

    // returns an ordered list of candidates; the Icon component tries them in turn
    function resolve(name) {
        const out = [];
        if (!name) return out;

        for (const spec of [].concat(map[name] ?? [])) {
            const i = spec.indexOf(":");
            const kind = i > 0 ? spec.slice(0, i) : "file";
            const value = i > 0 ? spec.slice(i + 1) : spec;
            if (kind === "glyph" || kind === "text") out.push({ kind: kind, value: value });
            else if (kind === "file") fileCandidates(value, out);
            else if (kind === "theme") {
                const p = Quickshell.iconPath(value, true);
                if (p !== "") out.push({ kind: "theme", value: p });
            }
        }

        // convention fallbacks
        fileCandidates(name, out);
        const t = Quickshell.iconPath(name, true);
        if (t !== "") out.push({ kind: "theme", value: t });
        return out;
    }
}
