# RFC-0000: Feature Title

- **RFC Number**: `0000`
- **Tracking Issue**: `#<issue-number>`
- **Formal Spec Module**: `specs/Protocol/<Module>.lean`
- **Proof Module**: `proofs/Protocol/<Module>Proofs.lean`
- **Status**: `Draft (RFC Phase)` | `Approved` | `Implemented & Verified`

---

## 1. Summary & Motivation

Explain **why** this protocol capability or subsystem change is needed and what problem it solves.

## 2. Protocol & Subsystem Design

Describe the wire formats, state transitions, API boundaries, and failure modes.

## 3. Formal Specification & Security Invariants (`specs/`)

List every security invariant or state-machine property modeled in `specs/`:

| Invariant ID | Lean 4 / F* Theorem Name | Property Description | Phase 1 Status (`spec-rfc`) | Phase 2 Status (`proof-strict`) |
| :--- | :--- | :--- | :--- | :--- |
| `INV-1` | `Protocol.valid_transition_preserves_balance` | State transitions never create or destroy value | Typechecked (`sorry` allowed) | Discharged (0 `sorry`) |

## 4. Conformance Test Vectors (`tests/vectors/`)

Specify the deterministic test cases emitted by the executable specification for language-level conformance testing in `src/`.

## 5. Backwards Compatibility & Security Considerations

Document upgrade paths, threat model assumptions, and trusted computing base (TCB) impact.
