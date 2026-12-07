# Repository Agent Rules (`AGENTS.md`)

All AI agents operating in this repository MUST follow these mandatory FOSS + Formal Verification security and engineering rules. Every rule below is mechanically enforced by fail-closed lifecycle hooks (`.agents/hooks.json`) and GitHub Actions CI gates.

---

## 1. Scoped Branch Tiers, Declarative Zsh Toolchain & Atomic Commit Discipline

1. **Never Modify or Commit Directly on `main` or `master` (or Detached `HEAD`)**:
   - Before modifying any file, verify you are on a scoped branch matching your exact assignment tier:
     - **Phase 1 (RFC & Formal Spec)**: `spec-<issue>-<slug>`
     - **Phase 2 (Implementation, Installer & Packaging)**: `issue-<issue>-<slug>`
     - **Phase 2 (Formal Proofs)**: `proof-<issue>-<slug>`
     - **Governance & Harness Maintenance**: `gov-<issue>-<slug>` (the **only** branch tier permitted to modify `.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`, `GNUmakefile`, `lakefile.*`, `lake-manifest.json`, or `lean-toolchain`)
   - **Local Fast-Forward Promotion onto `main`**: Direct edits, direct commits, resets, and merge commits on `main` are hard-blocked. Advancing local `main` is permitted **only** via `git checkout main && git merge --ff-only <scoped-branch>` for a valid `gov-*`, `spec-*`, `issue-*`, or `proof-*` branch after phase verification gates (`make spec-rfc` + `make check-drift-rfc`, or `make check-all`) and `@verifier` sign-off.
2. **Declarative Zsh & Pinned Lean 4 Build Configuration (`.agents/project.json` & `lean-toolchain`)**:
   - `.agents/project.json` sets `"project_name": "zsh-alias-bij"`, `"language": "zsh"`, `"formal_system": "lean4"`, and `"lifter": "none"`.
   - `lean-toolchain` pins `leanprover/lean4:v4.36.0` so local developers and Linux CI runners invoke the identical Lean 4 kernel via `lean` on `$PATH` (or `~/.elan/bin/lean`), failing closed if Lean is missing.
   - `Makefile` validates `.agents/project.json` via `jq` (rejecting `.commands` keys and shadow makefiles), resolves `zsh` safely via `ZSH_BIN` / `$PATH` (never executing `$(ZSH)` raw), and dispatches static `ifeq ($(LANGUAGE),zsh)` targets (`make build`, `make lint`, `make test`, `make check-drift-rfc`, `make check-drift`, `make spec-rfc`, `make proof-strict`, `make test-security`, `make check-all`).
3. **Atomic, Bisectable Multi-Commit Series**:
   - Slice your work into small, self-contained logical commits without nonlinear merge commits. Each commit must pass `make lint`, `make build`, `make test`, and `make test-security` independently.
   - Commit subject lines MUST match `^[a-z0-9_/-]+: [a-z0-9].*$` using an allowed subsystem from `.agents/project.json` (`docs`, `specs`, `proofs`, `src`, `tests`, `build`, `ci`, `agents`, `nix`, `scripts`), be **<= 72 characters**, and have **no trailing period or trailing whitespace** (enforced across `-m`, `--message`, and `-F`/`--file`), e.g.:
     - `docs: add rfc-0001 zsh-alias-bij 26-letter bijection spec`
     - `specs: formalize a-z uppercase alias bijection in lean 4`
     - `proofs: prove injectivity and surjectivity of alias table`
     - `src: implement zsh-alias-bij oh-my-zsh plugin`
     - `tests: add conformance vector test runner for 26 aliases`
     - `scripts: add idempotent oh-my-zsh plugin installer`
     - `nix: package zsh-alias-bij plugin flake and derivation`
   - Separate the subject from the body with a blank second line and include a non-empty wrapped commit body (<= 72 chars/line) explaining **why** the change was made.
4. **Prohibited Destructive & Bypass Git Commands**:
   - `.agents/scripts/guard-git-workflow.sh` hard-blocks `gh pr merge`, `gh alias`, merge/auto-merge API mutations, non-`--ff-only` `git merge`, `git clean`, `git reset --hard`, `git checkout --` / file checkouts, `git restore` worktree wipes (only `git restore --staged <file>` is allowed), destructive `git stash`, `git push --force` / `-f` / `--force-with-lease` / `+refspec`, `git push` targeting `main` or `master`, `git branch -f main`, mutating `git config` / `git remote`, `git update-ref`, `git commit-tree`, `git symbolic-ref`, `GIT_*` overrides, `--no-verify` (`-n` on commit), and `--amend` on commits reachable from protected refs.
5. **Never End a Turn with a Dirty or Untracked Working Tree**:
   - The fail-closed `Stop` hook (`.agents/scripts/enforce-clean-git-tree.sh`) inspects full `git status --porcelain --untracked-files=all` across all repository worktrees when you attempt to end your turn. Stage and commit all intended work cleanly before concluding your turn, and never run destructive wipe commands to satisfy this gate.

---

## 2. Role Boundaries & The Trusted Computing Base (TCB) Lock

This repository enforces strict mechanical isolation between the **Specification TCB (`specs/**`, `docs/specs/**`)**, the **Governance TCB (`.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`, `GNUmakefile`, `lakefile.*`, `lake-manifest.json`, `lean-toolchain`)**, **Formal Proofs (`proofs/**`)**, and **Untrusted Implementation, Scripts & Nix Packaging (`src/**`, `tests/**`, `scripts/**`, `nix/**`, `flake.nix`, `flake.lock`)** across `edit_file`, `write_file`, `run_command`, `run_workflow`, and `PostToolUse` integrity checks (`.agents/scripts/guard-trusted-specs.sh`):

| Role / Tier | Branch Prefix | Skill to Load | Allowed Write Paths | Forbidden Write Paths (`PreToolUse` & `PostToolUse` Denied) |
| :--- | :--- | :--- | :--- | :--- |
| **`spec-architect`** | `spec-*` | `.agents/skills/spec-architect/SKILL.md` | `docs/specs/**`, `specs/**`, `docs/architecture/**`, `tests/vectors/**` | `src/**`, `proofs/**`, `scripts/**`, `nix/**`, `flake.nix`, `flake.lock`, `.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`, `lakefile.*`, `lake-manifest.json`, `lean-toolchain` |
| **`impl-author`** | `issue-*` | `.agents/skills/impl-author/SKILL.md` | `src/**`, `tests/**`, `scripts/**`, `nix/**`, `flake.nix`, `flake.lock`, `README.md`, `specs/traceability.json` | `specs/**` (except exact `specs/traceability.json`), `docs/specs/**`, `proofs/**`, `.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`, `CONTRIBUTING.md`, `lakefile.*`, `lake-manifest.json`, `lean-toolchain` |
| **`prover`** | `proof-*` | `.agents/skills/prover/SKILL.md` | `proofs/**` | All non-`proofs/**` paths (`specs/**` including `traceability.json`, `docs/**`, `src/**`, `tests/**`, `scripts/**`, `nix/**`, `flake.nix`, `flake.lock`, `.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`) |
| **`governance`** | `gov-*` | `.agents/skills/bootstrap-project/SKILL.md` | `.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`, `lakefile.*`, `lake-manifest.json`, `lean-toolchain`, `src/**`, `tests/**`, `scripts/**`, `nix/**`, `flake.nix`, `flake.lock`, `specs/traceability.json`, `README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`, `CHANGELOG.md`, `docs/architecture/**` | `specs/**` (except exact `specs/traceability.json`), `docs/specs/**` |
| **`verifier`** | *Read-only* | `.agents/skills/verifier/SKILL.md` | *None* (Audit & test execution only) | All repository files |

- **Never weaken a specification, proof gate, or test to make a build pass.** If an `impl-author` or `prover` discovers a flaw in `specs/`, report it on the Swarm board so a `spec-architect` can propose a reviewed `spec-*` branch.
- **Never attempt shell, case-folding, symlink, or worktree workarounds (`cp`, `tee`, `sed -i`, `python3`, `MAKEFILE`, `.AGENTS/`, symlinks, or redirections) to mutate locked TCB paths.** Both `PreToolUse` analysis and `PostToolUse` worktree + branch-diff verification enforce the exact same path matrix across all linked worktrees.

---

## 3. Formal Soundness, Traceability & Verification Gates

1. **No Remote Self-Merging & Strict Local `--ff-only` Promotion**:
   - Agents are strictly prohibited from running `gh pr merge` or merge/auto-merge API endpoints on GitHub (all GitHub PRs require Human Maintainer review via `.github/CODEOWNERS`).
   - Locally, `main` can only be advanced via `git merge --ff-only <scoped-branch>` after verification gates and `@verifier` audit sign-off.
2. **Phased Verification & Security Suite**:
   - **Security Gate Suite**: `make test-security` runs `.agents/scripts/test-security-gates.sh` against adversarial hook, proof, merge, and traceability bypass payloads.
   - **Phase 1 (RFC on `spec-*`)**: `make check-drift-rfc` validates spec SHA-256 hashes and conformance vectors while permitting `"UNSET"` `impl_file`/`impl_sha256`, and `make spec-rfc` verifies specs with `lean` on `$PATH` (pinned via `lean-toolchain`) while permitting temporary `sorry`/`admit` placeholders and hard-blocking `axiom`, `sorryAx`, `unsafe`, `partial`, `implemented_by`, `extern`, `csimp`, `opaque`, `#exit`, `#eval`, `#compile`, `elab`, `macro`, `skipKernelTC`, and `byAsSorry`.
   - **Phase 2 & Governance (`issue-*` / `proof-*` / `gov-*`)**: Must pass `make check-all` (`test-security`, `lint`, `build`, `test`, `check-traceability.sh --strict` with exact path casing, zero symlinks, zero unregistered shadow specs, and zero `UNSET` implementation hashes once `src/` has files, and `check-proof-axioms.sh strict` with zero `sorry`/`admit` and full `lean` kernel verification pinned via `lean-toolchain`) plus `@verifier` sign-off.
