#!/bin/sh
# Link SOURCE into DEST without clobbering user files.
#
# Usage: install-file.sh SOURCE DEST
#
# DEST is created as a symlink to SOURCE. Existing destinations are left
# untouched unless FORCE=1, in which case they are moved to
# DEST.bak.YYYYMMDD-HHMMSS first. Existing symlinks that already point at
# SOURCE are a no-op, which keeps repeated installs idempotent.

set -eu

src=${1:?usage: install-file.sh SOURCE DEST}
dest=${2:?usage: install-file.sh SOURCE DEST}

[ -f "$src" ] || { echo "error: source not found: $src" >&2; exit 1; }

src_abs=$(readlink -f "$src" 2>/dev/null) || src_abs=$(cd "$(dirname "$src")" && pwd)/$(basename "$src")

backup() {
    stamp=$(date +%Y%m%d-%H%M%S)
    target="$dest.bak.$stamp"
    n=1
    while [ -e "$target" ]; do
        target="$dest.bak.$stamp.$n"
        n=$((n + 1))
    done
    mv "$dest" "$target"
    echo "backup: $target"
}

if [ -L "$dest" ]; then
    current=$(readlink "$dest")
    current_abs=$(readlink -f "$dest" 2>/dev/null || printf '%s' "$current")
    if [ "$current_abs" = "$src_abs" ]; then
        echo "ok: $dest"
        exit 0
    fi
    if [ "${FORCE:-0}" = "1" ]; then
        backup
    else
        echo "skip: $dest (symlink to $current; set FORCE=1 to replace)" >&2
        exit 0
    fi
elif [ -e "$dest" ]; then
    if [ -f "$dest" ] && cmp -s "$src" "$dest"; then
        echo "ok: $dest (identical file; left in place)"
        exit 0
    fi
    if [ "${FORCE:-0}" = "1" ]; then
        backup
    else
        echo "skip: $dest (exists; set FORCE=1 to back up and replace)" >&2
        exit 0
    fi
fi

mkdir -p "$(dirname "$dest")"
ln -s "$src_abs" "$dest"
echo "link: $dest -> $src_abs"
