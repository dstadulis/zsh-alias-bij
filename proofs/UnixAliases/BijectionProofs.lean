-- SPDX-License-Identifier: MIT
/-
  Untrusted Proof Module (~99% Prover Work):
  Machine-checked Lean 4.36.0 discharge of all 7 formal invariants specified in
  `specs/UnixAliases/Bijection.lean` with zero `sorry`, zero `admit`, and zero
  soundness-bypassing axioms.
-/
import UnixAliases.Bijection

namespace UnixAliases.Proofs

open UnixAliases

/-- Explicit two-sided inverse mapping each `CanonicalTool` back to its unique `UpperLetter`. -/
def letterOf : CanonicalTool → UpperLetter
  | .awk       => .A
  | .bat       => .B
  | .clipcopy  => .C
  | .fd        => .D
  | .sed       => .E
  | .fzf       => .F
  | .pcre2grep => .G
  | .ghead     => .H
  | .ifne      => .I
  | .jq        => .J
  | .gcut      => .K
  | .less      => .L
  | .mlr       => .M
  | .gnl       => .N
  | .clippaste => .O
  | .parallel  => .P
  | .chronic   => .Q
  | .rg        => .R
  | .gsort     => .S
  | .gtail     => .T
  | .guniq     => .U
  | .vipe      => .V
  | .gwc       => .W
  | .xargs     => .X
  | .yq        => .Y
  | .zoxide    => .Z

/-- Left inverse witness: `letterOf` recovers every `UpperLetter` from `toolOf`. -/
theorem letterOf_toolOf (l : UpperLetter) : letterOf (toolOf l) = l := by
  cases l <;> rfl

/-- Right inverse witness: `toolOf` recovers every `CanonicalTool` from `letterOf`. -/
theorem toolOf_letterOf (t : CanonicalTool) : toolOf (letterOf t) = t := by
  cases t <;> rfl

/-- Invariant 1 (Injectivity): Distinct uppercase letters map to distinct canonical tools. -/
theorem tool_map_injective : UnixAliases.ToolMapInjective := by
  intro l1 l2 h
  calc
    l1 = letterOf (toolOf l1) := (letterOf_toolOf l1).symm
    _  = letterOf (toolOf l2) := congrArg letterOf h
    _  = l2                   := letterOf_toolOf l2

/-- Invariant 2 (Surjectivity): Every canonical tool is realized by an uppercase letter. -/
theorem tool_map_surjective : UnixAliases.ToolMapSurjective :=
  fun t => ⟨letterOf t, toolOf_letterOf t⟩

/-- Invariant 3 (Bijectivity): `toolOf` is a 1-to-1 correspondence between `UpperLetter` and `CanonicalTool`. -/
theorem tool_map_bijective : UnixAliases.ToolMapBijective :=
  ⟨tool_map_injective, tool_map_surjective⟩

/-- Every `specOf l` preserves its own `letter` field. -/
private theorem specOf_letter (l : UpperLetter) : (specOf l).letter = l := by
  cases l <;> rfl

/-- Left inverse for `UpperLetter.toString`, proving injectivity in O(26) checks. -/
private def letterOfString : String → Option UpperLetter
  | "A" => some .A | "B" => some .B | "C" => some .C | "D" => some .D
  | "E" => some .E | "F" => some .F | "G" => some .G | "H" => some .H
  | "I" => some .I | "J" => some .J | "K" => some .K | "L" => some .L
  | "M" => some .M | "N" => some .N | "O" => some .O | "P" => some .P
  | "Q" => some .Q | "R" => some .R | "S" => some .S | "T" => some .T
  | "U" => some .U | "V" => some .V | "W" => some .W | "X" => some .X
  | "Y" => some .Y | "Z" => some .Z
  | _   => none

private theorem letterOfString_toString (l : UpperLetter) :
    letterOfString l.toString = some l := by
  cases l <;> rfl

private theorem toString_injective (l1 l2 : UpperLetter) (h : l1.toString = l2.toString) :
    l1 = l2 := by
  have hs : some l1 = some l2 := by
    calc
      some l1 = letterOfString l1.toString := (letterOfString_toString l1).symm
      _       = letterOfString l2.toString := congrArg letterOfString h
      _       = some l2                    := letterOfString_toString l2
  exact Option.some.inj hs

/-- Left inverse for canonical expansion strings, proving injectivity in O(26) checks. -/
private def letterOfCanonicalExpansion : String → Option UpperLetter
  | "| awk"                    => some .A
  | "bat"                      => some .B
  | "| clipcopy"               => some .C
  | "fd"                       => some .D
  | "| sed -E"                 => some .E
  | "fzf"                      => some .F
  | "| pcre2grep --color=auto" => some .G
  | "| ghead"                  => some .H
  | "| ifne"                   => some .I
  | "| jq"                     => some .J
  | "| gcut"                   => some .K
  | "| less -FRX"              => some .L
  | "| mlr"                    => some .M
  | "| gnl -ba"                => some .N
  | "clippaste"                => some .O
  | "| parallel"               => some .P
  | "chronic"                  => some .Q
  | "rg"                       => some .R
  | "| gsort"                  => some .S
  | "| gtail"                  => some .T
  | "| guniq"                  => some .U
  | "| vipe"                   => some .V
  | "| gwc -l"                 => some .W
  | "| xargs"                  => some .X
  | "| yq"                     => some .Y
  | "zi"                       => some .Z
  | _                          => none

private theorem letterOfCanonicalExpansion_specOf (l : UpperLetter) :
    letterOfCanonicalExpansion (specOf l).canonicalExpansion = some l := by
  cases l <;> rfl

private theorem canonicalExpansion_injective (l1 l2 : UpperLetter)
    (h : (specOf l1).canonicalExpansion = (specOf l2).canonicalExpansion) : l1 = l2 := by
  have hs : some l1 = some l2 := by
    calc
      some l1 = letterOfCanonicalExpansion (specOf l1).canonicalExpansion :=
        (letterOfCanonicalExpansion_specOf l1).symm
      _       = letterOfCanonicalExpansion (specOf l2).canonicalExpansion :=
        congrArg letterOfCanonicalExpansion h
      _       = some l2 :=
        letterOfCanonicalExpansion_specOf l2
  exact Option.some.inj hs

/-- Left inverse for portable expansion strings, proving injectivity in O(26) checks. -/
private def letterOfPortableExpansion : String → Option UpperLetter
  | "| awk"               => some .A
  | "bat"                 => some .B
  | "| clipcopy"          => some .C
  | "fd"                  => some .D
  | "| sed -E"            => some .E
  | "fzf"                 => some .F
  | "| grep --color=auto" => some .G
  | "| head"              => some .H
  | "| ifne"              => some .I
  | "| jq"                => some .J
  | "| cut"               => some .K
  | "| less -FRX"         => some .L
  | "| mlr"               => some .M
  | "| nl -ba"            => some .N
  | "clippaste"           => some .O
  | "| parallel"          => some .P
  | "chronic"             => some .Q
  | "rg"                  => some .R
  | "| sort"              => some .S
  | "| tail"              => some .T
  | "| uniq"              => some .U
  | "| vipe"              => some .V
  | "| wc -l"             => some .W
  | "| xargs"             => some .X
  | "| yq"                => some .Y
  | "zi"                  => some .Z
  | _                     => none

private theorem letterOfPortableExpansion_specOf (l : UpperLetter) :
    letterOfPortableExpansion (specOf l).portableExpansion = some l := by
  cases l <;> rfl

private theorem portableExpansion_injective (l1 l2 : UpperLetter)
    (h : (specOf l1).portableExpansion = (specOf l2).portableExpansion) : l1 = l2 := by
  have hs : some l1 = some l2 := by
    calc
      some l1 = letterOfPortableExpansion (specOf l1).portableExpansion :=
        (letterOfPortableExpansion_specOf l1).symm
      _       = letterOfPortableExpansion (specOf l2).portableExpansion :=
        congrArg letterOfPortableExpansion h
      _       = some l2 :=
        letterOfPortableExpansion_specOf l2
  exact Option.some.inj hs

/-- An injective function preserves `List.Pairwise (· ≠ ·)` across `List.map`. -/
private theorem pairwise_ne_map {α β : Type} {f : α → β} {xs : List α}
    (hinj : ∀ a b, f a = f b → a = b) (hp : xs.Pairwise (· ≠ ·)) :
    (xs.map f).Pairwise (· ≠ ·) := by
  rw [List.pairwise_map]
  exact hp.imp (fun hne heq => hne (hinj _ _ heq))

/-- All 26 uppercase letters in `allLetters` are pairwise distinct. -/
private theorem allLetters_pairwise_ne : allLetters.Pairwise (· ≠ ·) := by
  decide

/-- Invariant 4 (Registry Uniqueness): Letters, names, tools, canonical expansions, and
    portable expansions are pairwise distinct across `registry`, and every entry matches `specOf`. -/
theorem registry_pairwise_distinct : UnixAliases.RegistryPairwiseDistinct := by
  have h_reg_letter : registry.map (fun e => e.letter) = allLetters := rfl
  have h_reg_str : registry.map (fun e => e.letter.toString) = allLetters.map UpperLetter.toString := rfl
  have h_reg_tool : registry.map (fun e => e.tool) = allLetters.map toolOf := rfl
  have h_reg_canon :
      registry.map (fun e => e.canonicalExpansion) =
      allLetters.map (fun l => (specOf l).canonicalExpansion) := rfl
  have h_reg_port :
      registry.map (fun e => e.portableExpansion) =
      allLetters.map (fun l => (specOf l).portableExpansion) := rfl
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
  · rw [h_reg_letter]
    exact allLetters_pairwise_ne
  · rw [h_reg_str]
    exact pairwise_ne_map toString_injective allLetters_pairwise_ne
  · rw [h_reg_tool]
    exact pairwise_ne_map tool_map_injective allLetters_pairwise_ne
  · rw [h_reg_canon]
    exact pairwise_ne_map canonicalExpansion_injective allLetters_pairwise_ne
  · rw [h_reg_port]
    exact pairwise_ne_map portableExpansion_injective allLetters_pairwise_ne
  · intro e he
    rcases List.mem_map.mp he with ⟨l, _, rfl⟩
    rw [specOf_letter l]

/-- Invariant 5 (Mutual-Exclusion Partition): `commandEntries` (7 `aliases`) and
    `globalPipeEntries` (19 `galiases`) form a mutually exclusive, collectively exhaustive
    `7 + 19 = 26` partition of `UpperLetter` aligned with each entry's declared `AliasKind`. -/
theorem partition_disjoint_and_complete : UnixAliases.PartitionDisjointAndComplete := by
  refine ⟨rfl, rfl, rfl, ?_, ?_⟩
  · intro l
    cases l <;> decide
  · intro l
    cases l <;> decide

/-- Decidable instance for `isGlobalPipeExpansion` via `String.toList`. -/
private instance (s : String) : Decidable (isGlobalPipeExpansion s) := by
  unfold isGlobalPipeExpansion
  cases s.toList with
  | nil => exact isFalse id
  | cons c1 rest1 =>
      cases rest1 with
      | nil => exact isFalse (by intro h; simp at h)
      | cons c2 rest2 =>
          cases rest2 with
          | nil => exact isFalse (by intro h; simp at h)
          | cons c3 rest3 =>
              by_cases h1 : c1 = '|'
              · subst h1
                by_cases h2 : c2 = ' '
                · subst h2
                  exact inferInstanceAs (Decidable (c3 ≠ ' '))
                · exact isFalse (by intro h; simp [h2] at h)
              · exact isFalse (by intro h; simp [h1] at h)

/-- Decidable instance for `isCommandExpansion` via `String.toList`. -/
private instance (s : String) : Decidable (isCommandExpansion s) := by
  unfold isCommandExpansion
  cases s.toList with
  | nil => exact isFalse id
  | cons c rest =>
      exact inferInstanceAs (Decidable (c ≠ '|' ∧ c ≠ ' '))

/-- Decidable instance for `isSingleUpperAscii` via `String.toList`. -/
private instance (s : String) : Decidable (isSingleUpperAscii s) := by
  unfold isSingleUpperAscii
  cases s.toList with
  | nil => exact isFalse id
  | cons c rest =>
      cases rest with
      | nil => exact inferInstanceAs (Decidable ('A' ≤ c ∧ c ≤ 'Z'))
      | cons _ _ => exact isFalse id

/-- Invariant 6 (Expansion & Fallback Soundness): Every `globalPipe` entry expands to
    `"| <cmd>..."`, every `command` entry expands to a non-empty non-pipe command, and
    every entry's `canonicalBinary` is non-empty and heads its `portableBinaries` chain. -/
theorem global_pipe_syntax_sound : UnixAliases.GlobalPipeSyntaxSound := by
  intro e he
  rcases List.mem_map.mp he with ⟨l, _, rfl⟩
  cases l <;> refine ⟨by decide, rfl, by decide, by decide⟩

/-- Every `UpperLetter` renders to a single ASCII uppercase character `'A'..'Z'`. -/
private theorem letter_toString_isSingleUpperAscii (l : UpperLetter) :
    isSingleUpperAscii l.toString := by
  cases l <;> decide

/-- No universal Zsh, POSIX, or Oh My Zsh reserved identifier is a single uppercase ASCII letter. -/
private theorem reservedIdentifiers_not_singleUpperAscii :
    ∀ r ∈ reservedIdentifiers, ¬ isSingleUpperAscii r := by
  decide

/-- Invariant 7 (Collision Safety): Every registered alias name is a single uppercase ASCII
    letter disjoint from all identifiers in `reservedIdentifiers`. -/
theorem disjoint_from_reserved : UnixAliases.DisjointFromReserved := by
  intro e he
  rcases List.mem_map.mp he with ⟨l, _, rfl⟩
  rw [specOf_letter l]
  have hUpper : isSingleUpperAscii l.toString := letter_toString_isSingleUpperAscii l
  refine ⟨hUpper, ?_⟩
  intro hMem
  exact reservedIdentifiers_not_singleUpperAscii l.toString hMem hUpper

/-- Combined master theorem uniting all 7 formally verified specification invariants. -/
theorem all_invariants_hold :
    UnixAliases.ToolMapInjective ∧
    UnixAliases.ToolMapSurjective ∧
    UnixAliases.ToolMapBijective ∧
    UnixAliases.RegistryPairwiseDistinct ∧
    UnixAliases.PartitionDisjointAndComplete ∧
    UnixAliases.GlobalPipeSyntaxSound ∧
    UnixAliases.DisjointFromReserved :=
  ⟨ tool_map_injective
  , tool_map_surjective
  , tool_map_bijective
  , registry_pairwise_distinct
  , partition_disjoint_and_complete
  , global_pipe_syntax_sound
  , disjoint_from_reserved ⟩

end UnixAliases.Proofs
