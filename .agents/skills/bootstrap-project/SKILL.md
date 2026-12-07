---
name: bootstrap-project
description: >-
  Use this skill when the user forks or initializes the repository and asks to configure
  the target implementation language (Rust, Go, C, Lean 4, or Zsh), formal lifter, and CODEOWNERS handle.
---

# Bootstrap Project Skill (`bootstrap-project`)

Because `.agents/**` and `.github/**` belong to the locked Governance TCB, bootstrapping MUST run on a dedicated `gov-*` branch:

1. **Create a Governance Bootstrap Branch**:
   ```bash
   git checkout -b gov-1-bootstrap-<lang>
   ```
2. **Configure `.github/CODEOWNERS`**:
   - Ensure the top-level `*` catch-all rule and explicit TCB paths reference the repository maintainer's GitHub username or team handle.
3. **Update Declarative `.agents/project.json` (Zero Shell Strings)**:
   - `.agents/project.json` is strictly declarative; `Makefile` validates its schema with `jq` and dispatches hardcoded static `ifeq` recipes. **Never add a `.commands` key** (rejected by `Makefile`).
   - Allowed enum values:
     - `"language"`: `"unset" | "rust" | "go" | "c" | "lean4" | "zsh"`
     - `"formal_system"`: `"lean4" | "fstar"`
     - `"lifter"`: `"none" | "aeneas" | "alphaproof"`
     - `"allowed_subsystems"`: `["docs", "specs", "proofs", "src", "tests", "build", "ci", "agents", "nix", "scripts"]`
4. **Scaffold `src/` & Conformance Vector Harness (When Applicable)**:
   - For `"language": "zsh"`, `Makefile` statically syntax-checks `src/` and `tests/` `.zsh` files (`zsh -n`) and `scripts/*.sh` (`bash -n`), verifies zero symlinks in `src/`, validates `tests/vectors/*.json`, and runs `tests/test_zsh_alias_bij.zsh` (via `ZSH_BIN` or `zsh` on `$PATH`) when present.
   - Update `impl_file` and `impl_sha256` (`shasum -a 256 <file>`) in `specs/traceability.json` once `src/` contains source files.
5. **Verify & Commit Atomically**:
   - Run `make check-all` (runs `test-security`, `lint`, `build`, `test`, `check-drift`, and `proof-strict`).
   - Commit in linear, bisectable commits (`<subsystem>: <lowercase summary>`, `<= 72` chars, no trailing period, blank line + explanatory body). For local swarm stages, fast-forward `main` via `git checkout main && git merge --ff-only gov-1-bootstrap-<lang>` and hand off to `@verifier`; for GitHub PRs, await Human TPM `CODEOWNERS` approval.
