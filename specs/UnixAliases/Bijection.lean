-- SPDX-License-Identifier: MIT
/-
  Trusted Specification (~1% TCB): 26-Letter Uppercase A-Z Unix Alias Bijection
  Modifications require a `spec-*` branch and Human TPM CODEOWNERS approval on GitHub.
  Full proof discharge of all invariants is performed in `proofs/UnixAliases/BijectionProofs.lean`.
-/
namespace UnixAliases

/-- The 26 uppercase ASCII letters `A` through `Z` serving as single-keystroke alias keys. -/
inductive UpperLetter where
  | A | B | C | D | E | F | G | H | I | J | K | L | M
  | N | O | P | Q | R | S | T | U | V | W | X | Y | Z
  deriving Repr, DecidableEq

/-- Render an `UpperLetter` to its exact single-character uppercase ASCII shell identifier. -/
def UpperLetter.toString : UpperLetter → String
  | .A => "A" | .B => "B" | .C => "C" | .D => "D" | .E => "E" | .F => "F"
  | .G => "G" | .H => "H" | .I => "I" | .J => "J" | .K => "K" | .L => "L"
  | .M => "M" | .N => "N" | .O => "O" | .P => "P" | .Q => "Q" | .R => "R"
  | .S => "S" | .T => "T" | .U => "U" | .V => "V" | .W => "W" | .X => "X"
  | .Y => "Y" | .Z => "Z"

instance : ToString UpperLetter := ⟨UpperLetter.toString⟩

/-- Exhaustive ordered list of all 26 uppercase ASCII letters `A` through `Z`. -/
def allLetters : List UpperLetter :=
  [ .A, .B, .C, .D, .E, .F, .G, .H, .I, .J, .K, .L, .M
  , .N, .O, .P, .Q, .R, .S, .T, .U, .V, .W, .X, .Y, .Z ]

/-- The 26 distinct canonical Unix utilities forming the codomain of the `A`–`Z` bijection. -/
inductive CanonicalTool where
  | awk
  | bat
  | clipcopy
  | fd
  | sed
  | fzf
  | pcre2grep
  | ghead
  | ifne
  | jq
  | gcut
  | less
  | mlr
  | gnl
  | clippaste
  | parallel
  | chronic
  | rg
  | gsort
  | gtail
  | guniq
  | vipe
  | gwc
  | xargs
  | yq
  | zoxide
  deriving Repr, DecidableEq

/-- Exhaustive ordered list of all 26 canonical Unix utilities. -/
def allTools : List CanonicalTool :=
  [ .awk, .bat, .clipcopy, .fd, .sed, .fzf, .pcre2grep, .ghead, .ifne, .jq
  , .gcut, .less, .mlr, .gnl, .clippaste, .parallel, .chronic, .rg, .gsort
  , .gtail, .guniq, .vipe, .gwc, .xargs, .yq, .zoxide ]

/-- Zsh alias table classification:
    - `command`: registered in `aliases` (`alias <L>='...'`), expanding only in command position.
    - `globalPipe`: registered in `galiases` (`alias -g <L>='| ...'`), expanding anywhere as a pipe stage. -/
inductive AliasKind where
  | command
  | globalPipe
  deriving Repr, DecidableEq

/-- Complete specification record for a single uppercase alias binding. -/
structure AliasEntry where
  letter             : UpperLetter
  kind               : AliasKind
  tool               : CanonicalTool
  canonicalBinary    : String
  portableBinaries   : List String
  canonicalExpansion : String
  portableExpansion  : String
  deriving Repr, DecidableEq

/-- Total locked specification mapping every uppercase letter `A`–`Z` to its `AliasEntry`. -/
def specOf : UpperLetter → AliasEntry
  | .A =>
      { letter := .A
        kind := .globalPipe
        tool := .awk
        canonicalBinary := "awk"
        portableBinaries := ["awk"]
        canonicalExpansion := "| awk"
        portableExpansion := "| awk" }
  | .B =>
      { letter := .B
        kind := .command
        tool := .bat
        canonicalBinary := "bat"
        portableBinaries := ["bat", "batcat", "cat"]
        canonicalExpansion := "bat"
        portableExpansion := "bat" }
  | .C =>
      { letter := .C
        kind := .globalPipe
        tool := .clipcopy
        canonicalBinary := "clipcopy"
        portableBinaries := ["clipcopy", "pbcopy", "wl-copy", "xclip", "xsel"]
        canonicalExpansion := "| clipcopy"
        portableExpansion := "| clipcopy" }
  | .D =>
      { letter := .D
        kind := .command
        tool := .fd
        canonicalBinary := "fd"
        portableBinaries := ["fd", "fdfind"]
        canonicalExpansion := "fd"
        portableExpansion := "fd" }
  | .E =>
      { letter := .E
        kind := .globalPipe
        tool := .sed
        canonicalBinary := "sed"
        portableBinaries := ["sed"]
        canonicalExpansion := "| sed -E"
        portableExpansion := "| sed -E" }
  | .F =>
      { letter := .F
        kind := .command
        tool := .fzf
        canonicalBinary := "fzf"
        portableBinaries := ["fzf"]
        canonicalExpansion := "fzf"
        portableExpansion := "fzf" }
  | .G =>
      { letter := .G
        kind := .globalPipe
        tool := .pcre2grep
        canonicalBinary := "pcre2grep"
        portableBinaries := ["pcre2grep", "grep"]
        canonicalExpansion := "| pcre2grep --color=auto"
        portableExpansion := "| grep --color=auto" }
  | .H =>
      { letter := .H
        kind := .globalPipe
        tool := .ghead
        canonicalBinary := "ghead"
        portableBinaries := ["ghead", "head"]
        canonicalExpansion := "| ghead"
        portableExpansion := "| head" }
  | .I =>
      { letter := .I
        kind := .globalPipe
        tool := .ifne
        canonicalBinary := "ifne"
        portableBinaries := ["ifne"]
        canonicalExpansion := "| ifne"
        portableExpansion := "| ifne" }
  | .J =>
      { letter := .J
        kind := .globalPipe
        tool := .jq
        canonicalBinary := "jq"
        portableBinaries := ["jq"]
        canonicalExpansion := "| jq"
        portableExpansion := "| jq" }
  | .K =>
      { letter := .K
        kind := .globalPipe
        tool := .gcut
        canonicalBinary := "gcut"
        portableBinaries := ["gcut", "cut"]
        canonicalExpansion := "| gcut"
        portableExpansion := "| cut" }
  | .L =>
      { letter := .L
        kind := .globalPipe
        tool := .less
        canonicalBinary := "less"
        portableBinaries := ["less"]
        canonicalExpansion := "| less -FRX"
        portableExpansion := "| less -FRX" }
  | .M =>
      { letter := .M
        kind := .globalPipe
        tool := .mlr
        canonicalBinary := "mlr"
        portableBinaries := ["mlr"]
        canonicalExpansion := "| mlr"
        portableExpansion := "| mlr" }
  | .N =>
      { letter := .N
        kind := .globalPipe
        tool := .gnl
        canonicalBinary := "gnl"
        portableBinaries := ["gnl", "nl"]
        canonicalExpansion := "| gnl -ba"
        portableExpansion := "| nl -ba" }
  | .O =>
      { letter := .O
        kind := .command
        tool := .clippaste
        canonicalBinary := "clippaste"
        portableBinaries := ["clippaste", "pbpaste", "wl-paste", "xclip", "xsel"]
        canonicalExpansion := "clippaste"
        portableExpansion := "clippaste" }
  | .P =>
      { letter := .P
        kind := .globalPipe
        tool := .parallel
        canonicalBinary := "parallel"
        portableBinaries := ["parallel"]
        canonicalExpansion := "| parallel"
        portableExpansion := "| parallel" }
  | .Q =>
      { letter := .Q
        kind := .command
        tool := .chronic
        canonicalBinary := "chronic"
        portableBinaries := ["chronic"]
        canonicalExpansion := "chronic"
        portableExpansion := "chronic" }
  | .R =>
      { letter := .R
        kind := .command
        tool := .rg
        canonicalBinary := "rg"
        portableBinaries := ["rg"]
        canonicalExpansion := "rg"
        portableExpansion := "rg" }
  | .S =>
      { letter := .S
        kind := .globalPipe
        tool := .gsort
        canonicalBinary := "gsort"
        portableBinaries := ["gsort", "sort"]
        canonicalExpansion := "| gsort"
        portableExpansion := "| sort" }
  | .T =>
      { letter := .T
        kind := .globalPipe
        tool := .gtail
        canonicalBinary := "gtail"
        portableBinaries := ["gtail", "tail"]
        canonicalExpansion := "| gtail"
        portableExpansion := "| tail" }
  | .U =>
      { letter := .U
        kind := .globalPipe
        tool := .guniq
        canonicalBinary := "guniq"
        portableBinaries := ["guniq", "uniq"]
        canonicalExpansion := "| guniq"
        portableExpansion := "| uniq" }
  | .V =>
      { letter := .V
        kind := .globalPipe
        tool := .vipe
        canonicalBinary := "vipe"
        portableBinaries := ["vipe"]
        canonicalExpansion := "| vipe"
        portableExpansion := "| vipe" }
  | .W =>
      { letter := .W
        kind := .globalPipe
        tool := .gwc
        canonicalBinary := "gwc"
        portableBinaries := ["gwc", "wc"]
        canonicalExpansion := "| gwc -l"
        portableExpansion := "| wc -l" }
  | .X =>
      { letter := .X
        kind := .globalPipe
        tool := .xargs
        canonicalBinary := "xargs"
        portableBinaries := ["xargs"]
        canonicalExpansion := "| xargs"
        portableExpansion := "| xargs" }
  | .Y =>
      { letter := .Y
        kind := .globalPipe
        tool := .yq
        canonicalBinary := "yq"
        portableBinaries := ["yq"]
        canonicalExpansion := "| yq"
        portableExpansion := "| yq" }
  | .Z =>
      { letter := .Z
        kind := .command
        tool := .zoxide
        canonicalBinary := "zoxide"
        portableBinaries := ["zoxide"]
        canonicalExpansion := "zi"
        portableExpansion := "zi" }

/-- Canonical tool projection from `UpperLetter` to `CanonicalTool`. -/
def toolOf (l : UpperLetter) : CanonicalTool :=
  (specOf l).tool

/-- Complete 26-entry alias specification registry ordered `A` through `Z`. -/
def registry : List AliasEntry :=
  allLetters.map specOf

/-- The 7 command-position starter entries (`aliases` table). -/
def commandEntries : List AliasEntry :=
  registry.filter (fun e => e.kind == .command)

/-- The 19 global pipe filter/sink entries (`galiases` table). -/
def globalPipeEntries : List AliasEntry :=
  registry.filter (fun e => e.kind == .globalPipe)

/-- Universal Zsh, POSIX, and Oh My Zsh reserved identifiers that must never be shadowed:
    - All 26 lowercase ASCII letters `"a"`..`"z"` (including Zsh builtin `"r"` and POSIX `"w"`)
    - Short Zsh builtins and reserved words (`"bg"`, `"cd"`, `"do"`, `"fc"`, `"fg"`, `"fi"`, `"if"`)
    - Oh My Zsh core aliases (`"md"`, `"rd"`, `"ll"`, `"la"`, `"lsa"`) -/
def reservedIdentifiers : List String :=
  [ "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m"
  , "n", "o", "p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z"
  , "bg", "cd", "do", "fc", "fg", "fi", "if"
  , "md", "rd", "ll", "la", "lsa" ]

/-- Structural predicate: a global pipe expansion begins with `"| "` followed by a non-space command token. -/
def isGlobalPipeExpansion (s : String) : Prop :=
  match s.toList with
  | '|' :: ' ' :: c :: _ => c ≠ ' '
  | _ => False

/-- Structural predicate: a command-position expansion is non-empty and has no leading pipe or space. -/
def isCommandExpansion (s : String) : Prop :=
  match s.toList with
  | c :: _ => c ≠ '|' ∧ c ≠ ' '
  | [] => False

/-- Structural predicate: an identifier is a single ASCII uppercase letter `'A'`..`'Z'`. -/
def isSingleUpperAscii (s : String) : Prop :=
  match s.toList with
  | [c] => 'A' ≤ c ∧ c ≤ 'Z'
  | _ => False

/-- Invariant 1 (Injectivity): Distinct uppercase letters map to distinct canonical tools. -/
def ToolMapInjective : Prop :=
  ∀ l1 l2 : UpperLetter, toolOf l1 = toolOf l2 → l1 = l2

/-- Invariant 2 (Surjectivity): Every canonical tool is realized by at least one uppercase letter. -/
def ToolMapSurjective : Prop :=
  ∀ t : CanonicalTool, ∃ l : UpperLetter, toolOf l = t

/-- Invariant 3 (Bijectivity): `toolOf` is a 1-to-1 correspondence between `UpperLetter` and `CanonicalTool`. -/
def ToolMapBijective : Prop :=
  ToolMapInjective ∧ ToolMapSurjective

/-- Invariant 4 (Registry Uniqueness): Letters, rendered names, canonical tools, canonical expansions,
    and portable expansions are pairwise distinct across `registry`, and every entry matches `specOf`. -/
def RegistryPairwiseDistinct : Prop :=
  (registry.map (fun e => e.letter)).Pairwise (· ≠ ·) ∧
  (registry.map (fun e => e.letter.toString)).Pairwise (· ≠ ·) ∧
  (registry.map (fun e => e.tool)).Pairwise (· ≠ ·) ∧
  (registry.map (fun e => e.canonicalExpansion)).Pairwise (· ≠ ·) ∧
  (registry.map (fun e => e.portableExpansion)).Pairwise (· ≠ ·) ∧
  (∀ e ∈ registry, e = specOf e.letter)

/-- Invariant 5 (Mutual-Exclusion Partition): `commandEntries` (7 `aliases`) and `globalPipeEntries`
    (19 `galiases`) form a mutually exclusive, collectively exhaustive `7 + 19 = 26` partition
    of `UpperLetter` aligned with each entry's declared `AliasKind`. -/
def PartitionDisjointAndComplete : Prop :=
  commandEntries.length = 7 ∧
  globalPipeEntries.length = 19 ∧
  commandEntries.length + globalPipeEntries.length = registry.length ∧
  (∀ l : UpperLetter,
    ¬ (l ∈ commandEntries.map (·.letter) ∧ l ∈ globalPipeEntries.map (·.letter))) ∧
  (∀ l : UpperLetter,
    (l ∈ commandEntries.map (·.letter) ∧ (specOf l).kind = .command) ∨
    (l ∈ globalPipeEntries.map (·.letter) ∧ (specOf l).kind = .globalPipe))

/-- Invariant 6 (Expansion & Fallback Soundness): Every `globalPipe` entry expands to `"| <cmd>..."`,
    every `command` entry expands to a non-empty non-pipe command, and every entry's
    `canonicalBinary` is non-empty and heads its `portableBinaries` fallback chain. -/
def GlobalPipeSyntaxSound : Prop :=
  ∀ e ∈ registry,
    e.canonicalBinary ≠ "" ∧
    e.portableBinaries.head? = some e.canonicalBinary ∧
    match e.kind with
    | .globalPipe =>
        isGlobalPipeExpansion e.canonicalExpansion ∧
        isGlobalPipeExpansion e.portableExpansion
    | .command =>
        isCommandExpansion e.canonicalExpansion ∧
        isCommandExpansion e.portableExpansion

/-- Invariant 7 (Collision Safety): Every registered alias name is a single uppercase ASCII letter
    disjoint from all universal Zsh, POSIX, and Oh My Zsh identifiers in `reservedIdentifiers`. -/
def DisjointFromReserved : Prop :=
  ∀ e ∈ registry,
    isSingleUpperAscii e.letter.toString ∧
    e.letter.toString ∉ reservedIdentifiers

/-- Basic Phase-1 sanity theorem: the specification registry covers all 26 uppercase letters. -/
theorem registry_length_eq_26 : registry.length = 26 := rfl

end UnixAliases
