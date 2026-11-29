# theOS Criterion-Level Task Definition Schema

Task definitions live under `docs/verification/tasks/<TASK_ID>.yaml`. Each file
declares one task with a list of acceptance criteria. The verification gate
(`scripts/agent/verify.sh task <TASK_ID>`) runs each criterion's
`verification_method`, records structured evidence, and derives a completion
status from the actual recorded outcomes.

## Top-level structure

```yaml
task:
  id: task-20261126-XXXXXX        # unique identifier; matches the file name
  description: "Human-readable summary of the task"
  source_paths:                    # files whose changes invalidate evidence
    - osd/src/icon.rs
    - osd/Cargo.toml
  criteria:
    - id: crit-1                   # unique within the task
      description: "Acceptance criterion in plain language"
      expected_outcome: "What success looks like (observable)"
      verification_method: "shell command that verifies the criterion"
      evidence_type: unit          # unit | build | config | runtime | visual | install | performance
      mandatory: true              # false = optional criterion
      required_evidence:           # evidence types that must be present
        - exit_status
        - command_output
      expected_output: "substring that must appear in command output"  # optional
```

## Fields

| Field | Required | Meaning |
|-------|----------|---------|
| `task.id` | yes | Stable task ID; also the evidence directory name |
| `task.description` | yes | Plain-language summary |
| `task.source_paths` | no | Source files whose modification invalidates recorded evidence |
| `task.criteria[].id` | yes | Stable criterion ID |
| `task.criteria[].description` | yes | What the criterion checks |
| `task.criteria[].expected_outcome` | yes | Observable success condition |
| `task.criteria[].verification_method` | yes | Shell command whose exit status/output is the evidence |
| `task.criteria[].evidence_type` | no | Category: unit, build, config, runtime, visual, install, performance |
| `task.criteria[].mandatory` | no | Default `true`. Optional criteria don't block VERIFIED COMPLETE |
| `task.criteria[].required_evidence` | no | Evidence types that must exist: `exit_status`, `command_output`, `artifact` |
| `task.criteria[].expected_output` | no | Substring that must appear in stdout/stderr for a pass |

## Evidence layout

Running `verify.sh task <TASK_ID>` produces:

```
docs/evidence/<TASK_ID>/
  manifest.json     task metadata + derived status + per-criterion summary
  results.log       human-readable per-criterion results
  summary.log       one-line per-criterion verdicts
  criteria/<CRITERION_ID>/
    record.json     structured record: command, exit status, output, git
                    commit, modified files, artifacts, verdict, validity
    output.log      raw command output
    artifacts/      evidence artifacts (screenshots, measurements, ...)
```

## Staleness

Evidence is automatically invalidated (re-run on next verification) when:
- `git rev-parse HEAD` differs from the commit recorded in the evidence, or
- any file listed in `task.source_paths` is modified in the working tree.

## Completion status (derived, never manually chosen)

- **VERIFIED COMPLETE** — every mandatory criterion passes with valid evidence,
  and every optional criterion passes or is not applicable.
- **IMPLEMENTED, PARTIALLY VERIFIED** — some criteria verified, none failed;
  remaining criteria not yet run or blocked.
- **IMPLEMENTED, VERIFICATION FAILED** — at least one mandatory criterion
  failed or its evidence is invalid/insufficient.
- **INCOMPLETE** — no criteria have been executed.
- **BLOCKED** — a mandatory criterion could not run due to environment.

Generic `make verify` (config/test/install profiles) never overrides a failed
or missing criterion check.
