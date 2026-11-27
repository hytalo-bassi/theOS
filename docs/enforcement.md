# Repository-Level AI Agent Enforcement System

This document outlines the enforcement infrastructure established in the theOS monorepo to ensure high implementation quality, rigorous verification, evidence-based reporting, and prevention of false-positive completion claims.

## Architecture

1. **Authoritative Policy (`AGENTS.md`)**:
   Located at the root of the repository. It defines mandatory phases (Understand, Define Acceptance Criteria, Diagnose, Implement, Verify, Review, Report), strict rules against false success claims, the repeated-failure protocol, and the completion status model.

2. **Verification Gate (`scripts/agent/verify.sh` & `Makefile`)**:
   Provides a persistent, mechanically enforceable entry point for project validation:
   - `make verify` — Runs the full verification gate (config validation, build, unit tests, integration tests, install simulation, and installed Niri configuration validation).
   - `make verify-config` — Validates YAML configurations and shell scripts.
   - `make verify-test` — Builds and runs the Rust test suite.
   - `make verify-install` — Simulates user-local installation and validates installed tree structures.

3. **Evidence & Traceability (`docs/evidence/`)**:
   Each verification run records timestamped execution logs, command exit statuses, and check summaries into task-specific evidence folders.

4. **Completion Status Enforcement**:
   Agents are strictly prohibited from reporting "VERIFIED COMPLETE" unless all acceptance criteria are met and actual verification evidence is recorded.
