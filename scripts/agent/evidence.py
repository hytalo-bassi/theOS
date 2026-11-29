#!/usr/bin/env python3
"""theOS criterion-level evidence helpers.

Lightweight JSON record/manifest handling and staleness detection for the
agent verification gate. Uses git for source-state binding. No heavy
cryptography.

Subcommands:
  write-record <record_path> <criterion_id> <task_id> <command> <exit_status>
      <stdout> <stderr> <timestamp> <artifacts_json> <verdict> <evidence_valid>
  read-record <record_path> <field>
  write-manifest <manifest_path> <task_id> <description> <timestamp> <status>
      <criteria_json>
  is-stale <record_path> <recorded_commit> [<source_path>...]
  derive-status <criteria_json>
"""

import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path


def utc_now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def git_commit(root="."):
    try:
        return subprocess.run(
            ["git", "rev-parse", "HEAD"],
            cwd=root, capture_output=True, text=True, check=True,
        ).stdout.strip()
    except Exception:
        return "unknown"


def git_modified(root=".", paths=None):
    cmd = ["git", "status", "--porcelain"]
    if paths:
        cmd += ["--"] + list(paths)
    try:
        out = subprocess.run(cmd, cwd=root, capture_output=True, text=True, check=True).stdout
    except Exception:
        return []
    files = []
    for line in out.splitlines():
        line = line.strip()
        if not line:
            continue
        # Porcelain: XY path. Skip untracked (??) and ignored (!!) files
        # so build artifacts don't invalidate evidence.
        xy = line[:2]
        if xy.startswith("?") or xy.startswith("!"):
            continue
        path = line.split(" ", 1)[-1]
        if " -> " in path:
            path = path.split(" -> ")[-1]
        files.append(path)
    return files


def write_record(record_path, criterion_id, task_id, command, exit_status,
                 stdout, stderr, timestamp, artifacts, verdict, evidence_valid,
                 mandatory=True, root="."):
    record = {
        "criterion_id": criterion_id,
        "task_id": task_id,
        "command": command,
        "exit_status": exit_status,
        "stdout": stdout,
        "stderr": stderr,
        "timestamp": timestamp,
        "git_commit": git_commit(root),
        "source_state": {
            "commit": git_commit(root),
            "modified_files": git_modified(root),
            "dirty": len(git_modified(root)) > 0,
        },
        "artifacts": artifacts,
        "mandatory": mandatory,
        "verdict": verdict,
        "evidence_valid": evidence_valid,
    }
    p = Path(record_path)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(record, indent=2) + "\n")
    return record


def read_record(record_path):
    try:
        return json.loads(Path(record_path).read_text())
    except Exception:
        return None


def write_manifest(manifest_path, task_id, description, timestamp, status,
                   criteria, root="."):
    manifest = {
        "task_id": task_id,
        "description": description,
        "git_commit": git_commit(root),
        "modified_files": git_modified(root),
        "timestamp": timestamp,
        "status": status,
        "criteria": criteria,
    }
    p = Path(manifest_path)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(manifest, indent=2) + "\n")
    return manifest


def is_stale(record_path, recorded_commit, source_paths, root="."):
    """Return True if evidence is stale (source changed since recording)."""
    if not Path(record_path).exists():
        return False  # no evidence yet -> not stale, needs running
    try:
        current = subprocess.run(
            ["git", "rev-parse", "HEAD"], cwd=root,
            capture_output=True, text=True, check=True,
        ).stdout.strip()
    except Exception:
        return True
    if current != recorded_commit:
        return True
    if source_paths:
        try:
            out = subprocess.run(
                ["git", "status", "--porcelain", "--"] + list(source_paths),
                cwd=root, capture_output=True, text=True, check=True,
            ).stdout
            if out.strip():
                return True
        except Exception:
            pass
    return False


def derive_status(criteria):
    """Derive overall task status from criterion records.

    criteria: list of dicts with keys id, mandatory, verdict, evidence_valid.
    """
    if not criteria:
        return "INCOMPLETE"

    mandatory = [c for c in criteria if c.get("mandatory", True)]
    optional = [c for c in criteria if not c.get("mandatory", True)]

    def passed(c):
        return c.get("verdict") == "pass" and c.get("evidence_valid", False)

    mandatory_failed = any(
        c.get("verdict") == "fail" or not c.get("evidence_valid", False)
        for c in mandatory
    )
    mandatory_not_run = any(
        c.get("verdict") in ("not_run", "blocked") for c in mandatory
    )
    mandatory_passed = all(passed(c) for c in mandatory)

    optional_ok = all(
        passed(c) or c.get("verdict") == "not_applicable" for c in optional
    )

    if mandatory_failed:
        return "IMPLEMENTED, VERIFICATION FAILED"
    if mandatory_not_run:
        return "IMPLEMENTED, PARTIALLY VERIFIED"
    if mandatory_passed and optional_ok:
        return "VERIFIED COMPLETE"
    if mandatory_passed:
        return "IMPLEMENTED, PARTIALLY VERIFIED"
    return "INCOMPLETE"


def main():
    if len(sys.argv) < 2:
        print("usage: evidence.py <subcommand> ...", file=sys.stderr)
        sys.exit(2)

    sub = sys.argv[1]
    args = sys.argv[2:]
    root = "."

    if sub == "write-record":
        record_path, criterion_id, task_id, command, exit_status = args[0:5]
        stdout, stderr, timestamp, artifacts_json, verdict, evidence_valid = args[5:11]
        artifacts = json.loads(artifacts_json) if artifacts_json.strip() else []
        write_record(record_path, criterion_id, task_id, command, int(exit_status),
                     stdout, stderr, timestamp, artifacts, verdict,
                     evidence_valid == "true", root=root)
        print("ok")

    elif sub == "read-record":
        record_path, field = args
        rec = read_record(record_path)
        if rec is None:
            print("null")
        else:
            print(json.dumps(rec.get(field)))

    elif sub == "write-manifest":
        manifest_path, task_id, description, timestamp, status, criteria_json = args
        criteria = json.loads(criteria_json) if criteria_json.strip() else []
        write_manifest(manifest_path, task_id, description, timestamp, status,
                       criteria, root=root)
        print("ok")

    elif sub == "is-stale":
        record_path, recorded_commit = args[0:2]
        source_paths = args[2:]
        print("true" if is_stale(record_path, recorded_commit, source_paths, root=root) else "false")

    elif sub == "derive-status":
        criteria_json = args[0]
        criteria = json.loads(criteria_json) if criteria_json.strip() else []
        print(derive_status(criteria))

    elif sub == "collect-criteria":
        criteria_dir = args[0]
        criteria = []
        pdir = Path(criteria_dir)
        if pdir.exists():
            for rec_file in sorted(pdir.glob("*/record.json")):
                rec = read_record(rec_file)
                if rec is None:
                    continue
                criteria.append({
                    "id": rec.get("criterion_id", ""),
                    "mandatory": rec.get("mandatory", True),
                    "verdict": rec.get("verdict", "not_run"),
                    "evidence_valid": rec.get("evidence_valid", False),
                })
        print(json.dumps(criteria))

    else:
        print(f"unknown subcommand: {sub}", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
