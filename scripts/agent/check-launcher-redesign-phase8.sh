#!/bin/sh
# Static source contract checks for configurable launcher visual tokens.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)

python3 - "$root" <<'PY'
import json
import re
import sys
from pathlib import Path

import yaml

root = Path(sys.argv[1])

specs = {
    "animation_duration": ("int", 180, 0, 2000),
    "results_fade_from": ("float", 0.55, 0, 1),
    "tile_fade_from": ("float", 0.35, 0, 1),
    "tile_selected_opacity": ("float", 0.14, 0, 1),
    "input_surface_opacity": ("float", 0.92, 0.1, 1),
    "muted_opacity": ("float", 0.55, 0, 1),
    "subtle_opacity": ("float", 0.6, 0, 1),
    "idle_opacity": ("float", 0.06, 0, 1),
    "hover_opacity": ("float", 0.12, 0, 1),
    "selected_opacity": ("float", 0.18, 0, 1),
    "focus_ring_opacity": ("float", 0.3, 0, 1),
    "glyph_idle_opacity": ("float", 0.7, 0, 1),
    "inactive_glyph_opacity": ("float", 0.88, 0, 1),
    "divider_opacity": ("float", 0.55, 0, 1),
    "focus_bar_opacity": ("float", 0.7, 0, 1),
    "blur_strength": ("float", 0.35, 0, 1),
    "tile_idle_surface": ("string", "#61262b36", 1, 64),
    "tile_hover_surface": ("string", "#8c3d424f", 1, 64),
    "tile_idle_border": ("string", "#1fffffff", 1, 64),
    "power_surface": ("string", "#bf33363d", 1, 64),
    "focus_border_width": ("int", 1, 0, 8),
    "focus_bar_width": ("int", 24, 0, 128),
    "focus_bar_height": ("int", 2, 0, 16),
    "name_gap": ("int", 8, 0, 32),
    "section_gap": ("int", 8, 0, 32),
    "section_spacing": ("int", 10, 0, 48),
    "grid_heading_gap": ("int", 6, 0, 32),
    "nav_area_height": ("int", 40, 24, 96),
    "result_label_width": ("int", 96, 32, 256),
    "nav_icon_gap": ("int", 6, 0, 32),
    "search_glyph_size": ("int", 18, 8, 48),
    "search_text_gap": ("int", 10, 0, 48),
    "search_font_offset": ("int", 3, 0, 16),
    "heading_font_offset": ("int", 1, 0, 8),
    "nav_icon_offset": ("int", 3, 0, 8),
    "blur_max": ("int", 12, 0, 64),
    "power_item_height": ("int", 38, 24, 96),
    "power_item_radius": ("int", 8, 0, 32),
    "power_item_gap": ("int", 8, 0, 32),
    "power_item_inset": ("int", 36, 0, 128),
    "power_item_padding": ("int", 14, 0, 48),
}


def fail(message):
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


schema = json.loads((root / "sessiond/schemas/config.launcher.json").read_text())["keys"]
manual = yaml.safe_load((root / "shell/launcher/config.yaml").read_text())
config_src = (root / "shell/launcher/services/Config.qml").read_text()
session_src = (root / "shell/launcher/services/SessionConfig.qml").read_text()
design = (root / "docs/design/launcher-redesign/phase8-config.md").read_text()
readme = (root / "README.md").read_text()
arch = (root / "docs/architecture.md").read_text()

visual_manual = manual.get("visual")
if not isinstance(visual_manual, dict):
    fail("manual config has no visual block")

# Extract the builtinDefaults.visual object without evaluating QML.
start = config_src.index("visual: {", config_src.index("builtinDefaults:"))
depth = 0
end = None
for i in range(config_src.index("{", start), len(config_src)):
    char = config_src[i]
    if char == "{":
        depth += 1
    elif char == "}":
        depth -= 1
        if depth == 0:
            end = i + 1
            break
if end is None:
    fail("Config.qml builtinDefaults visual block is unbalanced")
builtin_block = config_src[start:end]
builtin = {}
pattern = re.compile(r'"([a-z-]+)"\s*:\s*("[^"]*"|-?\d+(?:\.\d+)?|true|false)')
for key, raw in pattern.findall(builtin_block):
    builtin[key] = json.loads(raw)

for canonical, (kind, default, low, high) in specs.items():
    key = canonical.replace("_", "-")

    entry = schema.get(canonical)
    if entry is None:
        fail(f"schema is missing {canonical}")
    if entry.get("type") != kind or entry.get("default") != default:
        fail(f"schema type/default mismatch for {canonical}")
    if kind == "string":
        if entry.get("min_length") != low or entry.get("max_length") != high:
            fail(f"schema bounds mismatch for {canonical}")
    elif entry.get("min") != low or entry.get("max") != high:
        fail(f"schema bounds mismatch for {canonical}")
    if entry.get("writable") is not True:
        fail(f"{canonical} is not writable")

    if key not in visual_manual or visual_manual[key] != default:
        fail(f"manual config visual.{key} missing or default mismatch")
    if key not in builtin or builtin[key] != default:
        fail(f"QML builtin visual.{key} missing or default mismatch")
    if f'data.visual["{key}"]' not in config_src:
        fail(f"Config.qml does not resolve data.visual[{key}]")
    if f'{canonical}: "visual.{key}"' not in session_src:
        fail(f"SessionConfig.qml does not map {canonical}")
    if f'case "{canonical}":' not in session_src:
        fail(f"SessionConfig.qml does not validate {canonical}")

for needle in [
    "config.launcher",
    "visual:",
    "hot reload",
    "animation_duration",
    "power_surface",
]:
    if needle not in design:
        fail(f"phase 8 design does not mention {needle}")

for needle in ["config.launcher", "visual:"]:
    if needle not in readme or needle not in arch:
        fail(f"user/architecture docs do not mention {needle}")
for text, name in ((readme, "README"), (arch, "architecture")):
    if "hot-reload" not in text and "hot reload" not in text:
        fail(f"{name} does not document hot reload")

if "animationDurationOverride" not in config_src:
    fail("verification-only animation duration override was removed")

print("PHASE8_CONTRACT_OK")
PY
