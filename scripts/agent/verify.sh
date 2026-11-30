#!/bin/sh
# theOS Criterion-Level Agent Verification Gate & Evidence Runner
#
# Usage:
#   verify.sh init <TASK_ID> "<DESCRIPTION>"
#       Initialize a new task definition under docs/verification/tasks/
#   verify.sh task <TASK_ID>
#       Verify every criterion of a task definition; record per-criterion
#       evidence and derive the completion status.
#   verify.sh criterion <TASK_ID> <CRITERION_ID>
#       Verify a single criterion (re-run if evidence is stale or missing).
#   verify.sh status <TASK_ID>
#       Report the recorded completion status for a task.
#   verify.sh all [PROFILE]        legacy generic gate (default: all)
#       Profiles: all, test, config, install. Kept for backward compatibility;
#       generic checks never substitute for criterion-level verification.
#
# Evidence layout:
#   docs/evidence/<TASK_ID>/
#     manifest.json     task-level metadata + derived status
#     results.log       human-readable per-criterion results
#     summary.log       one-line per-criterion verdicts
#     criteria/<CRITERION_ID>/
#       record.json     structured execution record (command, exit status,
#                       output, git state, artifacts, verdict)
#       output.log      raw command output
#       artifacts/      evidence artifacts (screenshots, measurements, etc.)

set -u

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
EVIDENCE_ROOT="$ROOT/docs/evidence"
TASKS_ROOT="$ROOT/docs/verification/tasks"
EVIDENCE_PY="$ROOT/scripts/agent/evidence.py"

require_tool() {
    command -v "$1" >/dev/null 2>&1 || {
        echo "error: required tool '$1' not found" >&2
        exit 1
    }
}
require_tool yq
require_tool python3
require_tool git

MODE="${1:-all}"

task_file()    { printf '%s/%s.yaml' "$TASKS_ROOT" "$1"; }
evid_dir()     { printf '%s/%s' "$EVIDENCE_ROOT" "$1"; }
crit_dir()     { printf '%s/%s/criteria/%s' "$EVIDENCE_ROOT" "$1" "$2"; }
record_f()     { printf '%s/%s/criteria/%s/record.json' "$EVIDENCE_ROOT" "$1" "$2"; }
output_f()     { printf '%s/%s/criteria/%s/output.log' "$EVIDENCE_ROOT" "$1" "$2"; }
artifacts_d()  { printf '%s/%s/criteria/%s/artifacts' "$EVIDENCE_ROOT" "$1" "$2"; }

now() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

GIT_COMMIT="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"

# Capture a command's output into a file, print its exit code.
# Usage: capture <output_file> <command...>
capture() {
    _out="$1"; shift
    set +e
    "$@" > "$_out" 2>&1
    _code=$?
    set -e
    printf '%s' "$_code"
}

# Read one field from a criterion at array index in the task YAML.
# crit_get <task_file> <index> <field> <default>
crit_get() {
    _val="$(yq -e ".task.criteria[$2].$3" "$1" 2>/dev/null || echo "")"
    # yq prints the literal "null" for absent optional fields; normalize to empty
    if [ "$_val" = "null" ] || [ -z "$_val" ]; then
        printf '%s' "$4"
    else
        printf '%s' "$_val"
    fi
}

# ---------------------------------------------------------------------------
# init: create a new task definition
# ---------------------------------------------------------------------------
cmd_init() {
    tid="$1"; desc="$2"
    tf="$(task_file "$tid")"
    if [ -e "$tf" ]; then
        echo "error: task definition already exists: $tf" >&2
        return 1
    fi
    mkdir -p "$TASKS_ROOT"
    cat > "$tf" <<YAML
task:
  id: $tid
  description: $desc
  source_paths: []
  criteria:
    - id: crit-1
      description: "Replace with a real acceptance criterion"
      expected_outcome: "The verification command reports success"
      verification_method: "true"
      evidence_type: unit
      mandatory: true
      required_evidence:
        - exit_status
        - command_output
YAML
    echo "ok: created $tf"
    echo "edit $tf to add criteria, then run: verify.sh task $tid"
}

# ---------------------------------------------------------------------------
# Staleness: is recorded criterion evidence still valid?
# Returns 0 (true) if stale/missing, 1 (false) if fresh.
# ---------------------------------------------------------------------------
is_stale_criterion() {
    _tid="$1"; _cid="$2"
    _rfile="$(record_f "$_tid" "$_cid")"
    [ -e "$_rfile" ] || return 0  # no evidence -> needs running
    _rc="$(python3 "$EVIDENCE_PY" read-record "$_rfile" git_commit 2>/dev/null || echo unknown)"
    if [ "$_rc" != "$GIT_COMMIT" ]; then
        return 0  # commit changed -> stale
    fi
    # source_paths from task definition
    _tf="$(task_file "$_tid")"
    _srcpaths="$(yq -e '.task.source_paths[]' "$_tf" 2>/dev/null | tr '\n' ' ')"
    if [ -n "$_srcpaths" ]; then
        _mod="$(git -C "$ROOT" status --porcelain -- $_srcpaths 2>/dev/null || true)"
        if [ -n "$_mod" ]; then
            return 0  # source file modified -> stale
        fi
    fi
    return 1  # fresh
}

# ---------------------------------------------------------------------------
# Verify a single criterion
# ---------------------------------------------------------------------------
verify_criterion() {
    tid="$1"; cid="$2"
    tf="$(task_file "$tid")"
    [ -e "$tf" ] || { echo "error: task definition not found: $tf" >&2; return 1; }

    # Locate criterion index by id (iterate; yq index() is unreliable here)
    ncrit="$(yq -e '.task.criteria | length' "$tf" 2>/dev/null || echo 0)"
    idx=""
    i=0
    while [ "$i" -lt "$ncrit" ]; do
        existing_id="$(yq -e ".task.criteria[$i].id" "$tf" 2>/dev/null || echo "")"
        if [ "$existing_id" = "$cid" ]; then
            idx=$i
            break
        fi
        i=$((i + 1))
    done
    if [ -z "$idx" ]; then
        echo "error: criterion '$cid' not found in $tid" >&2
        return 1
    fi

    cdesc="$(crit_get "$tf" "$idx" "description" "")"
    cmethod="$(crit_get "$tf" "$idx" "verification_method" "")"
    cexpout="$(crit_get "$tf" "$idx" "expected_output" "")"
    cmand="$(crit_get "$tf" "$idx" "mandatory" "true")"

    cdir="$(crit_dir "$tid" "$cid")"
    mkdir -p "$cdir"
    rfile="$(record_f "$tid" "$cid")"
    ofile="$(output_f "$tid" "$cid")"
    adir="$(artifacts_d "$tid" "$cid")"
    mkdir -p "$adir"

    ts="$(now)"
    verdict=""
    code=0
    output=""

    if is_stale_criterion "$tid" "$cid"; then
        if [ -z "$cmethod" ]; then
            verdict="not_run"
            code=0
            printf '# criterion %s: no verification_method defined\n' "$cid" > "$ofile"
        else
            echo "[$tid/$cid] Running: $cmethod"
            code="$(capture "$ofile" sh -c "$cmethod")"
            echo "[$tid/$cid] Exit status: $code"
        fi

        output="$(cat "$ofile" 2>/dev/null || true)"

        # Determine verdict (skip if criterion was never executed)
        if [ "$verdict" != "not_run" ]; then
            if [ "$code" -ne 0 ]; then
                verdict="fail"
            elif [ -n "$cexpout" ] && ! printf '%s' "$output" | grep -qF "$cexpout"; then
                verdict="fail"
            else
                verdict="pass"
            fi
        fi

        # Required evidence: reject if a mandatory evidence type is absent
        evidence_valid="true"
        req_evid="$(yq -e '.task.criteria['"$idx"'].required_evidence[]' "$tf" 2>/dev/null || true)"
        for req in $req_evid; do
            case "$req" in
                artifact)
                    if [ -z "$(ls -A "$adir" 2>/dev/null)" ]; then
                        evidence_valid="false"
                    fi
                    ;;
            esac
        done

        # Collect artifact paths as a JSON array (evidence.py parses JSON).
        artifacts_list="$(python3 - "$adir" <<'PY'
import json
import os
import sys

directory = sys.argv[1]
try:
    names = sorted(os.listdir(directory))
except OSError:
    names = []
print(json.dumps([os.path.join(directory, name) for name in names]))
PY
)"

        python3 "$EVIDENCE_PY" write-record "$rfile" "$cid" "$tid" "$cmethod" "$code" \
            "$output" "" "$ts" "$artifacts_list" "$verdict" "$evidence_valid" "$cmand"
    else
        echo "[$tid/$cid] Evidence fresh (commit + source unchanged), skipping re-run"
        verdict="$(python3 "$EVIDENCE_PY" read-record "$rfile" verdict 2>/dev/null || echo unknown)"
        code="$(python3 "$EVIDENCE_PY" read-record "$rfile" exit_status 2>/dev/null || echo 0)"
        evidence_valid="$(python3 "$EVIDENCE_PY" read-record "$rfile" evidence_valid 2>/dev/null || echo false)"
    fi

    echo "[$tid/$cid] Verdict: $verdict (evidence_valid=$evidence_valid)"
    echo "$tid/$cid/$cid: $verdict" >> "$(evid_dir "$tid")/results.log"
    echo "$cid: $verdict" >> "$(evid_dir "$tid")/summary.log"

    case "$verdict" in
        pass) return 0 ;;
        *) return 1 ;;
    esac
}

# ---------------------------------------------------------------------------
# Verify a full task (all criteria)
# ---------------------------------------------------------------------------
verify_task() {
    tid="$1"
    tf="$(task_file "$tid")"
    [ -e "$tf" ] || { echo "error: task definition not found: $tf" >&2; return 1; }

    ed="$(evid_dir "$tid")"
    mkdir -p "$ed"
    rlog="$ed/results.log"
    slog="$ed/summary.log"
    : > "$rlog"
    : > "$slog"

    echo "=== theOS Criterion-Level Verification Gate ==="
    echo "Task ID: $tid"
    echo "Description: $(yq -e '.task.description' "$tf" 2>/dev/null || echo '')"
    echo "Git commit: $GIT_COMMIT"
    echo "Timestamp: $(now)"
    echo "--------------------------------------------------"

    ncrit="$(yq -e '.task.criteria | length' "$tf" 2>/dev/null || echo 0)"
    i=0

    while [ "$i" -lt "$ncrit" ]; do
        cid="$(yq -e ".task.criteria[$i].id" "$tf" 2>/dev/null || echo "")"
        if [ -n "$cid" ]; then
            set +e
            verify_criterion "$tid" "$cid"
            set -e
        fi
        i=$((i + 1))
    done

    # Build criteria JSON from recorded records
    criteria_json="$(python3 "$EVIDENCE_PY" collect-criteria "$(evid_dir "$tid")/criteria")"

    ts="$(now)"
    status="$(python3 "$EVIDENCE_PY" derive-status "$criteria_json")"

    python3 "$EVIDENCE_PY" write-manifest "$ed/manifest.json" "$tid" \
        "$(yq -e '.task.description' "$tf" 2>/dev/null || echo '')" "$ts" "$status" "$criteria_json"

    echo "--------------------------------------------------"
    echo "VERIFICATION RESULT: $status"
    echo "STATUS: $status" >> "$rlog"
    echo "Evidence: $ed"

    case "$status" in
        "VERIFIED COMPLETE") return 0 ;;
        *) return 1 ;;
    esac
}

# ---------------------------------------------------------------------------
# Report task status from recorded evidence
# ---------------------------------------------------------------------------
cmd_status() {
    tid="$1"
    mf="$(evid_dir "$tid")/manifest.json"
    [ -e "$mf" ] || { echo "error: no evidence for task $tid" >&2; return 1; }
    echo "Task: $tid"
    echo "Status: $(python3 "$EVIDENCE_PY" read-record "$mf" status)"
    echo "Git commit: $(python3 "$EVIDENCE_PY" read-record "$mf" git_commit)"
    echo "Timestamp: $(python3 "$EVIDENCE_PY" read-record "$mf" timestamp)"
    echo "Criteria:"
    python3 "$EVIDENCE_PY" read-record "$mf" criteria | python3 -c '
import json,sys
data=json.load(sys.stdin)
for c in data:
    cid=c.get("id","")
    verd=c.get("verdict","")
    mand=c.get("mandatory",True)
    val=c.get("evidence_valid",False)
    print("  %s: %s (mandatory=%s, valid=%s)" % (cid, verd, mand, val))
'
}

# ---------------------------------------------------------------------------
# Legacy generic gate (kept for backward compatibility)
# ---------------------------------------------------------------------------
cmd_all() {
    profile="${2:-all}"
    tid="${TASK_ID:-legacy-$(date +%Y%m%d-%H%M%S)}"
    ed="$(evid_dir "$tid")"
    mkdir -p "$ed"
    rlog="$ed/results.log"
    : > "$rlog"

    exec > >(tee -a "$rlog") 2>&1

    echo "=== theOS Agent Verification Gate (legacy generic profile) ==="
    echo "Task ID: $tid"
    echo "Profile: $profile"
    echo "Timestamp: $(now)"
    echo "--------------------------------------------------"

    status=0

    run_check() {
        name="$1"; shift
        echo "[$name] Running: $*"
        if "$@"; then
            echo "[$name] STATUS: PASSED"
            echo "$name: PASSED" >> "$ed/summary.log"
        else
            code=$?
            echo "[$name] STATUS: FAILED (exit $code)"
            echo "$name: FAILED" >> "$ed/summary.log"
            status=1
        fi
    }

    if [ "$profile" = "all" ] || [ "$profile" = "config" ]; then
        run_check "config-validation" make -C "$ROOT" check-config
    fi
    if [ "$profile" = "all" ] || [ "$profile" = "test" ]; then
        run_check "rust-build" make -C "$ROOT" build
        run_check "rust-tests" make -C "$ROOT" test
    fi
    if [ "$profile" = "all" ] || [ "$profile" = "install" ]; then
        tmp_prefix="/tmp/theos-verify-$tid/.local"
        tmp_config="/tmp/theos-verify-$tid/.config"
        run_check "install-simulation" sh -c "rm -rf /tmp/theos-verify-$tid && make -C '$ROOT' install PREFIX='$tmp_prefix' CONFIG_HOME='$tmp_config'"
        run_check "installed-niri-validation" niri validate -c "$tmp_config/niri/config.kdl"
        rm -rf "/tmp/theos-verify-$tid"
    fi

    echo "--------------------------------------------------"
    if [ "$status" -eq 0 ]; then
        echo "VERIFICATION RESULT: VERIFIED COMPLETE (generic profile only)"
        echo "STATUS: VERIFIED COMPLETE (generic profile only)" >> "$ed/summary.log"
    else
        echo "VERIFICATION RESULT: VERIFICATION FAILED (generic profile only)"
        echo "STATUS: VERIFICATION FAILED (generic profile only)" >> "$ed/summary.log"
    fi

    echo ""
    echo "NOTE: This generic profile validates syntax, build, and install only."
    echo "      It does NOT verify task-specific acceptance criteria."
    echo "      Use 'verify.sh task <TASK_ID>' for criterion-level verification."

    exit "$status"
}

# ---------------------------------------------------------------------------
# Dispatch
# ---------------------------------------------------------------------------
case "$MODE" in
    init)          cmd_init "$2" "$3" ;;
    task)          verify_task "$2" ;;
    criterion)     verify_criterion "$2" "$3" ;;
    status)        cmd_status "$2" ;;
    all|test|config|install) cmd_all "$MODE" "${2:-}" ;;
    *)             echo "usage: $0 {init|task|criterion|status|all|test|config|install}" >&2; exit 2 ;;
esac
