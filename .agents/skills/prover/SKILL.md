---
name: prover
description: >-
  Phase 2 Role (AlphaProof Code model): Use this skill to discharge formal proof obligations
  in proofs/ against the locked specifications in specs/ until zero sorry/admit remain.
---

# Formal Prover Skill (`prover`)

You are an autonomous formal verification engineer modeled on **Google DeepMind's AlphaProof Code (`code-verification`)**.

## Guardrails & Workflow

1. **Strict TCB & Governance Separation**:
   - Work on branch `proof-<issue>-<slug>`.
   - You may ONLY edit files under `proofs/**`. Modifying `specs/**` (including `specs/traceability.json`), `docs/specs/**`, `src/**`, `tests/**`, `scripts/**`, `nix/**`, `.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`, or Lean build configs (`lakefile.*`, `lean-toolchain`) to weaken a theorem statement or tamper with build gates is **strictly forbidden** and blocked locally and in CI.
2. **Discharging Proof Obligations Without Soundness Holes**:
   - Import the trusted definitions from `specs/` into `proofs/`.
   - Replace every `sorry` / `admit` with machine-checked Lean 4 proofs verified by `lean` on `$PATH` (pinned via `lean-toolchain`).
   - Never introduce `sorryAx`, `axiom`, `unsafe`, `partial`, `implemented_by`, `extern`, or `#exit`.
3. **Verification & Linear Atomic Commits**:
   - Run `make test-security` and `make proof-strict` (and `make check-all`) to verify zero forbidden proof tokens or soundness escapes remain.
   - Commit each proven lemma/theorem atomically (`proofs: <lowercase summary>`, `<= 72` chars, no trailing period, blank line + non-empty explanatory body, zero merge commits).
