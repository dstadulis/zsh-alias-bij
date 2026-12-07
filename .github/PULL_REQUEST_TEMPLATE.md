## Summary & Tracking Issue

- **Closes / Refs**: `#<issue-number>`
- **Branch Tier**:
  - [ ] `Phase 1 (spec-*): RFC & Trusted Spec (sorry allowed in specs/)`
  - [ ] `Phase 2 (issue-*): Implementation, Tests, Scripts & Nix Packaging`
  - [ ] `Phase 2 (proof-*): Strict Formal Proofs in proofs/ (0 sorry)`
  - [ ] `Governance (gov-*): TCB, CI, Makefile, or Agent Governance`
- **RFC Design Doc**: `docs/specs/<NNNN>-<slug>.md` (if applicable)

## Verification & Hygiene Checklist

- [ ] **Linear Atomic Commits**: Zero merge commits; every commit matches `<subsystem>: <lowercase imperative summary>` (`<= 72` chars, no trailing period), uses an allowed subsystem (`docs`, `specs`, `proofs`, `src`, `tests`, `build`, `ci`, `agents`, `nix`, `scripts`), includes a non-empty explanatory body after a blank line, and bisects cleanly.
- [ ] **TCB & Phase-Isolation Boundary**:
  - On `issue-*` PRs: changes are strictly confined to `src/`, `tests/`, `scripts/`, `nix/`, `flake.nix`, `flake.lock`, `README.md`, and exact `specs/traceability.json` (`proofs/`, `specs/*.lean`, `docs/specs/`, and governance TCB were **not** modified).
  - On `proof-*` PRs: changes are strictly confined to `proofs/`.
  - On `spec-*` PRs: changes are strictly confined to `specs/`, `docs/specs/`, `docs/architecture/`, and `tests/vectors/`.
  - On `gov-*` PRs: `specs/` (except exact `specs/traceability.json`) and `docs/specs/` were **not** modified, and no shadow `GNUmakefile`/`makefile` exists.
- [ ] **Security & Drift Gates**: `make test-security` and `make check-drift-rfc` (Phase 1 `spec-*` / Draft PR) or `make check-drift` (Phase 2 / Governance Ready PR) pass.
- [ ] **Formal Verification Gate**:
  - Phase 1 (`spec-*` / Draft PR): `make spec-rfc` passes.
  - Phase 2 / Governance (`issue-*`, `proof-*`, `gov-*` Ready PR): `make check-all` (including `make proof-strict` with `lean` pinned via `lean-toolchain`) passes with **zero** `sorry`, `admit`, `sorryAx`, `axiom`, `unsafe`, `partial`, `implemented_by`, `extern`, or `#exit`.
