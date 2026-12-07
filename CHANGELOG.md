# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2026-12-06

### Added
- **Specification TCB (`RFC-0001` & Lean 4 Model)**: Added [`docs/specs/0001-unix-az-alias-bijection.md`](./docs/specs/0001-unix-az-alias-bijection.md), [`specs/UnixAliases/Bijection.lean`](./specs/UnixAliases/Bijection.lean), deterministic conformance vectors ([`tests/vectors/unix_az_vectors.json`](./tests/vectors/unix_az_vectors.json)), and strict SHA-256 code-to-spec traceability ([`specs/traceability.json`](./specs/traceability.json)) formalizing the total 26-to-26 uppercase `A`–`Z` Unix utility bijection (`7` command starters + `19` global pipe stages) and 38-identifier reserved collision-safety domain.
- **Zero-`sorry` Constructive Lean 4 Proofs**: Discharged all 7 bijection, pairwise-distinctness, `7 + 19 = 26` partition, global-pipe syntax, and reserved-disjointness invariants in [`proofs/UnixAliases/BijectionProofs.lean`](./proofs/UnixAliases/BijectionProofs.lean) under the pinned Lean 4.36.0 kernel ([`lean-toolchain`](./lean-toolchain)) with zero `sorry`, zero `admit`, and zero soundness-bypassing axioms.
- **`zsh-alias-bij` Oh My Zsh Plugin**: Implemented [`src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh`](./src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh) powering pipe-free Zsh pipeline composition (`7` command starters + `19` global pipe stages, e.g., `O V C` and `D H S U W`) with zero stdout/stderr load-time output (Powerlevel10k Instant Prompt safe), zero subshell forks during initialization, cross-platform macOS Homebrew GNU / Linux / Debian / NixOS fallback resolution, non-clobbering standalone `clipcopy`/`clippaste` helpers, declarative `zstyle` opt-out, and ownership-checked `zsh_alias_bij_plugin_unload` teardown.
- **126-Assertion Zsh Conformance & Security Test Suite**: Added [`tests/test_zsh_alias_bij.zsh`](./tests/test_zsh_alias_bij.zsh) replaying all 26 conformance vectors across live and synthetic GNU/Linux `$PATH` fixtures, Powerlevel10k zero-output checks, strict Zsh option stress tests (`nounset`, `ksh_arrays`, `sh_word_split`, `err_exit`, `no_function_argzero`), 12 end-to-end pipeline smoke tests, and hermetic installer/uninstaller safety assertions.
- **Safe Idempotent Installer & Uninstaller**: Added [`scripts/install.sh`](./scripts/install.sh) and [`scripts/uninstall.sh`](./scripts/uninstall.sh) with `--dry-run`, `--no-zshrc`, race-free `0600` `mktemp` `.zshrc` updates, one-time backup preservation, and canonical symlink-target ownership verification prior to unlinking.
- **Reproducible Nix / Lix Flake & 26-Tool Bundle**: Added [`flake.nix`](./flake.nix), [`nix/default.nix`](./nix/default.nix), and [`nix/package.nix`](./nix/package.nix) providing the plugin derivation, `overlays.default`, `devShells.default`, and `zsh-alias-bij-env` bundling all 26 canonical utilities with explicit `parallel` over `moreutils` priority resolution.
- **Hardened Governance, TCB Hooks & CI Suite**: Added declarative Zsh/Lean 4 `Makefile` (`check-all`, `check-drift`, `check-drift-rfc`, `proof-strict`, `test-security`, `install`, `uninstall`, `verify-install`, `verify-bisect`), 4-tier TCB branch isolation hooks backed by a 267-assertion adversarial security regression suite (`.agents/scripts/test-security-gates.sh`), SHA-pinned Ubuntu/Lean 4 GitHub Actions workflows (`ci-code.yml`, `ci-formal-proofs.yml`), Dependabot, `CODEOWNERS`, `AGENTS.md`, `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`, and `.gitattributes`.
