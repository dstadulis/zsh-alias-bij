# Contributing Guide (Human TPM & Agent Swarm Protocol)

This repository builds a formally verified Oh My Zsh plugin (`src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh`) implementing a 26-letter uppercase `A`–`Z` Unix utility alias bijection (`7` command starters + `19` global pipes for pipe-free Zsh pipeline composition such as `O V C` and `D H S U W`), following a strict git-forge engineering workflow with linear atomic commits and **Google DeepMind's AlphaProof Code (`code-verification`)** trust separation for formal specification, proof verification, and governance isolation.

All contributors—both human engineers and Antigravity AI agents—are subject to the same mechanical local hooks (`.agents/hooks.json`) and GitHub Actions CI gates.

---

## 1. Commit Hygiene, Subsystems & Linear Atomic Series

Every branch must consist of a clean, linear series of **atomic, bisectable commits** (merge commits are rejected by hooks and CI; always rebase or fast-forward onto `main`):

1. **Subject Line Format**:
   ```text
   <subsystem>: <lowercase imperative summary>
   ```
   - Matches `^[a-z0-9_/-]+: [a-z0-9].*$`.
   - Maximum **72 characters** on the subject line.
   - `<subsystem>` must be one of the declarative `allowed_subsystems` in `.agents/project.json`:
     `docs`, `specs`, `proofs`, `src`, `tests`, `build`, `ci`, `agents`, `nix`, `scripts`.
   - Do **not** end the subject line with a period or trailing whitespace.
   - Examples:
     - `specs: define 26-letter uppercase unix alias bijection`
     - `proofs: discharge alias injectivity and surjectivity without sorry`
     - `src: implement zsh-alias-bij oh-my-zsh plugin`
     - `scripts: add idempotent oh-my-zsh plugin installer`
     - `nix: add reproducible flake and derivation for zsh-alias-bij`
2. **Mandatory Commit Body**:
   - Separated from the subject line by an empty blank line, wrapped at 72 characters.
   - Must be non-empty and explain **why** the change is made and **what** invariants or tradeoffs apply.
3. **Declarative Zsh & Pinned Lean 4 Toolchain (`"language": "zsh"`, `lean-toolchain`)**:
   - `.agents/project.json` configures `"language": "zsh"`, `"formal_system": "lean4"`, and `"lifter": "none"`.
   - `lean-toolchain` pins `leanprover/lean4:v4.36.0`; `check-proof-axioms.sh` resolves `lean` from `$PATH` (or `~/.elan/bin/lean`) and fails closed if Lean is missing.
   - Each individual commit must pass `make lint` (zero symlinks in `src/`, `zsh -n` across `src/` & `tests/`, `bash -n` across `scripts/*.sh`), `make build`, and `make test` (`gen-vectors` + `zsh tests/test_zsh_alias_bij.zsh` when present).
   - Never leave `WIP`, `fixup`, untracked files, or uncommitted edits at the end of a work turn.

---

## 2. Four-Tier Branch Model, Local `--ff-only` Promotion & GitHub CODEOWNERS

Direct edits, direct commits, resets, and non-fast-forward merges on `main` are mechanically blocked by `.agents/scripts/guard-git-workflow.sh` and `.agents/scripts/guard-trusted-specs.sh`.

### Phase 1: Ideation & RFC Specification (`spec-<issue>-<slug>`)
1. Create a `spec-<issue>-<slug>` branch (`spec-architect` role).
2. Draft the design document in `docs/specs/NNNN-<slug>.md`, the formal Lean 4 specification in `specs/`, and conformance vectors in `tests/vectors/*.json` (registering spec SHA-256 digests in `specs/traceability.json`).
3. **Phase 1 Purity Lock**: `spec-*` branches are strictly confined to `docs/specs/**`, `specs/**`, `docs/architecture/**`, and `tests/vectors/**` (mechanically blocked from modifying `src/**`, `proofs/**`, `scripts/**`, `nix/**`, `flake.nix`, `flake.lock`, `.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`, or Lean build configs).
4. Theorem proofs in `specs/` may use temporary `sorry` obligations during Phase 1 (never `axiom`, `unsafe`, `partial`, `extern`, or `implemented_by`) provided `make spec-rfc`, `make check-drift-rfc`, and `make test-security` pass.

### Phase 2: Implementation, Packaging & Proof Discharge (`issue-<issue>-<slug>` / `proof-<issue>-<slug>`)
1. **Strict Role Separation**:
   - **`proof-*` (`prover`)**: Strictly confined to `proofs/**` to discharge all formal proof obligations against locked `specs/**` without modifying specs, code, or governance.
   - **`issue-*` (`impl-author` / `plugin-author` / `installer`)**: Strictly confined to `src/**`, `tests/**`, `scripts/**`, `nix/**`, `flake.nix`, `flake.lock`, `README.md`, and exact `specs/traceability.json` (hard-blocked from `specs/*.lean`, `docs/specs/**`, `proofs/**`, `.agents/**`, `.github/**`, `AGENTS.md`, and `Makefile`).
2. **Merge Gate (`make check-all`)**:
   - `make test-security` must pass 100% of adversarial hook, merge, proof, and traceability checks.
   - `make lint`, `make build`, and `make test` (replaying Tier 2 conformance vectors) must pass.
   - `make check-drift` (`check-traceability.sh --strict` + all `tests/vectors/*.json` + Tier 3 lifter) must pass with zero `UNSET` implementation hashes once `src/` contains source files.
   - `make proof-strict` must pass `lean` kernel verification (pinned via `lean-toolchain`) with **zero** `sorry`, `admit`, `sorryAx`, `axiom`, `unsafe`, `partial`, `implemented_by`, `extern`, or `#exit` tokens.

### Governance & Harness Maintenance (`gov-<issue>-<slug>`)
1. Changes to `.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`, `lean-toolchain`, or root governance files (`SECURITY.md`, `CODE_OF_CONDUCT.md`, `CHANGELOG.md`, `CONTRIBUTING.md`) require a `gov-<issue>-<slug>` branch (`gov-*` branches remain blocked from editing `specs/*.lean` and `docs/specs/**`).
2. `gov-*` branches must pass `make check-all`.

### Local Fast-Forward Merge Gate vs. Remote GitHub Pull Requests
- **Local Swarm Promotion Gate**: Once a scoped branch (`gov-*`, `spec-*`, `proof-*`, or `issue-*`) passes its required verification gates and `@verifier` audit sign-off, local `main` may be advanced **only** via fast-forward merge:
  ```bash
  git checkout main
  git merge --ff-only <scoped-branch>
  ```
  `.agents/scripts/guard-trusted-specs.sh` (`audit_git_tcb`) and `.agents/scripts/guard-git-workflow.sh` verify `--ff-only`, validate the scoped branch name, and re-audit every changed path on that branch against its role TCB boundary before allowing the fast-forward.
- **Remote GitHub Gate**: Remote self-merging (`gh pr merge`, GraphQL merge/auto-merge mutations, force-pushes, or direct `git push` to `main`) is strictly prohibited; all remote Pull Requests require Human Maintainer approval via `.github/CODEOWNERS`.
