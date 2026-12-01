#!/bin/sh
# Documentation checks for the session-wide UI token and developer guides.
#
# Modes:
#   tokens    documented tokens and consumer mappings match schema/source
#   links     every relative Markdown link in the guides resolves
#   commands  every documented theosctl subcommand exists in the binary
#   install   documented shipped schemas match the sessiond installer
#   all       run every mode
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)
mode=${1:-all}

fail() {
    echo "error: $*" >&2
    exit 1
}

require() {
    command -v "$1" >/dev/null 2>&1 || fail "required tool '$1' not found"
}

mode_tokens() {
    require python3
    python3 - "$root" <<'PY'
import json
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
schema = json.loads((root / "sessiond/schemas/config.ui.json").read_text())
keys = set(schema["keys"])
expected = {"accent", "foreground", "muted", "background", "border"}
if schema.get("namespace") != "config.ui":
    raise SystemExit(f"unexpected namespace: {schema.get('namespace')!r}")
if keys != expected:
    raise SystemExit(f"unexpected config.ui keys: {sorted(keys)}")

doc = (root / "docs/ui-tokens.md").read_text()
for key in expected:
    if not re.search(r"^\| `" + re.escape(key) + r"` \|", doc, re.M):
        raise SystemExit(f"token {key!r} is missing from the token table")
for marker in (
    "distinct component-local value",
    "value equal to the built-in default is treated as",
    "ignores a `ui:` block",
):
    if marker not in doc:
        raise SystemExit(f"missing precedence statement: {marker!r}")
for value in ("#7fc8ff", "#d0d0d0", "#89B4FA", "#20232B", "#313543"):
    if value not in doc:
        raise SystemExit(f"documented default {value} is missing")

launcher = (root / "shell/launcher/services/Config.qml").read_text()
if "root.uiData?.accent" not in launcher or "root.uiData?.foreground" not in launcher:
    raise SystemExit("launcher does not consume both documented tokens")
for token in ("muted", "background", "border"):
    if f"root.uiData?.{token}" in launcher:
        raise SystemExit(f"launcher unexpectedly consumes config.ui.{token}")

topbar = (root / "shell/topbar/services/Config.qml").read_text()
if 'key !== "accent" && key !== "foreground"' not in topbar:
    raise SystemExit("topbar token gate no longer matches the documented accent/foreground pair")

osd = (root / "osd/src/config.rs").read_text()
try:
    colors = osd.split("let colors = Colors {", 1)[1].split("\n    };", 1)[0]
except IndexError:
    raise SystemExit("cannot locate the OSD colour resolution block")

pairs = (
    ("primary", "accent"),
    ("foreground", "foreground"),
    ("secondary", "muted"),
    ("background", "background"),
    ("border", "border"),
)
for local, token in pairs:
    if f"{local}: color_with_global(" not in colors:
        raise SystemExit(f"OSD field {local!r} no longer resolves through color_with_global")
    segment = colors.split(f"{local}: color_with_global(", 1)[1]
    segment = re.split(r"\n\s+[a-z_]+:\s", segment, maxsplit=1)[0]
    if f"global_{token}" not in segment:
        raise SystemExit(f"OSD field {local!r} no longer consumes config.ui.{token}")

print("DOCS_TOKEN_CONTRACT_OK")
PY
}

mode_links() {
    require python3
    python3 - "$root" <<'PY'
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
files = [
    root / "docs/ui-tokens.md",
    root / "docs/developer-guide.md",
    root / "docs/architecture.md",
    root / "README.md",
    root / "osd/README.md",
]
checked = 0
for path in files:
    text = path.read_text()
    for target in re.findall(r"\]\(([^)]+)\)", text):
        if target.startswith(("http://", "https://", "mailto:", "#")):
            continue
        target = target.split("#", 1)[0]
        if not target:
            continue
        resolved = (path.parent / target).resolve()
        if not resolved.exists():
            raise SystemExit(f"{path.relative_to(root)}: broken link {target!r}")
        checked += 1

readme = (root / "README.md").read_text()
for guide in ("docs/developer-guide.md", "docs/ui-tokens.md"):
    if guide not in readme:
        raise SystemExit(f"README does not link {guide}")

print(f"DOCS_LINKS_OK ({checked} relative links)")
PY
}

mode_commands() {
    require python3
    require theosctl
    python3 - "$root" <<'PY'
import pathlib
import re
import subprocess
import sys

root = pathlib.Path(sys.argv[1])
text = "\n".join(
    (root / name).read_text()
    for name in ("docs/ui-tokens.md", "docs/developer-guide.md")
)
commands = sorted(set(re.findall(r"\btheosctl\s+([a-z][a-z-]*)", text)))
if not commands:
    raise SystemExit("no theosctl commands were documented")
for command in commands:
    result = subprocess.run(
        ["theosctl", "help", command],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    if result.returncode != 0:
        raise SystemExit(f"documented theosctl subcommand {command!r} is unsupported")
print("DOCS_CLI_SURFACE_OK (" + ", ".join(commands) + ")")
PY
}

mode_install() {
    require python3
    python3 - "$root" <<'PY'
import json
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
installer = (root / "sessiond/scripts/install.sh").read_text()
match = re.search(r'SHIPPED_SCHEMAS="([^"]+)"', installer)
if not match:
    raise SystemExit("installer does not declare SHIPPED_SCHEMAS")
schemas = match.group(1).split()
if set(schemas) != {
    "config.launcher.json",
    "config.quickshell_topbar.json",
    "config.ui.json",
}:
    raise SystemExit(f"unexpected shipped schemas: {schemas}")

for name in schemas:
    path = root / "sessiond/schemas" / name
    if not path.is_file():
        raise SystemExit(f"shipped schema is missing: {path.relative_to(root)}")
    schema = json.loads(path.read_text())
    if not schema.get("namespace", "").startswith("config."):
        raise SystemExit(f"{name}: unexpected namespace {schema.get('namespace')!r}")
    if not schema.get("keys"):
        raise SystemExit(f"{name}: no keys declared")

architecture = (root / "docs/architecture.md").read_text()
for name in schemas:
    if name not in architecture:
        raise SystemExit(f"architecture install layout does not name {name}")

readme = (root / "sessiond/README.md").read_text()
if "launcher, topbar, and `config.ui` schemas" not in readme:
    raise SystemExit("sessiond README does not describe all shipped schemas")

print("DOCS_INSTALL_CONTRACT_OK")
PY
}

case "$mode" in
    tokens) mode_tokens ;;
    links) mode_links ;;
    commands) mode_commands ;;
    install) mode_install ;;
    all)
        mode_tokens
        mode_links
        mode_commands
        mode_install
        echo DOCS_ALL_OK
        ;;
    *)
        echo "usage: $0 {tokens|links|commands|install|all}" >&2
        exit 2
        ;;
esac
