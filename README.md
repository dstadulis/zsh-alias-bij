# `zsh-alias-bij` — Formally Verified `A`–`Z` Zsh Pipeline Composition Plugin

A formally verified, single-file Oh My Zsh plugin ([`src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh`](./src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh)) implementing a **total, collision-free 26-to-26 bijection** between uppercase ASCII letters `A`–`Z` and 26 canonical Unix utilities, partitioned as **`7 ⊔ 19 = 26`** (`7` command-position starters in `aliases` + `19` global pipe filters and sinks in `galiases`) to power **pipe-free Zsh pipeline composition**, engineered on the **FOSS Agentic Forge** trust architecture.

- **Machine-Checked in Lean 4**: All 7 bijection, disjointness, partition (`7 ⊔ 19 = 26`), expansion syntax, and reserved-identifier collision-safety invariants are formalized in [`specs/UnixAliases/Bijection.lean`](./specs/UnixAliases/Bijection.lean) and proved with **zero `sorry` and zero axioms** in [`proofs/UnixAliases/BijectionProofs.lean`](./proofs/UnixAliases/BijectionProofs.lean) (pinned to `leanprover/lean4:v4.36.0` in [`lean-toolchain`](./lean-toolchain)).
- **Powerlevel10k Instant Prompt Safe**: Emits **0 bytes** to `stdout`/`stderr` at load time, performs **zero subshell forks** during initialization (pure `$commands` / `$functions` hash lookups), and runs cleanly under empty `PATH=""` and strict Zsh options (`nounset`, `ksh_arrays`, `sh_word_split`, `err_exit`, `no_function_argzero`).
- **Cross-Platform Resolution**: Automatically prefers macOS Homebrew GNU coreutils (`ghead`, `gcut`, `gnl`, `gsort`, `gtail`, `guniq`, `gwc`), `pcre2grep`, `bat`, and `fd`, falling back cleanly to unprefixed Linux/NixOS and Debian/Ubuntu binaries (`head`, `cut`, `nl`, `sort`, `tail`, `uniq`, `wc`, `grep`, `batcat`, `cat`, `fdfind`) plus non-clobbering `clipcopy`/`clippaste` fallbacks when sourced outside Oh My Zsh.
- **Zsh Plugin Standard Compliant**: Supports declarative `zstyle` opt-out and ownership-checked runtime teardown via `zsh_alias_bij_plugin_unload` ([Zsh Plugin Standard](https://wiki.zshell.dev/community/zsh_plugin_standard)).

---

## Pipeline Composition, Not Just Static Aliases

Most alias collections are flat command-position shortcuts that still force you to type `|` between every stage. `zsh-alias-bij` instead turns uppercase `A`–`Z` into a **composable, pipe-free Zsh stream algebra** by exploiting Zsh's two independent alias tables across a Lean-verified **disjoint union `7 ⊔ 19 = 26`** (`aliases ∩ galiases = ∅`):

- **7 Command-Position Starters (`aliases`: `B`, `D`, `F`, `O`, `Q`, `R`, `Z`)** expand *only* in command position (start of a line or after an explicit `|`, `;`, `&&`, `||`), cleanly originating streams, search, or navigation without hijacking mid-line arguments.
- **19 Global Pipe Filters & Sinks (`galiases`: `A`, `C`, `E`, `G`, `H`, `I`, `J`, `K`, `L`, `M`, `N`, `P`, `S`, `T`, `U`, `V`, `W`, `X`, `Y`)** expand anywhere an unquoted standalone word appears, each beginning with `"| "` so every downstream filter or sink chains directly via whitespace—zero `|` keystrokes required.

Because `aliases` (7 starters) and `galiases` (19 global pipes) are **provably disjoint**, no letter can ever inhabit both tables or suffer silent Zsh shadowing. Every starter begins a stream, and every filter or sink composes left-to-right with single spaces:

```zsh
# Edit system clipboard in $EDITOR and copy back
# Expands to: clippaste | vipe | clipcopy
O V C

# Find files, slice, sort, deduplicate, and count with zero `|` keystrokes
# Expands to: fd | ghead | gsort | guniq | gwc -l
D H S U W

# Extract JSON items from clipboard, sort, deduplicate, and copy back
# Expands to: clippaste | jq -r '.items[]' | gsort | guniq | clipcopy
O J -r '.items[]' S U C

# Search for TODOs, extract filenames, sort, deduplicate, and count unique files
# Expands to: rg 'TODO' | gcut -d: -f1 | gsort | guniq | gwc -l
R 'TODO' K -d: -f1 S U W
```

Any ordinary Unix command also chains directly into the 19 global pipes (`cat records.txt K -d: -f2 N C`), and an explicit `|` lets you place a command starter downstream whenever needed (`D | F`).

---

## Complete `A`–`Z` Bijection Cheatsheet

Every uppercase ASCII letter `A`–`Z` maps to exactly one canonical tool across the two disjoint Zsh alias tables (`aliases ∩ galiases = ∅`, zero overlap with all 38 reserved lowercase/Zsh/Oh My Zsh identifiers):

| Letter | Kind | Zsh Table | Canonical Expansion | Portable Fallback | Role |
| :---: | :--- | :--- | :--- | :--- | :--- |
| `A` | `globalPipe` | `galiases` | `\| awk` | `\| awk` | Column/record stream processor |
| `B` | `command` | `aliases` | `bat` | `bat` -> `batcat` -> `cat` | Syntax-highlighted file viewer |
| `C` | `globalPipe` | `galiases` | `\| clipcopy` | OMZ `clipcopy`, else `pbcopy` / `wl-copy` / `xclip` / `xsel` | Pipe stdout to system clipboard |
| `D` | `command` | `aliases` | `fd` | `fd` -> `fdfind` | Fast directory & file finder |
| `E` | `globalPipe` | `galiases` | `\| sed -E` | `\| sed -E` | Extended regex stream editor |
| `F` | `command` | `aliases` | `fzf` | `fzf` | Interactive fuzzy finder |
| `G` | `globalPipe` | `galiases` | `\| pcre2grep --color=auto` | `\| grep --color=auto` | PCRE2 / regex line filter |
| `H` | `globalPipe` | `galiases` | `\| ghead` | `\| head` | Leading lines filter |
| `I` | `globalPipe` | `galiases` | `\| ifne` | `\| ifne` | Run command only if stdin non-empty |
| `J` | `globalPipe` | `galiases` | `\| jq` | `\| jq` | JSON query & transform filter |
| `K` | `globalPipe` | `galiases` | `\| gcut` | `\| cut` | Delimited field cutter |
| `L` | `globalPipe` | `galiases` | `\| less -FRX` | `\| less -FRX` | Smart ANSI-preserving pager |
| `M` | `globalPipe` | `galiases` | `\| mlr` | `\| mlr` | Miller CSV/TSV/JSONL processor |
| `N` | `globalPipe` | `galiases` | `\| gnl -ba` | `\| nl -ba` | Number all lines (including blank) |
| `O` | `command` | `aliases` | `clippaste` | OMZ `clippaste`, else `pbpaste` / `wl-paste` / `xclip` / `xsel` | Emit system clipboard to stdout |
| `P` | `globalPipe` | `galiases` | `\| parallel` | `\| parallel` | GNU Parallel concurrent job runner |
| `Q` | `command` | `aliases` | `chronic` | `chronic` | Run command silently unless it fails |
| `R` | `command` | `aliases` | `rg` | `rg` | Ripgrep recursive text search |
| `S` | `globalPipe` | `galiases` | `\| gsort` | `\| sort` | GNU / POSIX line sorter |
| `T` | `globalPipe` | `galiases` | `\| gtail` | `\| tail` | Trailing lines / follow filter |
| `U` | `globalPipe` | `galiases` | `\| guniq` | `\| uniq` | Adjacent duplicate line filter |
| `V` | `globalPipe` | `galiases` | `\| vipe` | `\| vipe` | Interactive `$EDITOR` pipeline stage |
| `W` | `globalPipe` | `galiases` | `\| gwc -l` | `\| wc -l` | Line counter |
| `X` | `globalPipe` | `galiases` | `\| xargs` | `\| xargs` | Argument-list batch executor |
| `Y` | `globalPipe` | `galiases` | `\| yq` | `\| yq` | YAML/TOML/XML query processor |
| `Z` | `command` | `aliases` | `zi` | `zi` (`eval "$(zoxide init zsh)"`) | Interactive `zoxide` directory jump |

### More Pipeline Examples

```zsh
# Find JSON files, read contents, extract items, sort, deduplicate, count, page
D '\.json$' X cat J -r '.items[]' S U W L

# Slice field 2 of colon-delimited records, number every line, copy to clipboard
cat records.txt K -d: -f2 N C

# Search with ripgrep, filter regex matches, edit stream in $EDITOR, count lines
R 'TODO' G 'urgent' V W

# Convert CSV to JSON via Miller and project keys with jq
cat data.csv M --icsv --ojson cat J -r '.[] | "\(.k)=\(.v)"'

# Query YAML with yq and inspect top 20 lines
cat service.yaml Y '.endpoints' H -n 20
```

> **Quoting & Case-Sensitivity Notes**:
> - CLI flags (`-A`, `-G`, `-S`), variables (`$A`, `${X}`), assignments (`M=1`), and quoted strings (`'L'`, `"W"`, `\S`) are never expanded as global aliases.
> - Lowercase commands—including Zsh's `r` builtin and POSIX/BSD `w` (even on macOS case-insensitive APFS)—remain completely untouched because Zsh alias lookup is strictly case-sensitive.

---

## Installation & Uninstallation

### 1. Oh My Zsh (Recommended Automated Installer)

Run `make install` (or [`scripts/install.sh`](./scripts/install.sh) directly) to link `src/plugins/zsh-alias-bij` into `${ZSH_CUSTOM:-${ZSH:-$HOME/.oh-my-zsh}/custom}/plugins/zsh-alias-bij` and atomically register `zsh-alias-bij` in your `.zshrc` `plugins=(...)` list (preserving a one-time `.zshrc.zsh-alias-bij.bak` backup via race-free `0600` `mktemp` writes without altering permissions on pre-existing user directories), then verify the live installation with `make verify-install`:

```bash
# Install idempotently (safe to re-run) and verify live Oh My Zsh setup
make install
make verify-install

# Preview changes without modifying any files
./scripts/install.sh --dry-run

# Link plugin only without touching ~/.zshrc
./scripts/install.sh --no-zshrc

# Custom target paths
./scripts/install.sh --zsh-custom "$HOME/.oh-my-zsh/custom" --zshrc "$HOME/.zshrc"
```

To uninstall safely, run `make uninstall` (or [`scripts/uninstall.sh`](./scripts/uninstall.sh)). Before unlinking, it verifies both `[ -L "$target" ]` and that the canonical symlink target matches exact `<repo>/src/plugins/zsh-alias-bij` (refusing to remove non-symlink directories or foreign symlinks), then atomically removes `zsh-alias-bij` from `.zshrc`:

```bash
make uninstall

# Or preview uninstallation first without modifying files
./scripts/uninstall.sh --dry-run
```

### 2. Manual Sourcing (Standalone / Any Zsh Framework)

Source the single plugin file directly from `~/.zshrc` (standalone fallback `clipcopy`/`clippaste` helpers activate automatically if neither Oh My Zsh's `lib/clipboard.zsh` nor a `clipcopy`/`clippaste` command is present):

```zsh
source /path/to/zsh-alias-bij/src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh
```

### 3. Nix / Lix Flake (Plugin + All 26 Canonical Tools)

[`flake.nix`](./flake.nix), [`nix/default.nix`](./nix/default.nix), and [`nix/package.nix`](./nix/package.nix) package the plugin derivation (`$out/share/zsh/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh`) alongside the complete 26-tool runtime toolchain (with `lib.hiPrio pkgs.parallel` over `lib.lowPrio pkgs.moreutils` to resolve the `parallel` binary collision cleanly):

```bash
# Install both the zsh-alias-bij plugin and all 26 canonical Unix tools atomically
nix profile install .#zsh-alias-bij-env

# Build just the Oh My Zsh plugin derivation
nix build .#default

# Enter a reproducible shell with zsh, jq, bash, and all 26 utilities
nix develop
```

Home Manager / NixOS users can consume `overlays.default` (`pkgs.zsh-alias-bij`) or reference `${pkgs.zsh-alias-bij}/share/zsh/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh`.

### 4. macOS Homebrew Optional Toolchain

On macOS, install the canonical GNU and modern CLI utilities via Homebrew (the plugin automatically detects `g*`-prefixed GNU coreutils when present):

```bash
brew install gawk bat fd gnu-sed fzf pcre2 coreutils moreutils jq less miller parallel ripgrep findutils yq zoxide
brew link --overwrite parallel
```

---

## Configuration & Unloading

### Declarative Opt-Out (`zstyle`)

Disable alias registration without removing `zsh-alias-bij` from `plugins=(...)` by placing the following in `~/.zshrc` **before** sourcing Oh My Zsh:

```zsh
zstyle ':omz:plugins:zsh-alias-bij' aliases no
```

### Runtime Teardown (`zsh_alias_bij_plugin_unload`)

Remove all aliases defined by this plugin (preserving pre-existing user aliases, Zsh defaults, Oh My Zsh `clipcopy`/`clippaste`, and any user-overridden definitions via value/body ownership checks):

```zsh
zsh_alias_bij_plugin_unload
```

---

## Formal Verification & Trust Architecture

This repository enforces **AlphaProof Code (~1% Trusted Spec vs. ~99% Untrusted Work)** separation plus **3-Tier Drift Prevention**:

1. **Specification TCB ([`docs/specs/0001-unix-az-alias-bijection.md`](./docs/specs/0001-unix-az-alias-bijection.md), [`specs/UnixAliases/Bijection.lean`](./specs/UnixAliases/Bijection.lean))**:
   - Formalizes `UpperLetter` (`A`–`Z`), `CanonicalTool` (26 utilities), `AliasKind` (`command | globalPipe`), `specOf`, `registry`, and all 7 security/structural invariants (`ToolMapInjective`, `ToolMapSurjective`, `ToolMapBijective`, `RegistryPairwiseDistinct`, `PartitionDisjointAndComplete`, `GlobalPipeSyntaxSound`, `DisjointFromReserved`), locked by SHA-256 in [`specs/traceability.json`](./specs/traceability.json).
2. **Machine-Checked Proofs ([`proofs/UnixAliases/BijectionProofs.lean`](./proofs/UnixAliases/BijectionProofs.lean))**:
   - Discharges all 7 invariants and combined theorem `all_invariants_hold` under the Lean 4.36.0 kernel with zero `sorry`, zero `admit`, and zero soundness-bypassing axioms (`make proof-strict`).
3. **Conformance, Strict Zsh, Powerlevel10k & Installer Verification ([`tests/vectors/unix_az_vectors.json`](./tests/vectors/unix_az_vectors.json), [`tests/test_zsh_alias_bij.zsh`](./tests/test_zsh_alias_bij.zsh))**:
   - Replays all 26 conformance vectors against live host `$PATH`, synthetic GNU-prefixed macOS stubs, and synthetic unprefixed Linux/Debian stubs; verifies zero stdout/stderr bytes (Powerlevel10k Instant Prompt), strict Zsh options (`nounset`, `ksh_arrays`, `sh_word_split`, `err_exit`, `no_function_argzero`), `zstyle` opt-out, ownership-checked teardown, all 12 live `pipeline_smoke_tests`, and hermetic installer/uninstaller security tests.
4. **Governance & Security Gate TCB ([`.agents/hooks.json`](./.agents/hooks.json), [`Makefile`](./Makefile))**:
   - Fail-closed `PreToolUse`, `PostToolUse`, and `Stop` hooks, static `jq`-validated `Makefile` dispatch (`"language": "zsh"`), and a 267-assertion adversarial security regression suite (`make test-security`).

---

## Verification & Build Targets

```bash
make check-all        # Run test-security, lint, build, test, check-drift, and proof-strict
make verify-bisect    # Replay every commit via git archive in mktemp -d running make lint + test
make install          # Idempotently link zsh-alias-bij into Oh My Zsh and update .zshrc
make verify-install   # Read-only check of OMZ symlink, .zshrc, 0-byte load, 7+19 aliases, and pipelines
make uninstall        # Safely unlink verified zsh-alias-bij symlink and clean .zshrc
make test-security    # Run 267 adversarial hook, TCB, merge, proof, and traceability checks
make lint             # Verify zero symlinks in src/, zsh -n on src/ & tests/, bash -n on scripts/
make build            # Syntax-verify all .zsh files in src/ & tests/ and .sh files in scripts/
make test             # Validate tests/vectors/*.json and execute tests/test_zsh_alias_bij.zsh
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
| [`docs/specs/`](./docs/specs/0001-unix-az-alias-bijection.md) | **Specification TCB**: RFC-0001 design document for the `A`–`Z` bijection | `spec-*` branch only (`CODEOWNERS`) |
| [`specs/`](./specs/UnixAliases/Bijection.lean) | **Specification TCB (~1%)**: Lean 4 formal specification & [`traceability.json`](./specs/traceability.json) | `spec-*` branch (`traceability.json` also on `issue-*`/`gov-*`) |
| [`proofs/`](./proofs/UnixAliases/BijectionProofs.lean) | **Formal Proofs (~99%)**: Zero-`sorry` Lean 4 proofs discharging `specs/` | `proof-*` branch only (`CODEOWNERS`) |
| [`src/`](./src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh) | **Plugin Implementation**: Consolidated Oh My Zsh plugin & [plugin README](./src/plugins/zsh-alias-bij/README.md) | `issue-*` / `gov-*` branch (`CODEOWNERS`) |
| [`tests/`](./tests/vectors/unix_az_vectors.json) | **Conformance & Unit Tests**: `unix_az_vectors.json` + [`test_zsh_alias_bij.zsh`](./tests/test_zsh_alias_bij.zsh) | `spec-*` (`vectors/`) & `issue-*` (`CODEOWNERS`) |
| [`scripts/`](./scripts/install.sh) | **Installer & Uninstaller**: Idempotent [`install.sh`](./scripts/install.sh) & safe [`uninstall.sh`](./scripts/uninstall.sh) | `issue-*` / `gov-*` branch (`CODEOWNERS`) |
| [`nix/`](./nix/default.nix), [`flake.nix`](./flake.nix) | **Declarative Packaging**: Reproducible Nix/Lix flake, plugin derivation, and 26-tool environment | `issue-*` / `gov-*` branch (`CODEOWNERS`) |
| [`.agents/`](./.agents/hooks.json) | Declarative `project.json`, fail-closed hooks, security test suite, and 5 role skills | `gov-*` branch only (`CODEOWNERS`) |
| [`.github/`](./.github/CODEOWNERS) | Catch-all `CODEOWNERS`, Dependabot, PR/Issue templates, and hardened CI workflows | `gov-*` branch only (`CODEOWNERS`) |

---

## License

Licensed under the [MIT License](./LICENSE) — Copyright (c) 2026 zsh-alias-bij Contributors.
