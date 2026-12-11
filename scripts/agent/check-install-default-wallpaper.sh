#!/bin/sh
# Verify the first-run wallpaper seed implemented by `make install-default-wallpaper`.
#
# The check exercises the real target against the live session daemon:
#   - a fresh install seeds config.wallpaper.source with the bundled wallpaper,
#   - re-running with wallctl already present keeps an existing source,
#   - FORCE=1 replaces it,
#   - a staged (DESTDIR) install never touches the daemon.
#
# It mutates config.wallpaper.source and restores the previous value on exit.
# Run it from the desktop session that owns theos-sessiond.

set -eu

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

fail() {
    echo "error: $*" >&2
    exit 1
}

note() {
    echo "ok: $*"
}

command -v make >/dev/null 2>&1 || fail "make not found"
THEOSCTL="$(command -v theosctl || true)"
[ -n "$THEOSCTL" ] || fail "theosctl not found"
systemctl --user is-active --quiet theos-sessiond \
    || fail "theos-sessiond is not active on the user session bus"

# Extract the seed command from a dry run so the check also asserts that the
# wallpaper path is passed verbatim (no `string:` CLI prefix).
seed_line="$(make -n install-default-wallpaper 2>/dev/null \
    | grep -F 'set config.wallpaper.source "' | head -n 1)"
[ -n "$seed_line" ] || fail "install-default-wallpaper does not set config.wallpaper.source"
printf '%s\n' "$seed_line" | grep -F 'config.wallpaper.source "string:' >/dev/null \
    && fail "seed passes a string: prefix to theosctl"
default_wallpaper="$(printf '%s\n' "$seed_line" | sed -e 's/.*set config.wallpaper.source "//' -e 's/".*//')"
case "$default_wallpaper" in
    /*) ;;
    *) fail "default wallpaper is not an absolute path: $default_wallpaper" ;;
esac
[ -f "$default_wallpaper" ] || fail "default wallpaper does not exist: $default_wallpaper"

get_source() {
    "$THEOSCTL" get config.wallpaper.source 2>/dev/null \
        | sed -e 's/^"//' -e 's/"$//'
}

set_source() {
    "$THEOSCTL" set config.wallpaper.source "$1" --wait-durable >/dev/null
}

original="$(get_source)"
[ -n "$original" ] || fail "could not read the current config.wallpaper.source"
restore() {
    set_source "$original" || echo "warning: could not restore wallpaper source $original" >&2
}
trap restore EXIT
trap 'exit 130' INT TERM

# 1. Fresh install: no wallctl installed yet, so the seed must apply.
make -s install-default-wallpaper WALLCTL_PREINSTALLED=0 >/dev/null
[ "$(get_source)" = "$default_wallpaper" ] \
    || fail "fresh install did not seed $default_wallpaper (got $(get_source))"
note "fresh install seeded $default_wallpaper"

# 2. Existing install: an existing source must survive a re-run.
sentinel="$(dirname "$default_wallpaper")/whom2am2i.png"
[ -f "$sentinel" ] || sentinel="/tmp/opencode/wallpaper-sentinel.png"
set_source "$sentinel"
keep_output="$(make -s install-default-wallpaper WALLCTL_PREINSTALLED=1 2>&1)"
[ "$(get_source)" = "$sentinel" ] \
    || fail "re-run overwrote an existing wallpaper source"
printf '%s' "$keep_output" | grep -F 'keep: existing wallpaper configuration' >/dev/null \
    || fail "re-run did not report that the existing wallpaper was kept"
note "re-run kept $sentinel"

# 3. FORCE=1 must replace the existing source.
make -s install-default-wallpaper WALLCTL_PREINSTALLED=1 FORCE=1 >/dev/null
[ "$(get_source)" = "$default_wallpaper" ] \
    || fail "FORCE=1 did not reset the wallpaper (got $(get_source))"
note "FORCE=1 reset to $default_wallpaper"

# 4. Staged installs must skip the daemon entirely.
stage="$(mktemp -d "${TMPDIR:-/tmp}/theos-wallpaper-stage.XXXXXX")"
stage_output="$(make -s install-default-wallpaper DESTDIR="$stage" WALLCTL_PREINSTALLED=0 2>&1)"
rm -rf "$stage"
[ "$(get_source)" = "$default_wallpaper" ] \
    || fail "staged install changed the live wallpaper source"
printf '%s' "$stage_output" | grep -F 'skip: staged install' >/dev/null \
    || fail "staged install did not report that it skipped the seed"
note "staged install skipped the daemon"

echo "pass: install-default-wallpaper"
