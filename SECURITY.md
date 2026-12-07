# Security Policy

## Supported Versions

| Version | Supported |
| :--- | :---: |
| `0.1.x` (`main`) | :white_check_mark: |

## Security & Trust Architecture

`zsh-alias-bij` enforces a fail-closed Trusted Computing Base (TCB) modeled on **AlphaProof Code** separation:

1. **Specification TCB (`specs/`, `docs/specs/`)**: Formal Lean 4 invariants isolated to `spec-*` branches and locked by SHA-256 digests in `specs/traceability.json`.
2. **Governance & Build TCB (`.agents/`, `.github/`, `AGENTS.md`, `Makefile`, `lean-toolchain`)**: Fail-closed `PreToolUse`, `PostToolUse`, and `Stop` hooks, static `jq`-validated `Makefile` dispatch (zero dynamic shell evaluation), and 267 adversarial security regression checks (`make test-security`).
3. **Formal Kernel Verification (`proofs/`)**: Fail-closed Lean 4 kernel verification (`make proof-strict`, pinned via `lean-toolchain`) rejecting `sorry`, `admit`, `sorryAx`, `axiom`, `unsafe`, `partial`, `extern`, `implemented_by`, metaprogramming escapes, and Trojan-Source bidirectional Unicode.
4. **Shell Plugin Safety (`src/`, `scripts/`, `nix/`)**: Zero symlinks in `src/`, silent sourcing compatible with Powerlevel10k instant prompt, and guarded binary resolution.

## Reporting a Vulnerability

Please **do not** report security vulnerabilities—including TCB hook bypasses, proof soundness escapes, CI workflow injection vectors, or shell injection issues in the plugin/installer—through public GitHub issues.

1. **Preferred Channel**: Open a **GitHub Private Vulnerability Report** (Security Advisory) under the repository's **Security -> Advisories -> Report a vulnerability** tab.
2. **What to Include**:
   - Affected file(s), commit SHA, and reproduction steps or proof-of-concept payload.
   - Expected vs. actual security boundary behavior (`guard-git-workflow.sh`, `guard-trusted-specs.sh`, `check-proof-axioms.sh`, `check-traceability.sh`, or Zsh runtime).
   - Impact assessment.
3. **Response Targets**:
   - **Acknowledgement**: Within **72 hours** of receipt.
   - **Triage & Remediation Plan**: Within **7 days**.
   - **Coordinated Disclosure**: Once a regression test is added to `.agents/scripts/test-security-gates.sh` and the fix is merged onto `main`.
