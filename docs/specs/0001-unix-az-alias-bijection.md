# RFC-0001: Formally Verified `A`–`Z` Unix Utility Oh My Zsh Alias Bijection

- **RFC Number**: `0001`
- **Tracking Issue**: `#1`
- **Formal Spec Module**: `specs/UnixAliases/Bijection.lean`
- **Proof Module**: `proofs/UnixAliases/BijectionProofs.lean`
- **Conformance Vectors**: `tests/vectors/unix_az_vectors.json`
- **Implementation Target**: `src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh`
- **Status**: `Draft (RFC Phase)`

---

## 1. Summary & Motivation

Interactive Unix shell workflows spend a disproportionate amount of keystrokes
repeatedly typing `|` pipe delimiters and high-frequency text, structured-data,
search, clipboard, and batching utilities (`awk`, `sed -E`, `jq`, `sort`,
`uniq`, `wc -l`, `xargs`, `less -FRX`, `rg`, `fd`, `bat`, `fzf`, `mlr`, `yq`,
`parallel`, `moreutils`). Ad-hoc personal alias lists accumulate over time,
suffer from shadowing collisions across machines, break portability between
macOS Homebrew (`g*` GNU coreutils) and Linux/NixOS unprefixed toolchains, and
silently emit startup output that violates Powerlevel10k Instant Prompt.

This RFC specifies a **single consolidated Oh My Zsh plugin** (`zsh-alias-bij`,
delivered at `src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh`) backed by a
**machine-checked Lean 4 specification** (`specs/UnixAliases/Bijection.lean`)
that locks a total, collision-free **26-to-26 bijection** between the uppercase
ASCII alphabet `UpperLetter` (`A`–`Z`) and 26 distinct canonical Unix utilities
(`CanonicalTool`).

Crucially, `zsh-alias-bij` is engineered for **pipeless Zsh pipeline
composition**, not merely static single-command aliases. The 26 letters are
formally partitioned as a **disjoint union `7 ⊔ 19 = 26`** across Zsh's two
independent alias tables:

- **7 command-position starters** (`AliasKind.command`, registered in Zsh
  `aliases` via `alias <L>='<expansion>'`) that originate streams, search, or
  navigate without hijacking mid-line tokens, and
- **19 global pipe filters and sinks** (`AliasKind.globalPipe`, registered in
  Zsh `galiases` via `alias -g <L>='<expansion>'`), each prefixed with `"| "`
  so filters and sinks chain directly via whitespace with zero `|` keystrokes.

Because the two subsets are provably disjoint (`7 ⊔ 19 = 26`), starters and
global pipes never silently shadow one another, allowing multi-stage Unix
pipelines to compose like a compact, pipe-free algebra:

```zsh
# Edit clipboard contents in $EDITOR and copy back (clippaste | vipe | clipcopy)
O V C

# Find files, slice, sort, deduplicate, and count (fd | ghead | gsort | guniq | gwc -l)
D H S U W

# Extract JSON items from clipboard, sort, deduplicate, and copy back
O J -r '.items[]' S U C

# Find JSON files, stream contents, extract items, sort, deduplicate, count, page
D '\.json$' X cat J '.items[]' S U W L
```

---

## 2. Plugin Architecture & Subsystem Design

### 2.1 Single Consolidated Oh My Zsh Plugin

All 26 aliases are delivered through a single, self-contained Oh My Zsh plugin:

- **Canonical plugin path**: `src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh`
- **No multi-file alias fragmentation**: Every alias, cross-platform binary
  resolution rule, `zstyle` opt-out check, and unload hook lives in one audited
  entry file tracked via SHA-256 in `specs/traceability.json`.
- **Zsh Plugin Standard alignment**: Follows the
  [Zsh Plugin Standard](https://wiki.zshell.dev/community/zsh_plugin_standard)
  for `ZERO` path detection, zero global namespace pollution beyond documented
  symbols, and deterministic plugin teardown (`zsh_alias_bij_plugin_unload`).

### 2.2 Locked 26-to-26 `UpperLetter <-> CanonicalTool` Bijection Table

Every uppercase ASCII letter `A`–`Z` maps to exactly one `CanonicalTool`, one
`AliasKind`, one canonical binary/expansion, and one deterministic cross-platform
portable fallback chain:

| Letter | Kind (`AliasKind`) | Zsh Table | Canonical Tool | Canonical Binary | Portable Fallback Binaries | Canonical Expansion | Portable Expansion | Primary Role |
| :---: | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `A` | `globalPipe` | `galiases` | `awk` | `awk` | `awk` | `\| awk` | `\| awk` | Column/record stream processor |
| `B` | `command` | `aliases` | `bat` | `bat` | `bat`, `batcat`, `cat` | `bat` | `bat` | Syntax-highlighted file viewer |
| `C` | `globalPipe` | `galiases` | `clipcopy` | `clipcopy` | `clipcopy`, `pbcopy`, `wl-copy`, `xclip`, `xsel` | `\| clipcopy` | `\| clipcopy` | Pipe stdout to system clipboard |
| `D` | `command` | `aliases` | `fd` | `fd` | `fd`, `fdfind` | `fd` | `fd` | Fast directory & file finder |
| `E` | `globalPipe` | `galiases` | `sed` | `sed` | `sed` | `\| sed -E` | `\| sed -E` | Extended regex stream editor |
| `F` | `command` | `aliases` | `fzf` | `fzf` | `fzf` | `fzf` | `fzf` | Interactive fuzzy finder |
| `G` | `globalPipe` | `galiases` | `pcre2grep` | `pcre2grep` | `pcre2grep`, `grep` | `\| pcre2grep --color=auto` | `\| grep --color=auto` | PCRE2 / regex line filter |
| `H` | `globalPipe` | `galiases` | `ghead` | `ghead` | `ghead`, `head` | `\| ghead` | `\| head` | Leading lines filter |
| `I` | `globalPipe` | `galiases` | `ifne` | `ifne` | `ifne` | `\| ifne` | `\| ifne` | Run command only if stdin non-empty |
| `J` | `globalPipe` | `galiases` | `jq` | `jq` | `jq` | `\| jq` | `\| jq` | JSON query & transform filter |
| `K` | `globalPipe` | `galiases` | `gcut` | `gcut` | `gcut`, `cut` | `\| gcut` | `\| cut` | Delimited field cutter |
| `L` | `globalPipe` | `galiases` | `less` | `less` | `less` | `\| less -FRX` | `\| less -FRX` | Smart ANSI-preserving pager |
| `M` | `globalPipe` | `galiases` | `mlr` | `mlr` | `mlr` | `\| mlr` | `\| mlr` | Miller CSV/TSV/JSONL processor |
| `N` | `globalPipe` | `galiases` | `gnl` | `gnl` | `gnl`, `nl` | `\| gnl -ba` | `\| nl -ba` | Number all lines (including blank) |
| `O` | `command` | `aliases` | `clippaste` | `clippaste` | `clippaste`, `pbpaste`, `wl-paste`, `xclip`, `xsel` | `clippaste` | `clippaste` | Emit system clipboard to stdout |
| `P` | `globalPipe` | `galiases` | `parallel` | `parallel` | `parallel` | `\| parallel` | `\| parallel` | GNU Parallel concurrent job runner |
| `Q` | `command` | `aliases` | `chronic` | `chronic` | `chronic` | `chronic` | `chronic` | Run command silently unless it fails |
| `R` | `command` | `aliases` | `rg` | `rg` | `rg` | `rg` | `rg` | Ripgrep recursive text search |
| `S` | `globalPipe` | `galiases` | `gsort` | `gsort` | `gsort`, `sort` | `\| gsort` | `\| sort` | GNU / POSIX line sorter |
| `T` | `globalPipe` | `galiases` | `gtail` | `gtail` | `gtail`, `tail` | `\| gtail` | `\| tail` | Trailing lines / follow filter |
| `U` | `globalPipe` | `galiases` | `guniq` | `guniq` | `guniq`, `uniq` | `\| guniq` | `\| uniq` | Adjacent duplicate line filter |
| `V` | `globalPipe` | `galiases` | `vipe` | `vipe` | `vipe` | `\| vipe` | `\| vipe` | Interactive `$EDITOR` pipeline stage |
| `W` | `globalPipe` | `galiases` | `gwc` | `gwc` | `gwc`, `wc` | `\| gwc -l` | `\| wc -l` | Line counter |
| `X` | `globalPipe` | `galiases` | `xargs` | `xargs` | `xargs` | `\| xargs` | `\| xargs` | Argument-list batch executor |
| `Y` | `globalPipe` | `galiases` | `yq` | `yq` | `yq` | `\| yq` | `\| yq` | YAML/TOML/XML query processor |
| `Z` | `command` | `aliases` | `zoxide` | `zoxide` | `zoxide` | `zi` | `zi` | Interactive `zoxide` directory jump |

### 2.3 Mutual-Exclusion Partition for Pipeless Composition (`7 ⊔ 19 = 26`)

Static alias collections treat every shorthand identically in command position,
forcing users to type explicit `|` delimiters between every stage. `zsh-alias-bij`
instead exploits Zsh's two independent associative alias tables to turn the 26
letters into a composable, pipe-free pipeline grammar:

- **`aliases` (`alias <L>='...'`)** expands `<L>` **only in command position**
  (start of command, after `;`, `|`, `&&`, `||`, or after an alias ending in a
  trailing space).
- **`galiases` (`alias -g <L>='...'`)** expands `<L>` **anywhere an unquoted
  standalone word appears** in the command line.

The 26 letters are strictly partitioned into a disjoint union (`7 ⊔ 19 = 26`):

1. **Command-Position Starters (`7` letters: `B`, `D`, `F`, `O`, `Q`, `R`, `Z`)**:
   - Originate pipelines (`B`, `D`, `O`, `R`), launch interactive selectors or
     shell-state navigation (`F`, `Z`), or wrap command execution (`Q`).
   - Placing them in `aliases` prevents unintended mid-line expansion while
     still allowing piped usage after an explicit `|` (e.g., `D | F` or
     `cat log | R error`).
2. **Global Pipe Filters and Sinks (`19` letters: `A`, `C`, `E`, `G`, `H`, `I`,
   `J`, `K`, `L`, `M`, `N`, `P`, `S`, `T`, `U`, `V`, `W`, `X`, `Y`)**:
   - Every expansion begins with `"| "` followed by a non-space command token,
     allowing direct suffix chaining via whitespace alone without typing `|`.
   - During Zsh lexical expansion, a starter from `aliases` begins the stream
     and each subsequent global-pipe letter from `galiases` splices in a new
     pipeline stage (for example, `O V C` expands to `clippaste | vipe | clipcopy`,
     and `D H S U W` expands to `fd | ghead | gsort | guniq | gwc -l`).
   - Because `aliases` and `galiases` keys are provably mutually exclusive, no
     letter ever exists in both tables simultaneously or suffers silent table
     shadowing:
     - `|commandEntries| = 7`
     - `|globalPipeEntries| = 19`
     - `commandEntries ∩ globalPipeEntries = ∅`
     - `commandEntries ∪ globalPipeEntries = UpperLetter` (`26` letters)

### 2.4 Cross-Platform Binary Resolution (macOS Homebrew `g*` vs Linux/NixOS)

At source time, the plugin resolves each utility deterministically using pure
Zsh hash-table lookups (`$+commands[<bin>]` and `$+functions[<fn>]`) without
forking subshells:

1. **GNU Coreutils Prefix Preference (`H`, `K`, `N`, `S`, `T`, `U`, `W`)**:
   - On macOS with Homebrew `coreutils` installed (typically under
     `/opt/homebrew/bin` or `/usr/local/bin`), GNU binaries are prefixed with
     `g` (`ghead`, `gcut`, `gnl`, `gsort`, `gtail`, `guniq`, `gwc`). When
     present on `$PATH`, the plugin selects the `g*` binary so GNU flags and
     behavior are consistent across macOS and Linux.
   - On Linux, NixOS, and macOS environments without Homebrew `coreutils`, the
     plugin falls back automatically to the unprefixed binary (`head`, `cut`,
     `nl`, `sort`, `tail`, `uniq`, `wc`) while preserving exact flag contracts
     (`-ba` for `nl`, `-l` for `wc`).
2. **PCRE2 vs POSIX/GNU Grep (`G`)**:
   - Selects `| pcre2grep --color=auto` when `pcre2grep` is present on `$PATH`,
     falling back to `| grep --color=auto` otherwise.
3. **Debian/Ubuntu Packaged Binary Renames (`B`, `D`)**:
   - `B` probes `bat` → `batcat` → `cat`.
   - `D` probes `fd` → `fdfind`.
4. **Zoxide Interactive Jumper (`Z`)**:
   - `Z` binds `alias Z='zi'`, delegating to the `zi` shell function registered
     by `eval "$(zoxide init zsh)"`. The plugin does not run `zoxide init`
     implicitly, preserving user shell configuration order and zero-fork
     startup performance.
5. **`moreutils` and GNU `parallel` Coexistence (`I`, `P`, `Q`, `V`)**:
   - Both `moreutils` and GNU `parallel` ship a `parallel` executable. The
     canonical environment prioritizes GNU `parallel` for `P` while retaining
     `ifne` (`I`), `chronic` (`Q`), and `vipe` (`V`) from `moreutils` (via
     `brew link --overwrite parallel` on Homebrew or `lib.hiPrio pkgs.parallel`
     in Nix).

### 2.5 Oh My Zsh `clipcopy` / `clippaste` Integration

`C` (`| clipcopy`) and `O` (`clippaste`) integrate seamlessly with Oh My Zsh's
cross-platform `lib/clipboard.zsh` helpers:

- When `$+functions[clipcopy]` or `$+commands[clipcopy]` is available (the
  standard Oh My Zsh runtime), `C` expands to `| clipcopy` and `O` expands to
  `clippaste`.
- When the plugin is sourced standalone outside Oh My Zsh, deterministic native
  fallbacks are probed in priority order:
  - **`C` (copy)**: `clipcopy` → `pbcopy` (macOS) → `wl-copy` (Wayland) →
    `xclip -selection clipboard` (X11) → `xsel --clipboard --input` (X11).
  - **`O` (paste)**: `clippaste` → `pbpaste` (macOS) → `wl-paste` (Wayland) →
    `xclip -selection clipboard -o` (X11) → `xsel --clipboard --output` (X11).
- If no clipboard command is available (e.g., headless CI container), the plugin
  still defines the canonical alias (`| clipcopy` / `clippaste`) so the 26-letter
  bijection remains total and consistent across environments without emitting
  startup warnings.

### 2.6 Powerlevel10k Instant Prompt Startup Contract

Powerlevel10k Instant Prompt flags any console output printed during `.zshrc`
initialization. Therefore, sourcing `zsh-alias-bij.plugin.zsh` enforces a strict
**Zero Startup I/O Contract**:

- **Zero bytes to `stdout`**, **zero bytes to `stderr`** under all execution
  paths (normal load, opt-out via `zstyle`, missing optional binaries, or
  repeated re-sourcing).
- **Zero external subprocesses** during initialization: resolution relies
  exclusively on Zsh built-in hash lookups (`$+commands[...]`, `$+functions[...]`)
  and `zstyle`.
- **Zero mutation of shell options** visible to the caller: internal helpers use
  `emulate -L zsh` so caller options (`EXTENDED_GLOB`, `SH_WORD_SPLIT`, etc.)
  remain untouched.

### 2.7 Zsh Plugin Standard Opt-Out (`zstyle`) & Unload Teardown

1. **Declarative Opt-Out (`zstyle`)**:
   - Users can disable alias registration without removing the plugin from
     `plugins=(...)` by placing the following before sourcing Oh My Zsh:
     ```zsh
     zstyle ':omz:plugins:zsh-alias-bij' aliases no
     ```
   - When `:omz:plugins:zsh-alias-bij` `aliases` evaluates to `no` (checked via
     `zstyle -T ':omz:plugins:zsh-alias-bij' aliases` or explicit `no` match),
     the plugin installs zero `aliases` and zero `galiases`, emits zero output,
     and still exposes a clean `zsh_alias_bij_plugin_unload` function.
2. **Clean Teardown (`zsh_alias_bij_plugin_unload`)**:
   - Implements the
     [Zsh Plugin Standard unload contract](https://wiki.zshell.dev/community/zsh_plugin_standard#unload-function):
     - Tracks keys installed by the plugin in private global arrays
       `_ZSH_ALIAS_BIJ_CMD_KEYS` and `_ZSH_ALIAS_BIJ_GLOBAL_KEYS`.
     - Calling `zsh_alias_bij_plugin_unload` removes every tracked command alias
       from `aliases` (`unalias -- "$k"`) and every tracked global alias from
       `galiases` (`unalias -g -- "$k"`), unsets plugin internal state arrays,
       unfunctions internal helper functions, and unfunctions
       `zsh_alias_bij_plugin_unload` itself.
     - Re-sourcing the plugin after `zsh_alias_bij_plugin_unload` cleanly
       restores the full 26-letter bijection.

---

## 3. Formal Specification & Security Invariants (`specs/UnixAliases/Bijection.lean`)

`specs/UnixAliases/Bijection.lean` defines the finite inductive domain
`UpperLetter` (26 constructors `A..Z`), codomain `CanonicalTool` (26
constructors), partition tag `AliasKind` (`command | globalPipe`), record
`AliasEntry`, total specification map `specOf : UpperLetter → AliasEntry`,
projection `toolOf : UpperLetter → CanonicalTool`, full table `registry`,
partition slices `commandEntries` and `globalPipeEntries`, and universal
`reservedIdentifiers`.

All seven security and structural invariants are stated as authentic Lean 4
`Prop` definitions in `specs/UnixAliases/Bijection.lean` with **zero `sorry`
and zero axioms**, and will be machine-discharged by `prover` in
`proofs/UnixAliases/BijectionProofs.lean`:

| Invariant ID | Lean 4 Definition (`specs/UnixAliases/Bijection.lean`) | Property Description | Phase 1 (`spec-rfc` / `proof-strict`) | Phase 2 (`proofs/UnixAliases/BijectionProofs.lean`) |
| :--- | :--- | :--- | :--- | :--- |
| `INV-0002-1` | `UnixAliases.ToolMapInjective` | `∀ l₁ l₂, toolOf l₁ = toolOf l₂ → l₁ = l₂` (no two letters map to the same tool) | Defined (0 `sorry`) | Discharged (0 `sorry`) |
| `INV-0002-2` | `UnixAliases.ToolMapSurjective` | `∀ t, ∃ l, toolOf l = t` (every canonical tool is assigned a letter) | Defined (0 `sorry`) | Discharged (0 `sorry`) |
| `INV-0002-3` | `UnixAliases.ToolMapBijective` | `ToolMapInjective ∧ ToolMapSurjective` (exact 26-to-26 bijection) | Defined (0 `sorry`) | Discharged (0 `sorry`) |
| `INV-0002-4` | `UnixAliases.RegistryPairwiseDistinct` | Pairwise distinct letters, string names, tools, canonical expansions, and portable expansions across `registry`, consistent with `specOf` | Defined (0 `sorry`) | Discharged (0 `sorry`) |
| `INV-0002-5` | `UnixAliases.PartitionDisjointAndComplete` | `commandEntries` (7) and `globalPipeEntries` (19) form a disjoint, exhaustive `7 + 19 = 26` partition of `UpperLetter` | Defined (0 `sorry`) | Discharged (0 `sorry`) |
| `INV-0002-6` | `UnixAliases.GlobalPipeSyntaxSound` | Every `globalPipe` expansion starts with `"| <non-space>"`, every `command` expansion is non-empty and non-pipe, and `canonicalBinary` heads `portableBinaries` | Defined (0 `sorry`) | Discharged (0 `sorry`) |
| `INV-0002-7` | `UnixAliases.DisjointFromReserved` | Every registered alias name is a single ASCII uppercase letter `'A'..'Z'` and disjoint from `reservedIdentifiers` | Defined (0 `sorry`) | Discharged (0 `sorry`) |
| `INV-0002-0` | `UnixAliases.registry_length_eq_26` | Sanity theorem `registry.length = 26 := rfl` | Proved (`rfl`, 0 `sorry`) | Re-exported / Verified |

Traceability registration in `specs/traceability.json` tracks this entire family
under mapping ID `INV-0002-unix-az-bijection`.

---

## 4. Conformance Test Vectors (`tests/vectors/unix_az_vectors.json`)

To bridge the Lean 4 formal specification and the runtime Zsh plugin (Tier 2
drift prevention), `tests/vectors/unix_az_vectors.json` encodes deterministic
machine-readable test vectors validated by `make gen-vectors` and replayed by
`tests/test_zsh_alias_bij.zsh`:

- **`schema_version`**: `1`
- **`spec_module`**: `"specs/UnixAliases/Bijection.lean"`
- **`vectors`**: 26 deterministic entries (ordered `A`–`Z`), each containing:
  `id`, `letter`, `kind`, `tool`, `canonical_binary`, `portable_binaries`,
  `canonical_expansion`, and `portable_expansion`.
- **`reserved_identifiers`**: All 38 universal reserved identifiers (lowercase
  `a`–`z`, Zsh 1–2 char builtins/reserved words `bg`, `cd`, `do`, `fc`, `fg`,
  `fi`, `if`, `r`, and Oh My Zsh core aliases `md`, `rd`, `ll`, `la`, `lsa`)
  that MUST remain absent from plugin-defined alias mutations.
- **`pipeline_smoke_tests`**: Deterministic non-interactive Zsh pipeline
  executions exercising global pipe chaining (`S`, `U`, `W`, `A`, `E`, `H`,
  `T`, `K`, `N`, `G`, `X`, `J`, `I`, `M`, `Y`, `P`) and command starters (`B`,
  `Q`, `R`), with exact `expected_stdout`, `expected_exit_code`, and
  `requires_tools` metadata so CI runners verify core pipelines unconditionally
  and extended utilities whenever present on `$PATH`.

Phase 2 `tests/test_zsh_alias_bij.zsh` MUST verify:

1. Zero `stdout` and zero `stderr` bytes emitted when sourcing
   `zsh-alias-bij.plugin.zsh` (Powerlevel10k Instant Prompt test).
2. Exact 7 command aliases in `aliases` and 19 global aliases in `galiases` with
   empty intersection and total coverage of `A`–`Z`.
3. Every resolved expansion matches either `canonical_expansion` or a valid
   fallback derived from `portable_binaries` / `portable_expansion`.
4. Zero mutations to any identifier in `reserved_identifiers`.
5. `zstyle ':omz:plugins:zsh-alias-bij' aliases no` prevents all 26 alias
   registrations.
6. `zsh_alias_bij_plugin_unload` removes all 26 plugin-registered aliases and
   cleans up plugin state cleanly.
7. Deterministic replay of all applicable `pipeline_smoke_tests`.

---

## 5. Collision Analysis, Compatibility & Security Considerations

### 5.1 Universal Zsh & POSIX Reserved Identifier Disjointness

Zsh's `aliases` and `galiases` tables are strictly case-sensitive. Using only
single uppercase ASCII letters `A`–`Z` guarantees zero collisions with:

- **Lowercase single-letter commands and builtins (`a`–`z`)**: Notably Zsh's
  1-character builtin `r` (`fc -e -`) and POSIX/BSD `w` (`/usr/bin/w`) remain
  100% intact.
- **Short Zsh builtins and reserved words**: `bg`, `cd`, `do`, `fc`, `fg`,
  `fi`, `if`, `r` are strictly lowercase.
- **Oh My Zsh core library aliases**: `md`, `rd`, `ll`, `la`, `lsa` (defined by
  `lib/directories.zsh` and `lib/theme-and-appearance.zsh`) are strictly
  lowercase.

### 5.2 macOS Case-Insensitive APFS Note on `W`

On standard macOS installations with case-insensitive APFS filesystems,
`/usr/bin/w` (the POSIX/BSD logged-in users utility) matches the path lookup
`W` at the filesystem level if a user invokes `W` in command position without
an alias.

With `zsh-alias-bij` loaded:

- Lowercase `w` continues to resolve directly to `/usr/bin/w` because Zsh's
  `aliases` and `galiases` lookups are case-sensitive.
- Uppercase `W` is intercepted by Zsh's `galiases` table *prior* to filesystem
  `PATH` lookup and expands to `| gwc -l` (or `| wc -l`).
- If a user explicitly wants a literal uppercase `W` word (or to bypass any
  alias), Zsh's standard quoting or backslash escape (`\W`, `'W'`, `"W"`)
  bypasses alias expansion completely.

### 5.3 Global Alias (`alias -g`) Ergonomics & Quoting Rules

Zsh expands `galiases` **only** when a token appears as an unquoted standalone
shell word:

- **Safe (never expanded)**: CLI flags (`-A`, `-G`, `-L`, `-S`, `-W`),
  parameter references (`$A`, `${X}`), variable assignments (`M=1`, `export J=2`),
  path segments (`/tmp/A/B`), and single- or double-quoted strings (`'S'`,
  `"W"`).
- **Requires awareness**: Unquoted single-uppercase loop variables (e.g.,
  `for X in ...`) or bare uppercase arguments (`echo L`) trigger `galiases`
  expansion in interactive shells. Use descriptive lowercase variable names
  (`for item in ...`) or quote/escape (`echo 'L'`, `echo \L`). Non-interactive
  Zsh scripts (`zsh script.zsh`) do not enable alias expansion unless
  `setopt ALIASES` is explicitly combined with sourcing the plugin.

### 5.4 Threat Model & Trusted Computing Base (TCB)

- **Zero dynamic `eval`**: `zsh-alias-bij.plugin.zsh` MUST NOT call `eval` on
  environment variables, filenames, or user data.
- **No symlinks**: Both `specs/` and `src/` reject symbolic links via
  `make lint` and `make check-drift`.
- **Tamper-evident traceability**: `specs/UnixAliases/Bijection.lean` and
  `src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh` are SHA-256 pinned in
  `specs/traceability.json` and audited by `make check-drift` and
  `make proof-strict`.

---

## 6. Declarative Packaging (`nix/` & `flake.nix`)

Phase 2 packaging (`nix/` and `flake.nix`) provides reproducible installation
of the Oh My Zsh plugin (`share/zsh/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh`)
and an optional declarative Nix/Lix tool bundle (`zsh-alias-bij-env`) covering
all 26 canonical utilities from `nixpkgs`:

| Letter(s) | Utility Binary | `nixpkgs` Package Attribute | Platform / Priority Notes |
| :--- | :--- | :--- | :--- |
| `A` | `awk` | `pkgs.gawk` | GNU Awk (`awk` symlink included) |
| `B` | `bat` | `pkgs.bat` | Canonical `bat` |
| `C`, `O` | `clipcopy` / `clippaste` | Oh My Zsh `lib/clipboard.zsh` + `pkgs.wl-clipboard` / `pkgs.xclip` / `pkgs.xsel` (Linux) | macOS uses built-in `pbcopy` / `pbpaste` |
| `D` | `fd` | `pkgs.fd` | Canonical `fd` |
| `E` | `sed` | `pkgs.gnused` | GNU Sed (`sed -E`) |
| `F` | `fzf` | `pkgs.fzf` | Interactive fuzzy finder |
| `G` | `pcre2grep` | `pkgs.pcre2` | Provides `pcre2grep` (fallback: `pkgs.gnugrep`) |
| `H`, `K`, `N`, `S`, `T`, `U`, `W` | `head`, `cut`, `nl`, `sort`, `tail`, `uniq`, `wc` | `pkgs.coreutils` | Unprefixed GNU coreutils on Linux/Nix; Homebrew `g*` supported on macOS |
| `I`, `Q`, `V` | `ifne`, `chronic`, `vipe` | `pkgs.moreutils` | Lower priority than GNU `parallel` to resolve `parallel` collision |
| `J` | `jq` | `pkgs.jq` | JSON processor |
| `L` | `less` | `pkgs.less` | Pager (`less -FRX`) |
| `M` | `mlr` | `pkgs.miller` | Structured tabular/JSONL stream processor |
| `P` | `parallel` | `lib.hiPrio pkgs.parallel` | GNU Parallel takes precedence over `moreutils`'s `parallel` |
| `R` | `rg` | `pkgs.ripgrep` | Recursive regex search |
| `X` | `xargs` | `pkgs.findutils` | GNU `xargs` |
| `Y` | `yq` | `pkgs.yq-go` | Go `yq` v4 YAML/TOML/XML processor |
| `Z` | `zoxide` | `pkgs.zoxide` | Provides `zoxide` (`eval "$(zoxide init zsh)"` registers `zi`) |
