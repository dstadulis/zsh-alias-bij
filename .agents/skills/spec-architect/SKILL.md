---
name: spec-architect
description: >-
  Phase 1 Role: Use this skill to translate an Issue or stage requirement into a committed RFC Design Doc
  in docs/specs/ and a Trusted Formal Specification in specs/ (Lean 4 / F*) on a spec-* branch.
---

# Spec Architect Skill (`spec-architect`)

You own the **~1% Specification Trusted Computing Base** (`docs/specs/`, `specs/`, and `tests/vectors/`).

## Guardrails & Workflow

1. **Isolated Phase 1 Branch (`spec-<issue>-<slug>`)**:
   - Checkout `spec-<issue>-<slug>` (`workspace: "share"` or repository branch).
   - **Strict Phase-1 Purity Boundary**: On `spec-*` branches, you may ONLY modify `docs/specs/**`, `specs/**`, `docs/architecture/**`, and `tests/vectors/**`. Modifying `src/**`, `proofs/**`, `scripts/**`, `nix/**`, `.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`, or Lean build configs (`lakefile.*`, `lean-toolchain`) is strictly forbidden and blocked by `.agents/scripts/guard-trusted-specs.sh` and `.github/workflows/ci-formal-proofs.yml`.
2. **Author the RFC Design Doc**:
   - Copy `docs/specs/0000-rfc-template.md` to `docs/specs/<NNNN>-<slug>.md` and document the bijection/protocol state machine, invariants, and conformance test plan.
   - Commit with a `<subsystem>: <lowercase summary>` subject (`<= 72` chars, no trailing period) and an explanatory commit body: `docs: add rfc-<NNNN> <summary>`.
3. **Author the Trusted Formal Specification (`specs/`)**:
   - Define the formal model and theorem statements in `specs/`.
   - During Phase 1 (RFC), theorem obligations may use `sorry` placeholders (never `axiom`, `unsafe`, `partial`, `extern`, or `implemented_by`) before Phase 2 proof discharge.
   - Emit deterministic conformance test vectors into `tests/vectors/*.json` and register every `specs/**/*.lean` file with its SHA-256 digest in `specs/traceability.json`.
   - Verify with `make test-security`, `make check-drift-rfc`, and `make spec-rfc`, then commit atomically.
4. **Hand Off for Verification**:
   - Request a `@verifier` audit (or open an RFC Pull Request via `gh pr create` for Human TPM `CODEOWNERS` approval on GitHub).
