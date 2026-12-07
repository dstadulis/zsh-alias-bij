# `zsh-alias-bij` Oh My Zsh Plugin

A single consolidated Oh My Zsh plugin implementing a formally verified
**26-to-26 bijection** between uppercase ASCII letters `A`–`Z` and 26 canonical
Unix command-line utilities, partitioned as a disjoint union **`7 ⊔ 19 = 26`**
(`7` command-position starters in `aliases` + `19` global pipe filters and sinks
in `galiases`) for **pipe-free Zsh pipeline composition**.

- **Zero startup I/O**: Emits 0 bytes to `stdout` and `stderr` when sourced
  (Powerlevel10k Instant Prompt safe) and performs zero subshell forks at load
  time.
- **Cross-platform binary resolution**: Automatically prefers macOS Homebrew
  GNU coreutils (`ghead`, `gcut`, `gnl`, `gsort`, `gtail`, `guniq`, `gwc`),
  `pcre2grep`, `bat`, and `fd`, falling back cleanly to unprefixed Linux/NixOS
  and Debian/Ubuntu names (`head`, `cut`, `nl`, `sort`, `tail`, `uniq`, `wc`,
  `grep`, `batcat`, `cat`, `fdfind`).
- **Zsh Plugin Standard compliant**: Supports `zstyle` opt-out and clean
  teardown via `zsh_alias_bij_plugin_unload`
  ([Zsh Plugin Standard](https://wiki.zshell.dev/community/zsh_plugin_standard)).

---

## Pipeline Composition

`zsh-alias-bij` is built for composing multi-stage Unix pipelines with **zero
`|` keystrokes**, not just static single-command aliases. Because Zsh's
`aliases` (`7` starters) and `galiases` (`19` global pipes prefixed with `"| "`)
are provably disjoint (`7 ⊔ 19 = 26`, `aliases ∩ galiases = ∅`), starters and
filters never silently shadow one another: any starter begins a stream and every
subsequent uppercase filter or sink chains directly via whitespace.

```zsh
# Edit system clipboard in $EDITOR and copy the result back
# Expands to: clippaste | vipe | clipcopy
O V C

# Find files, slice top lines, sort, deduplicate, and count
# Expands to: fd | ghead | gsort | guniq | gwc -l
D H S U W

# Parse JSON items from clipboard, sort, deduplicate, and copy back
# Expands to: clippaste | jq -r '.items[]' | gsort | guniq | clipcopy
O J -r '.items[]' S U C

# Search for TODOs with ripgrep, extract unique filenames, and count them
# Expands to: rg 'TODO' | gcut -d: -f1 | gsort | guniq | gwc -l
R 'TODO' K -d: -f1 S U W
```

---

## Complete `A`–`Z` Cheatsheet

### Command-Position Starters (`7` `aliases`)

| Alias | Canonical Expansion | Portable Fallbacks | Description |
| :---: | :--- | :--- | :--- |
| `B` | `bat` | `bat` -> `batcat` -> `cat` | Syntax-highlighted file viewer |
| `D` | `fd` | `fd` -> `fdfind` | Fast directory & file finder |
| `F` | `fzf` | `fzf` | Interactive fuzzy finder |
| `O` | `clippaste` | OMZ `clippaste`, else `pbpaste` / `wl-paste` / `xclip` / `xsel` | Emit system clipboard to stdout |
| `Q` | `chronic` | `chronic` | Run command silently unless it exits non-zero |
| `R` | `rg` | `rg` | Ripgrep recursive text search |
| `Z` | `zi` | `zi` (`zoxide init zsh`) | Interactive `zoxide` directory jump |

### Global Pipe Filters & Sinks (`19` `galiases`)

| Alias | Canonical Expansion | Portable Fallback | Description |
| :---: | :--- | :--- | :--- |
| `A` | `\| awk` | `\| awk` | Column/record stream processor |
| `C` | `\| clipcopy` | OMZ `clipcopy`, else `pbcopy` / `wl-copy` / `xclip` / `xsel` | Pipe stdout to system clipboard |
| `E` | `\| sed -E` | `\| sed -E` | Extended regex stream editor |
| `G` | `\| pcre2grep --color=auto` | `\| grep --color=auto` | PCRE2 / regex line filter |
| `H` | `\| ghead` | `\| head` | Leading lines filter |
| `I` | `\| ifne` | `\| ifne` | Run command only if stdin is non-empty |
| `J` | `\| jq` | `\| jq` | JSON query & transform filter |
| `K` | `\| gcut` | `\| cut` | Delimited field cutter |
| `L` | `\| less -FRX` | `\| less -FRX` | Smart ANSI-preserving pager |
| `M` | `\| mlr` | `\| mlr` | Miller CSV/TSV/JSONL processor |
| `N` | `\| gnl -ba` | `\| nl -ba` | Number all lines (including blank) |
| `P` | `\| parallel` | `\| parallel` | GNU Parallel concurrent job runner |
| `S` | `\| gsort` | `\| sort` | GNU / POSIX line sorter |
| `T` | `\| gtail` | `\| tail` | Trailing lines / follow filter |
| `U` | `\| guniq` | `\| uniq` | Adjacent duplicate line filter |
| `V` | `\| vipe` | `\| vipe` | Interactive `$EDITOR` pipeline stage |
| `W` | `\| gwc -l` | `\| wc -l` | Line counter |
| `X` | `\| xargs` | `\| xargs` | Argument-list batch executor |
| `Y` | `\| yq` | `\| yq` | YAML/TOML/XML query processor |

---

## More Pipeline Examples

```zsh
# Find JSON files, read them, extract items, sort, deduplicate, count, and page
D '\.json$' X cat J -r '.items[]' S U W L

# Extract field 2 from colon-delimited records, number every line, copy to clipboard
cat records.txt K -d: -f2 N C

# Search with ripgrep, filter matches, inspect interactively in $EDITOR, count lines
R 'TODO' G 'urgent' V W

# Convert CSV to JSON via Miller and query with jq
cat metrics.csv M --icsv --ojson cat J -r '.[] | "\(.name)=\(.value)"'

# Query YAML and inspect first 20 lines
cat config.yaml Y '.services' H -n 20
```

> **Tip (Bypassing Global Aliases)**: Quote or escape any standalone uppercase
> letter (`'S'`, `"W"`, `\L`) whenever you need the literal character as an
> argument. Lowercase commands (including Zsh builtin `r` and POSIX/BSD `w`)
> are never shadowed because Zsh alias lookup is strictly case-sensitive.

---

## Configuration & Unloading

### Disabling Aliases via `zstyle`

Place the following in `~/.zshrc` **before** sourcing Oh My Zsh to skip alias
registration cleanly:

```zsh
zstyle ':omz:plugins:zsh-alias-bij' aliases no
```

### Runtime Teardown

Call `zsh_alias_bij_plugin_unload` to remove all aliases defined by this plugin
(without touching pre-existing user aliases or Oh My Zsh's `clipcopy` /
`clippaste` helpers):

```zsh
zsh_alias_bij_plugin_unload
```
