# `aliases` — Formally Verified `A`–`Z` Unix Utility Oh My Zsh Plugin

A formally verified Oh My Zsh plugin (`src/plugins/unix-aliases/unix-aliases.plugin.zsh`) implementing a **26-letter uppercase `A`–`Z` Unix utility alias bijection**, engineered on the **FOSS Agentic Forge** trust architecture:

1. **AlphaProof Code (~1% Trusted Spec vs. ~99% Untrusted Work) Separation**:
   - **Specification TCB (`docs/specs/`, `specs/`)**: Lean 4 formal model of the 26-letter `A`–`Z` bijection and security invariants, isolated to `spec-*` branches.
   - **Machine-Checked Proofs (`proofs/`)**: Zero-`sorry`, zero-axiom Lean 4 proofs verified fail-closed by the Lean 4 kernel (`make proof-strict`, pinned to `leanprover/lean4:v4.36.0` in [`lean-toolchain`](./lean-toolchain)), isolated to `proof-*` branches.
   - **Implementation, Tests, Installer & Nix Packaging (`src/`, `tests/`, `scripts/`, `nix/`, `flake.nix`)**: Production Zsh plugin, conformance vector test runner, idempotent installer, and Nix flake/package derivation, isolated to `issue-*` branches.
   - **Governance & Build TCB (`.agents/`, `.github/`, `AGENTS.md`, `Makefile`, `lean-toolchain`)**: Fail-closed `PreToolUse`, `PostToolUse`, and `Stop` hooks, 267-check adversarial security regression suite (`make test-security`), and static `Makefile` dispatch (`"language": "zsh"`), isolated to `gov-*` branches.
2. **3-Tier Drift Prevention (`make check-drift` & `make check-drift-rfc`)**:
   - **Tier 1**: Strict SHA-256 traceability lock (`specs/traceability.json` via `check-traceability.sh --strict` on Phase 2 and `--rfc` via `make check-drift-rfc` on Phase 1 `spec-*` branches) with exact APFS case checks, zero symlinks in `src/` and `specs/`, and zero shadow specs.
   - **Tier 2**: Deterministic JSON conformance vectors (`tests/vectors/*.json`) validated by `make gen-vectors` and replayed against the Zsh plugin by `make test`.
   - **Tier 3**: Declarative lifter hook (`"lifter": "none"` for pure Zsh + Tier 1/2 conformance verification).

---

## Verification & Build Targets

```bash
make check-all        # Run test-security, lint, build, test, check-drift, and proof-strict
make test-security    # Run 267 adversarial hook, TCB, merge, proof, and traceability checks
make lint             # Verify zero symlinks in src/, zsh -n on src/ & tests/, bash -n on scripts/
make build            # Syntax-verify all .zsh files in src/ & tests/ and .sh files in scripts/
make test             # Validate tests/vectors/*.json and execute tests/test_unix_aliases.zsh
make check-drift-rfc  # Phase 1 RFC drift gate (spec SHA-256 + vectors; UNSET impl allowed)
make check-drift      # Phase 2 strict SHA-256 spec/impl traceability and conformance vectors
make spec-rfc         # Phase 1 RFC gate (non-blocking on temporary sorry placeholders)
make proof-strict     # Phase 2 strict Lean 4 kernel gate (zero sorry/admit/axiom/unsafe)
```

---

## Repository Structure

| Path | Purpose | Write Access |
| :--- | :--- | :--- |
| [`AGENTS.md`](./AGENTS.md) | Always-on Antigravity rules enforcing commit format, 4-tier branch locks, and local `--ff-only` promotion | `gov-*` branch (`CODEOWNERS`) |
| [`CONTRIBUTING.md`](./CONTRIBUTING.md) | Developer & swarm protocol for Zsh/Lean 4 verification and `--ff-only` promotion | `gov-*` branch (`CODEOWNERS`) |
| [`SECURITY.md`](./SECURITY.md) | Security model & private vulnerability reporting policy | `gov-*` branch (`CODEOWNERS`) |
| [`CODE_OF_CONDUCT.md`](./CODE_OF_CONDUCT.md) | Contributor Covenant v2.1 community standards | `gov-*` branch (`CODEOWNERS`) |
| [`CHANGELOG.md`](./CHANGELOG.md) | Release history (Keep a Changelog) | `gov-*` branch (`CODEOWNERS`) |
| [`Makefile`](./Makefile) | Static `jq`-validated Zsh build, lint, test, security, drift, and Lean 4 proof gates | `gov-*` branch (`CODEOWNERS`) |
| [`lean-toolchain`](./lean-toolchain) | Pinned Lean 4 toolchain (`leanprover/lean4:v4.36.0`) for local & CI kernel verification | `gov-*` branch (`CODEOWNERS`) |
| [`docs/specs/`](./docs/specs/0000-rfc-template.md) | **Specification TCB**: RFC design documents | `spec-*` branch only (`CODEOWNERS`) |
| [`specs/`](./specs/Protocol/Basic.lean) | **Specification TCB (~1%)**: Lean 4 formal specifications & `traceability.json` | `spec-*` branch (`traceability.json` also on `issue-*`/`gov-*`) |
| [`proofs/`](./proofs/Protocol/BasicProofs.lean) | **Formal Proofs (~99%)**: Zero-`sorry` Lean 4 proofs discharging `specs/` | `proof-*` branch only (`CODEOWNERS`) |
| `src/` | **Plugin Implementation**: `src/plugins/unix-aliases/unix-aliases.plugin.zsh` | `issue-*` / `gov-*` branch (`CODEOWNERS`) |
| [`tests/`](./tests/vectors/basic_vectors.json) | **Conformance & Unit Tests**: `tests/vectors/*.json` + `tests/test_unix_aliases.zsh` | `spec-*` (`vectors/`) & `issue-*` (`CODEOWNERS`) |
| `scripts/` | **Installer & Utility Scripts**: Idempotent Oh My Zsh setup & verification scripts | `issue-*` / `gov-*` branch (`CODEOWNERS`) |
| `nix/`, `flake.nix` | **Declarative Packaging**: Reproducible Nix flake and derivation for `unix-aliases` | `issue-*` / `gov-*` branch (`CODEOWNERS`) |
| [`.agents/`](./.agents/hooks.json) | Declarative `project.json`, fail-closed hooks, security test suite, and 5 role skills | `gov-*` branch only (`CODEOWNERS`) |
| [`.github/`](./.github/CODEOWNERS) | Catch-all `CODEOWNERS`, Dependabot, PR/Issue templates, and hardened CI workflows | `gov-*` branch only (`CODEOWNERS`) |

---

## License

Licensed under the [MIT License](./LICENSE).
