#!/bin/sh
# Static source contract checks for the launcher navigation/glyph refinement.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)

python3 - "$root" <<'PY'
import sys
from pathlib import Path

root = Path(sys.argv[1])
components = root / "shell/launcher/components"
services = root / "shell/launcher/services"

files = {
    "controller": services / "Controller.qml",
    "catalog": services / "Catalog.qml",
    "grid": components / "LauncherGrid.qml",
    "delegate": components / "AppDelegate.qml",
    "view": components / "LauncherView.qml",
    "bottom": components / "BottomBar.qml",
    "nav": components / "NavButton.qml",
    "glyph": components / "NerdGlyph.qml",
    "shell": root / "shell/launcher/shell.qml",
    "design": root / "docs/design/launcher-ux/navigation.md",
}

source = {name: path.read_text(encoding="utf-8") for name, path in files.items()}


def fail(message):
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


def must_contain(name, token):
    if token not in source[name]:
        fail(f"{files[name].name} is missing {token!r}")


def must_not_contain(name, token):
    if token in source[name]:
        fail(f"{files[name].name} still contains {token!r}")


# One authoritative selection, with page state derived from it and the grid's
# measured capacity rather than stored as a second cursor.
for token in [
    "property int selected: 0",
    "property string selectionAnchorId: \"\"",
    "signal pageNavigated(int direction)",
    "readonly property int pageCount: selectionCount > 0",
    "readonly property int pageIndex: selectionCount === 0 ? 0",
    "readonly property int pageStart: pageIndex * pageCapacity",
    "function assignSelection(index: int, source, updateAnchor: bool): int",
    "function clampSelection(): int",
    "function moveHorizontal(delta: int): int",
    "function moveVertical(delta: int): int",
    "function movePage(delta: int): int",
    'case "Down":',
    'return "selected=" + root.moveVertical(1);',
    'case "Right":',
    'return "selected=" + root.moveHorizontal(1);',
    'case "PageDown":',
    'return "selected=" + root.movePage(1);',
    'case "PageUp":',
    'return "selected=" + root.movePage(-1);',
]:
    must_contain("controller", token)

must_not_contain("controller", "root.selected + delta * columns")
must_not_contain("controller", "function ensureVisible")

# The grid reports capacity, mirrors the derived page, and animates a bounded
# single surface. It never owns a writable page offset.
for token in [
    "readonly property int offset: Controller.pageStart",
    "property int displayedPageStart: 0",
    "Component.onCompleted: root.applyPageStart()",
    "Controller.gridCapacity = value",
    "function beginPageTransition(direction: int)",
    "function applyPageStart()",
    "pageExit.restart();",
    "pageEnter.restart();",
    "Controller.movePage(-1)",
    "Controller.movePage(1)",
    "readonly property real gridOffset: Math.max(0,",
]:
    must_contain("grid", token)

must_not_contain("grid", "root.offset =")

# Pointer hover and click converge on the shared selection writer and launch
# path. Automated pointer injection is unavailable on the private Wayland bus,
# so the source binding plus the IPC hover hook are both contracted here.
for token in [
    'onEntered: Controller.select(itemIndex, "pointer")',
    'Controller.select(itemIndex, "pointer");',
    "Controller.launchSelected();",
]:
    must_contain("delegate", token)

for token in [
    "Controller.catalogChangeActive = true;",
    "Controller.clampSelection();",
    "Controller.catalogChangeActive = false;",
]:
    must_contain("catalog", token)

must_contain("view", "function pageReport(): string { return grid.pageReport(); }")

# Actual FiraCode Nerd Font code points, rendered through one shared glyph type.
for token in [
    "String.fromCharCode(0xDB81, 0xDD70)",  # nf-md-view-grid U+F0570
    "String.fromCharCode(0xDB81, 0xDCCE)",  # nf-md-star U+F04CE
    "String.fromCharCode(0xDB80, 0xDEDA)",  # nf-md-history U+F02DA
    "String.fromCharCode(0xDB81, 0xDC25)",  # nf-md-power U+F0425
    "glyph: bar.glyphFor(wrapper.navAction)",
    "glyphFont=",
]:
    must_contain("bottom", token)

for token in [
    "property string glyph: \"\"",
    "NerdGlyph {",
    "Config.navIconGap",
    "glyphFont=",
]:
    must_contain("nav", token)

must_not_contain("nav", "Quickshell.iconPath")
must_not_contain("nav", "Image {")

for token in [
    "font.family: Config.fontFamily",
    "font.weight: Font.Medium",
    "function codePoint(): string",
    'return "U+" + ("00000" + hex).slice(-5);',
]:
    must_contain("glyph", token)

# Verification hooks call the same production functions; they do not add a
# parallel state model.
for token in [
    "function hover(index: int)",
    'Controller.select(index, "pointer")',
    "function pagePrev()",
    "function pageNext()",
    "function pageState()",
]:
    must_contain("shell", token)

for token in [
    "U+F0570",
    "U+F04CE",
    "U+F02DA",
    "U+F0425",
    "Controller.selected",
]:
    must_contain("design", token)

print("UX_NAV_CONTRACT_OK")
PY
