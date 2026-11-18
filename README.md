# `aliases` — Formally Verified `A`–`Z` Unix Utility Oh My Zsh Plugin

A formally verified Oh My Zsh plugin (`src/plugins/unix-aliases/unix-aliases.plugin.zsh`) implementing a **26-letter uppercase `A`–`Z` Unix utility alias bijection**, engineered on the **FOSS Agentic Forge** trust architecture:

1. **AlphaProof Code (~1% Trusted Spec vs. ~99% Untrusted Work) Separation**:
   - **Specification TCB (`docs/specs/`, `specs/`)**: Lean 4 formal model of the 26-letter `A`–`Z` bijection and security invariants, isolated to `spec-*` branches.
   - **Machine-Checked Proofs (`proofs/`)**: Zero-`sorry`, zero-axiom Lean 4 proofs verified by the Lean kernel (`make proof-strict`), isolated to `proof-*` branches.
   - **Implementation, Tests, Installer & Nix Packaging (`src/`, `tests/`, `scripts/`, `nix/`)**: Production Zsh plugin, conformance vector test runner, idempotent installer, and Nix derivation, isolated to `issue-*` branches.
   - **Governance & Build TCB (`.agents/`, `.github/`, `AGENTS.md`, `Makefile`)**: Fail-closed `PreToolUse`, `PostToolUse`, and `Stop` hooks, 254-check adversarial security regression suite (`make test-security`), and static `Makefile` dispatch (`"language": "zsh"`), isolated to `gov-*` branches.
2. **3-Tier Drift Prevention (`make check-drift`)**:
   - **Tier 1**: Strict SHA-256 traceability lock (`specs/traceability.json` via `check-traceability.sh --strict`) with exact APFS case checks, zero symlinks in `src/` and `specs/`, and zero shadow specs.
   - **Tier 2**: Deterministic JSON conformance vectors (`tests/vectors/*.json`) validated by `make gen-vectors` and replayed against the Zsh plugin by `make test`.
   - **Tier 3**: Declarative lifter hook (`"lifter": "none"` for pure Zsh + Tier 1/2 conformance verification).

---

## Verification & Build Targets

```bash
make check-all      # Run test-security, lint, build, test, check-drift, and proof-strict
make test-security  # Run 254 adversarial hook, TCB, merge, proof, and traceability checks
make lint           # Verify zero symlinks in src/, zsh -n on src/ & tests/, bash -n on scripts/
make build          # Syntax-verify all .zsh files in src/ & tests/ and .sh files in scripts/
make test           # Validate tests/vectors/*.json and execute tests/test_unix_aliases.zsh
make check-drift    # Verify strict SHA-256 spec/impl traceability and conformance vectors
make spec-rfc       # Phase 1 RFC gate (non-blocking on temporary sorry placeholders)
make proof-strict   # Phase 2 strict Lean 4 kernel gate (zero sorry/admit/axiom/unsafe)
```

---

## Repository Structure

| Path | Purpose | Write Access |
| :--- | :--- | :--- |
| [`AGENTS.md`](./AGENTS.md) | Always-on Antigravity rules enforcing commit format, 4-tier branch locks, and local `--ff-only` promotion | `gov-*` branch (`CODEOWNERS`) |
| [`CONTRIBUTING.md`](./CONTRIBUTING.md) | Developer & swarm protocol for Zsh/Lean 4 verification and `--ff-only` promotion | `gov-*` branch (`CODEOWNERS`) |
| [`Makefile`](./Makefile) | Static `jq`-validated Zsh build, lint, test, security, drift, and Lean 4 proof gates | `gov-*` branch (`CODEOWNERS`) |
| [`docs/specs/`](./docs/specs/0000-rfc-template.md) | **Specification TCB**: RFC design documents | `spec-*` branch only (`CODEOWNERS`) |
| [`specs/`](./specs/Protocol/Basic.lean) | **Specification TCB (~1%)**: Lean 4 formal specifications & `traceability.json` | `spec-*` branch (`traceability.json` also on `issue-*`/`gov-*`) |
| [`proofs/`](./proofs/Protocol/BasicProofs.lean) | **Formal Proofs (~99%)**: Zero-`sorry` Lean 4 proofs discharging `specs/` | `proof-*` branch only (`CODEOWNERS`) |
| `src/` | **Plugin Implementation**: `src/plugins/unix-aliases/unix-aliases.plugin.zsh` | `issue-*` / `gov-*` branch (`CODEOWNERS`) |
| [`tests/`](./tests/vectors/basic_vectors.json) | **Conformance & Unit Tests**: `tests/vectors/*.json` + `tests/test_unix_aliases.zsh` | `spec-*` (`vectors/`) & `issue-*` (`CODEOWNERS`) |
| `scripts/` | **Installer & Utility Scripts**: Idempotent Oh My Zsh setup & verification scripts | `issue-*` / `gov-*` branch (`CODEOWNERS`) |
| `nix/` | **Declarative Packaging**: Reproducible Nix expressions for `unix-aliases` | `issue-*` / `gov-*` branch (`CODEOWNERS`) |
| [`.agents/`](./.agents/hooks.json) | Declarative `project.json`, fail-closed hooks, security test suite, and 5 role skills | `gov-*` branch only (`CODEOWNERS`) |
| [`.github/`](./.github/CODEOWNERS) | Catch-all `CODEOWNERS`, PR/RFC templates, and SHA-pinned GitHub Actions workflows | `gov-*` branch only (`CODEOWNERS`) |

---

## License

Licensed under the [MIT License](./LICENSE).
