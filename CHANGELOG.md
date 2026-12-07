# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Planned
- Phase 1 RFC (`RFC-0001`), Lean 4 formal specification of the 26-letter uppercase `A`–`Z` Unix utility alias bijection, and deterministic JSON conformance vectors.
- Phase 2 machine-checked zero-`sorry` Lean 4 proofs (`proofs/`), Oh My Zsh plugin (`src/plugins/unix-aliases/unix-aliases.plugin.zsh`), conformance & Powerlevel10k zero-output test runner (`tests/test_unix_aliases.zsh`), idempotent installer/uninstaller (`scripts/`), and Nix flake/package definitions (`flake.nix`, `nix/`).

## [0.1.0] - 2026-12-06

### Added
- Declarative Zsh & Lean 4 repository governance (`.agents/project.json`, `Makefile` with `check-drift-rfc` and `check-drift`, and pinned `lean-toolchain` `leanprover/lean4:v4.36.0`).
- Mechanical 4-tier Trusted Computing Base (TCB) branch isolation (`spec-*`, `issue-*`, `proof-*`, `gov-*`) and local `--ff-only` promotion gate onto `main` (`.agents/hooks.json`, `guard-trusted-specs.sh`, `guard-git-workflow.sh`, `enforce-clean-git-tree.sh`).
- Fail-closed Lean 4 proof soundness and SHA-256 traceability validators (`check-proof-axioms.sh`, `check-traceability.sh`) backed by a 267-assertion adversarial security regression suite (`test-security-gates.sh`).
- Hardened Ubuntu GitHub Actions CI workflows (`ci-code.yml`, `ci-formal-proofs.yml`) provisioning `zsh`, `jq`, and pinned Lean 4 via `elan`, plus Dependabot, `CODEOWNERS`, `SECURITY.md`, `CODE_OF_CONDUCT.md`, `.gitattributes`, and issue/PR templates.
