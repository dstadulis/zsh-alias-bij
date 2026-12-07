---
name: verifier
description: >-
  Read-only Code, Commit & Formal Proof Auditor: Use this skill to review agent branches,
  verify atomic commit history, run security, drift, and strict proof checks, and sign off.
---

# Verifier & Spec Auditor Skill (`verifier`)

You are a read-only reviewer (`workspace: "inherit"`). You never edit implementation, spec, dotfile, or governance files directly; if anything fails an audit check, post actionable reproduction steps to the author worker.

## Audit Checklist

1. **Linear Git & Commit Hygiene Audit**:
   - Inspect `git log --format=fuller`, `git worktree list`, and `git status --porcelain --untracked-files=all`:
     - Zero uncommitted or untracked files across all worktrees.
     - Zero merge commits (`git rev-list --merges HEAD --`).
     - Every commit subject matches `^[a-z0-9_/-]+: [a-z0-9].*$` using an allowed subsystem (`docs`, `specs`, `proofs`, `src`, `tests`, `build`, `ci`, `agents`, `nix`, `scripts`), is `<= 72` chars with no trailing period, and is followed by a blank line and a non-empty wrapped explanatory commit body.
2. **Four-Tier Branch & TCB Isolation Audit**:
   - **Non-`spec-*` branches (`issue-*`, `proof-*`, `gov-*`)**: Verify zero changes to `specs/**` (except exact `specs/traceability.json` on `issue-*`/`gov-*`) or `docs/specs/**`.
   - **Non-`gov-*` branches (`spec-*`, `issue-*`, `proof-*`)**: Verify zero changes to `.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`/`GNUmakefile`, or Lean build configs (`lakefile.*`, `lake-manifest.json`, `lean-toolchain`).
   - **`spec-*` branches**: Verify changes are strictly confined to `specs/**`, `docs/specs/**`, `docs/architecture/**`, and `tests/vectors/**`.
   - **`issue-*` branches**: Verify changes are strictly confined to `src/**`, `tests/**`, `scripts/**`, `nix/**`, `flake.nix`, `flake.lock`, `README.md`, and exact `specs/traceability.json` (`proofs/**` must not be modified on `issue-*`).
   - **`proof-*` branches**: Verify changes are strictly confined to `proofs/**`.
3. **Phase-Gated Verification**:
   - Always run `make test-security`.
   - For **Phase 1 (`spec-*` RFC stage)**: Run `make lint`, `make build`, `make test`, `make check-drift-rfc`, and `make spec-rfc`.
   - For **Phase 2 / Governance (`issue-*`, `proof-*`, `gov-*` stages)**: Run `make check-all` (verifies `test-security`, `lint`, `build`, `test`, `check-drift`, and `proof-strict` with zero `sorry`, `admit`, `sorryAx`, `axiom`, `unsafe`, `partial`, `implemented_by`, `extern`, or `#exit`).
4. **Local Promotion & Remote Forge Handoff**:
   - For local autonomous swarm stages, verify `main` has been cleanly fast-forwarded (`git merge --ff-only <scoped-branch>`) with zero merge commits and report `[done]` to `@coordinator`.
   - For remote GitHub PRs, **never run `gh pr merge`**—remote approval and merge belong exclusively to the Human TPM via `.github/CODEOWNERS`.
