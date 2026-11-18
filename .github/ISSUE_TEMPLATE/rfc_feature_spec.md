---
name: Feature / Protocol RFC
about: Propose a new feature or formal bijection invariant starting with a Phase 1 Design Doc & Formal Spec
title: "rfc: <short summary>"
labels: ["phase-1-rfc", "needs-spec"]
---

## 1. Problem & Motivation

Describe the plugin capability, utility mapping, or formal invariant goal.

## 2. Target Subsystem & Security Invariants

List the safety/bijection properties that `spec-architect` should formalize in `specs/`.

## 3. Two-Phase Agent Execution Plan

- [ ] **Phase 1 (`spec-<issue>-<slug>`)**: Commit `docs/specs/NNNN-<slug>.md`, `specs/` formal model, and `tests/vectors/` (`make spec-rfc`, `make test-security`, zero edits to `src/`, `proofs/`, `scripts/`, `nix/`, or governance TCB) & obtain sign-off.
- [ ] **Phase 2 (`issue-<issue>-<slug>` & `proof-<issue>-<slug>`)**: Implement in `src/`, `tests/`, `scripts/`, `nix/` (locked out of `specs/*.lean`, `docs/specs/`, `proofs/`, and governance TCB), discharge all `sorry` proofs in `proofs/`, and pass `make check-all` (`test-security`, `lint`, `build`, `test`, `check-drift`, `proof-strict`).
