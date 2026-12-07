# Architecture Blueprint: Formally Verified Zsh Plugin Forge (`zsh-alias-bij`)

- **Document ID**: `ARCH-0001`
- **Status**: Active
- **Inspirations**:
  - [google-deepmind/code-verification](https://github.com/google-deepmind/code-verification) (AlphaProof Code ~1% Trusted Specification vs. ~99% Prover Agent separation)
  - `foss-agentic-forge` (Mechanical 4-tier TCB branch isolation & zero-eval declarative build dispatch)

---

## 1. Design Goals

This repository adapts the **FOSS Agentic Forge** architecture to deliver a formally verified Oh My Zsh plugin (`src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh`) for the 26-letter uppercase `A`–`Z` Unix utility bijection (`7 ⊔ 19 = 26` command starters + global pipes powering pipe-free Zsh pipeline composition such as `O V C` and `D H S U W`):

1. **Linear, Atomic, Bisectable Commits**: Every commit matches `<subsystem>: <lowercase imperative summary>` (`<= 72` chars, no trailing period, blank second line + wrapped explanatory body) using one of the 10 declarative subsystems (`docs`, `specs`, `proofs`, `src`, `tests`, `build`, `ci`, `agents`, `nix`, `scripts`), with zero merge commits.
2. **Four-Tier Mechanical Branch Isolation (`.agents/scripts/guard-trusted-specs.sh`)**:
   - `spec-*`: Strictly confined to `specs/`, `docs/specs/`, `docs/architecture/`, and `tests/vectors/`.
   - `proof-*`: Strictly confined to `proofs/`.
   - `issue-*`: Strictly confined to `src/`, `tests/`, `scripts/`, `nix/`, `flake.nix`, `flake.lock`, `README.md`, and exact `specs/traceability.json` (hard-locked out of `specs/*.lean`, `docs/specs/`, `proofs/`, and governance/build TCB).
   - `gov-*`: Maintains `.agents/`, `.github/`, `AGENTS.md`, `Makefile`, `lean-toolchain`, and community/governance docs (hard-locked out of `specs/*.lean` and `docs/specs/`).
3. **Zero-Eval Static Zsh & Fail-Closed Lean 4 Build System**:
   - `.agents/project.json` stores strictly validated enums (`"language": "zsh"`, `"formal_system": "lean4"`, `"lifter": "none"`), and `lean-toolchain` pins `leanprover/lean4:v4.36.0`.
   - `Makefile` enforces shadow-makefile rejection, strict `jq` schema validation, safe `ZSH_BIN`/`$PATH` `zsh -n` and `bash -n` syntax checks, zero-symlink enforcement in `src/`, conformance vector validation, phased SHA-256 drift detection (`check-drift-rfc` and `check-drift`), fail-closed Lean 4 kernel proof verification (`check-proof-axioms.sh strict`), and 267 adversarial security regression tests (`test-security-gates.sh`).
4. **Controlled Local `--ff-only` Promotion & Remote `CODEOWNERS` Gate**:
   - Direct edits, commits, resets, and non-fast-forward merges on `main` are blocked.
   - Local multi-stage swarm promotion onto `main` requires `git merge --ff-only <scoped-branch>` after `make check-all` / `make spec-rfc` and `@verifier` sign-off, re-verifying all changed paths on the merged ref against its role tier.

---

## 2. Mechanical Lifecycle & Verification Flow

```mermaid
flowchart TD
    A["Agent Turn Active"] --> B{"PreToolUse / PostToolUse Event?"}
    B -->|"edit_file / write_file / run_command"| C[".agents/scripts/guard-trusted-specs.sh"]
    C -->|"Non-spec-* touching specs/ or docs/specs/"| D1["DENY: Trusted specs require a spec-* branch"]
    C -->|"Non-gov-* touching .agents/, .github/, AGENTS.md, Makefile, or lean-toolchain"| D2["DENY: Governance TCB requires a gov-* branch"]
    C -->|"issue-* touching proofs/ or unlisted paths"| D3["DENY: issue-* confined to src/, tests/, scripts/, nix/, flake.nix, flake.lock, README.md, traceability.json"]
    C -->|"main without git merge --ff-only <scoped-branch>"| D4["DENY: Protected main branch lock"]
    B -->|"run_command: git / gh"| E[".agents/scripts/guard-git-workflow.sh"]
    E -->|"Bad commit format, non-ff merge, destructive git, or gh pr merge"| F["DENY: Enforce linear atomic commits & merge rules"]
    A --> G{"Stop Event?"}
    G --> H[".agents/scripts/enforce-clean-git-tree.sh"]
    H -->|"Dirty or untracked files"| I["CONTINUE: Require clean atomic commit"]
    H -->|"Clean tree"| J["ALLOW STOP -> @verifier Audit & make check-all"]
```
