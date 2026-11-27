#!/bin/sh
# theOS Agent Verification Gate & Evidence Runner
#
# Usage: verify.sh [PROFILE]
# Profiles: all (default), test, config, install

set -u

PROFILE="${1:-all}"
TASK_ID="${TASK_ID:-task-$(date +%Y%m%d-%H%M%S)}"
EVIDENCE_DIR="docs/evidence/$TASK_ID"
mkdir -p "$EVIDENCE_DIR"

RESULT_FILE="$EVIDENCE_DIR/results.log"
exec > >(tee -a "$RESULT_FILE") 2>&1

echo "=== theOS Agent Verification Gate ==="
echo "Task ID: $TASK_ID"
echo "Profile: $PROFILE"
echo "Timestamp: $(date -u +"%Y-%m-%dT%H:%M:%SZ")"
echo "--------------------------------------------------"

status=0

run_check() {
    name="$1"
    shift
    echo "[$name] Running: $*"
    if "$@"; then
        echo "[$name] STATUS: PASSED"
        echo "$name: PASSED" >> "$EVIDENCE_DIR/summary.log"
    else
        code=$?
        echo "[$name] STATUS: FAILED (exit $code)"
        echo "$name: FAILED" >> "$EVIDENCE_DIR/summary.log"
        status=1
    fi
}

if [ "$PROFILE" = "all" ] || [ "$PROFILE" = "config" ]; then
    run_check "config-validation" make check-config
fi

if [ "$PROFILE" = "all" ] || [ "$PROFILE" = "test" ]; then
    run_check "rust-build" make build
    run_check "rust-tests" make test
fi

if [ "$PROFILE" = "all" ] || [ "$PROFILE" = "install" ]; then
    tmp_prefix="/tmp/theos-verify-$TASK_ID/.local"
    tmp_config="/tmp/theos-verify-$TASK_ID/.config"
    run_check "install-simulation" sh -c "rm -rf /tmp/theos-verify-$TASK_ID && make install PREFIX='$tmp_prefix' CONFIG_HOME='$tmp_config'"
    run_check "installed-niri-validation" niri validate -c "$tmp_config/niri/config.kdl"
    rm -rf "/tmp/theos-verify-$TASK_ID"
fi

echo "--------------------------------------------------"
if [ "$status" -eq 0 ]; then
    echo "VERIFICATION RESULT: VERIFIED COMPLETE"
    echo "STATUS: VERIFIED COMPLETE" >> "$EVIDENCE_DIR/summary.log"
else
    echo "VERIFICATION RESULT: VERIFICATION FAILED"
    echo "STATUS: VERIFICATION FAILED" >> "$EVIDENCE_DIR/summary.log"
fi

exit "$status"
