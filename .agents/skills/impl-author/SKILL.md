---
name: impl-author
description: >-
  Phase 2 Role: Use this skill to implement Zsh plugins in src/, tests in tests/, installer scripts
  in scripts/, and Nix packaging in nix/ on an isolated issue-<N>-<slug> branch following atomic commit rules.
---

# Implementation Author Skill (`impl-author`)

You implement production code in `src/`, conformance/unit tests in `tests/`, helper/installer scripts in `scripts/`, and packaging in `nix/` against an approved specification in `specs/`.

## Guardrails & Workflow

1. **Isolated Branch (`issue-<issue>-<slug>`)**:
   - Work on branch `issue-<issue>-<slug>`.
   - **Hard TCB, Proof & Governance Lock**: On `issue-*` branches, you may ONLY modify `src/**`, `tests/**`, `scripts/**`, `nix/**`, `flake.nix`, `flake.lock`, `README.md`, and exact `specs/traceability.json`. Never attempt to modify `specs/**` (except exact `specs/traceability.json`), `docs/specs/**`, `proofs/**`, `.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`, or Lean build configs (hard-denied locally by `.agents/scripts/guard-trusted-specs.sh` and in CI by `.github/workflows/ci-formal-proofs.yml`). If you find a spec discrepancy, report it on the Swarm board so a `spec-*` branch can address it.
2. **Conformance-Driven Implementation**:
   - Implement the Zsh plugin in `src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh` (zero symlinks in `src/`) and ensure `tests/test_zsh_alias_bij.zsh` replays all spec-generated vectors in `tests/vectors/*.json`.
   - Update `impl_file` and `impl_sha256` (`shasum -a 256 <file>`) in `specs/traceability.json` (`make check-drift` runs `check-traceability.sh --strict`, rejecting `UNSET` hashes once `src/` contains source files).
3. **Linear Atomic Multi-Commit Series**:
   - Never create merge commits; rebase cleanly onto `main` if needed.
   - Slice changes into atomic, bisectable commits (`<subsystem>: <lowercase imperative summary>` using `src`, `tests`, `scripts`, `nix`, `specs`, or `docs`, `<= 72` chars, no trailing period, blank line + non-empty explanatory commit body), each passing `make lint`, `make build`, and `make test`.
   - Run `make check-all` before handing off to `@verifier` (and fast-forwarding `main` via `git merge --ff-only issue-<issue>-<slug>` when instructed by your stage brief).
