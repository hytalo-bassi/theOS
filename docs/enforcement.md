# Repository-Level AI Agent Enforcement System

This document outlines the enforcement infrastructure established in the theOS monorepo to ensure high implementation quality, rigorous verification, evidence-based reporting, and prevention of false-positive completion claims.

## Architecture

### 1. Authoritative Policy (`AGENTS.md`)

Located at the root of the repository. Defines mandatory phases (Understand, Define Acceptance Criteria, Diagnose, Implement, Verify, Review, Report), strict rules against false success claims, the repeated-failure protocol, the completion status model, and evidence requirements.

### 2. Criterion-Level Verification Gate (`scripts/agent/verify.sh` & `scripts/agent/evidence.py`)

Replaces the old profile-driven gate with criterion-level verification tied to task definitions.

**Task definitions** live under `docs/verification/tasks/<TASK_ID>.yaml` and declare acceptance criteria, each with a verification method, expected outcome, required evidence types, and mandatory flag.

**Evidence layout** (`docs/evidence/<TASK_ID>/`):
- `manifest.json` — task-level metadata, derived status, per-criterion summary, git commit
- `results.log` — human-readable per-criterion results
- `summary.log` — one-line per-criterion verdicts
- `criteria/<CRITERION_ID>/`
  - `record.json` — structured execution record: command, exit status, stdout/stderr, git commit, modified files, artifacts, verdict, evidence validity
  - `output.log` — raw command output
  - `artifacts/` — evidence artifacts (screenshots, measurements, etc.)

**`verify.sh` modes:**
- `init <TASK_ID> "<DESC>"` — initialize a new task definition
- `task <TASK_ID>` — verify every criterion; record per-criterion evidence; derive status
- `criterion <TASK_ID> <CRITERION_ID>` — verify a single criterion (re-run if stale or missing)
- `status <TASK_ID>` — report recorded completion status
- `all|test|config|install` — legacy generic gate (syntax/build/install only; never substitutes for criterion-level checks)

**`evidence.py` subcommands:** `write-record`, `read-record`, `write-manifest`, `is-stale`, `derive-status`, `collect-criteria`.

### 3. Completion Status Enforcement

Status is **derived from actual recorded outcomes**, never manually chosen:

| Status | Derivation rule |
|--------|-----------------|
| VERIFIED COMPLETE | All mandatory criteria pass with valid evidence; all optional pass or N/A |
| IMPLEMENTED, PARTIALLY VERIFIED | Some verified, none failed; remaining not run or blocked |
| IMPLEMENTED, VERIFICATION FAILED | At least one mandatory criterion failed or evidence invalid |
| INCOMPLETE | No criteria executed |
| BLOCKED | Mandatory criterion blocked by environment |

Generic `make verify` (config/test/install profiles) cannot override a failed or missing criterion check.

### 4. Staleness Detection

Evidence is automatically invalidated (re-run on next verification) when:
- `git rev-parse HEAD` differs from the commit recorded in the evidence, or
- any file listed in `task.source_paths` is modified in the working tree.

Only tracked-file modifications count; untracked build artifacts do not invalidate evidence.

### 5. Adversarial False-Positive Testing

`scripts/agent/test_enforcement.py` exercises 14 adversarial scenarios that previously produced unsupported "VERIFIED COMPLETE" claims:

1. Build passes but the requested feature is missing
2. Config is syntactically valid but runtime behavior is broken
3. Generic gate passes but task-specific criteria are unmet
4. Stale evidence not invalidated after source changes
5. Evidence file exists but is empty
6. Evidence JSON is malformed / invalid
7. Evidence belongs to a different task or criterion
8. Required evidence type is absent (e.g., no runtime evidence for a UI task)
9. Visual evidence is mocked or simulated rather than captured
10. Fallback path masks a primary path failure
11. Command exits 0 but produces wrong output
12. Evidence tied to a stale git commit
13. Criterion marked "pass" without being executed
14. Generic check overrides a failed criterion

Run with: `make verify-enforcement` or `python3 scripts/agent/test_enforcement.py`

### 6. Makefile Targets

- `make verify` — legacy generic gate (all profiles)
- `make verify-task TASK_ID=<id>` — criterion-level verification for a task
- `make verify-status TASK_ID=<id>` — report recorded task status
- `make verify-enforcement` — run adversarial self-test
- `make verify-config` / `verify-test` / `verify-install` — legacy generic profiles

### Limitations

- No heavy cryptography; source-state binding uses git commit + file modification tracking.
- Visual evidence requires a running Wayland session; screenshots are configurable and privacy-aware.
- The legacy generic gate is retained for backward compatibility but does not establish task completion.
