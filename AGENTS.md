# AGENTS.md — Authoritative Repository Agent Policy & Protocol

This document is the **single source of truth** for AI coding agents operating in this repository. All agent configurations and instructions must defer to and enforce this policy.

---

## 1. Core Principles

- **Evidence over Confidence:** Never claim success without verification.
- **Verification Strength Matches Task:** UI, shell, and visual changes require runtime/observable validation; code changes require tests and builds. Generic checks never substitute for criterion-specific verification (build != runtime, unit test != visual, valid config != behavior).
- **Failures Must Not Be Concealed:** Fallbacks must be tested independently and must not hide underlying primary failures.
- **No Speculative Loops:** On repeated failure, stop guessing, inspect logs, reproduce, diagnose root cause, and verify the fix.

---

## 2. Mandatory Development Lifecycle

For every task, follow these phases strictly:

### Phase A — Understand

Inspect files, architecture, documentation, and existing verification tools. Never assume or rely solely on past completion reports.

### Phase B — Define Acceptance Criteria

Translate requests into observable outcomes (e.g., *“When icon resolution fails, fallbackText is rendered with non-zero dimensions”*). Write them as a task definition under `docs/verification/tasks/<TASK_ID>.yaml` using the schema in `docs/verification/tasks/TASK_SCHEMA.md`.

### Phase C — Diagnose (Bug Fixes)

Reproduce, inspect logs, trace execution paths, and establish root cause with evidence before editing code.

### Phase D — Implement

Make minimal, clean changes adhering to project style, performance budgets (< 300 MB combined RAM), and architecture.

### Phase E — Verify

Run criterion-level verification for the task:

```sh
make verify-task TASK_ID=<task-id>
# or directly:
sh scripts/agent/verify.sh task <task-id>
```

Every acceptance criterion needs its own verification record: identified, executed, exit status captured, output captured, evidence artifacts recorded. Generic `make verify` (config/test/install profiles) cannot override failed or missing criterion checks.

Assumptions, unexecuted tests, and plans do not count as verification.

### Phase F — Review

Inspect diffs, verify acceptance criteria, check edge cases, and ensure existing functionality remains intact. Confirm the evidence directory under `docs/evidence/<TASK_ID>/` contains per-criterion `record.json` files with valid verdicts.

### Phase G — Report

Classify completion honestly using the completion status model (section 4). The status is derived from actual recorded outcomes, never manually chosen.

---

## 3. Completion Status Model

Every task report must conclude with exactly one of these statuses:

| Status | Meaning |
|--------|---------|
| **VERIFIED COMPLETE** | Every mandatory criterion passes with valid evidence; every optional criterion passes or is not applicable. |
| **IMPLEMENTED, PARTIALLY VERIFIED** | Some criteria verified; none failed. Remaining criteria not yet run or blocked. |
| **IMPLEMENTED, VERIFICATION FAILED** | At least one mandatory criterion failed or its evidence is invalid/insufficient. |
| **INCOMPLETE** | No criteria have been executed. |
| **BLOCKED** | A mandatory criterion could not run due to environment. |

Report status must match the derived status in `docs/evidence/<TASK_ID>/manifest.json`.

---

## 4. Evidence Requirements

- Evidence is tied to source state: git commit, modified files, command, timestamp, exit status.
- Stale evidence is detected and invalidated after source changes (commit change or modification of `task.source_paths` files).
- Missing, empty, invalid, unrelated, or insufficient mandatory evidence must be rejected.
- UI/runtime evidence requires actual app launch, component init, runtime diagnostics, rendered output, state-specific visual evidence. Screenshots via native Wayland tools, configurable, privacy-aware, never mock/simulated.
- Bug fixes require reproduction + root cause + correction + regression verification.
- Performance changes require actual measurements.

---

## 5. Strict Rules Against False Success Claims

Agents **MUST NOT** claim a task is *fixed*, *working*, *verified*, *complete*, or *fully functional* unless the verification gate or direct observation has proven it.

- **Invalid:** *"The icon rendering is fixed."* (When only QML code was edited.)
- **Invalid:** *"make verify passes, so the task is done."* (Generic checks don't verify task-specific criteria.)
- **Valid:** *"The source was modified. Criterion-level verification passed: all three criteria recorded with valid evidence, status VERIFIED COMPLETE."*

---

## 6. Repeated-Failure Protocol

When a user reports that a previous fix failed:

1. Treat previous success claims as **disproven**.
2. Stop repeating explanations or applying speculative patches.
3. Inspect current repository and installed state.
4. Reproduce the failure and analyze diagnostics.
5. Explain the root cause before fixing.
6. Verify the correction against the failing condition.

---

## 7. Verification Tooling

| Tool | Purpose |
|------|---------|
| `scripts/agent/verify.sh` | Criterion-level verification gate & evidence runner |
| `scripts/agent/evidence.py` | JSON record/manifest handling, staleness detection, status derivation |
| `scripts/agent/test_enforcement.py` | Adversarial self-test (14 false-positive scenarios) |
| `docs/verification/tasks/` | Task definition files (YAML schema) |
| `docs/evidence/<TASK_ID>/` | Per-task evidence store |
| `Makefile` targets: `verify-task`, `verify-status`, `verify-enforcement` | Mechanical entry points |

Modes of `verify.sh`:
- `init <TASK_ID> "<DESC>"` — create a new task definition
- `task <TASK_ID>` — verify all criteria, record evidence, derive status
- `criterion <TASK_ID> <CRITERION_ID>` — verify a single criterion
- `status <TASK_ID>` — report recorded completion status
- `all|test|config|install` — legacy generic gate (syntax/build/install only)
