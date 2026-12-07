#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Phase Gate Validator for Formal Specs & Proofs — Stateless (zero `cd`)
# - Mode "rfc": Non-blocking on `sorry`/`admit` placeholders (reports obligations),
#   but STILL hard-blocks `axiom`, `sorryAx`, `unsafe`, `partial`, `implemented_by`,
#   `extern`, `csimp`, `opaque`, `#exit`, `#eval`, `#compile`, `run_cmd`,
#   `initialize`, `builtin_initialize`, `elab`, `elab_rules`, `macro`, `macro_rules`,
#   `skipKernelTC`, `byAsSorry`, `admitGoal`, `trustCompiler`, and F* `assume`/
#   `magic`/`admitP`/`unsafe_coerce`/`--admit_smt_queries`.
# - Mode "strict" (default): Hard-blocks (exit 1) on ALL of the above PLUS `sorry`
#   and `admit` across `specs/` and `proofs/`.
# - Full Lean 4 & F* single-pass lexer handling nested block comments, line comments,
#   normal/raw strings, `<ident>!"..."` `{...}` interpolated strings, char literals,
#   guillemet identifiers (`«sorry»`), prefix `!`/`?` operators, F* `(*)` operators,
#   and Unicode NFKC/homoglyph checks.
# - Rejects ALL symlinks inside `specs/` or `proofs/`, fails if either directory has
#   zero `.lean`/`.fst` files, and runs `lake build` / `lean` kernel verification.
set -euo pipefail

if [ "$#" -gt 1 ]; then
  echo "[check-proof-axioms] ERROR: Too many arguments. Usage: $0 [strict|rfc]" >&2
  exit 1
fi

MODE="${1:-strict}"
if [ "$MODE" != "strict" ] && [ "$MODE" != "rfc" ]; then
  echo "[check-proof-axioms] ERROR: Invalid mode '$MODE' (expected 'strict' or 'rfc')." >&2
  exit 1
fi

python3 - "${BASH_SOURCE[0]}" "$MODE" <<'PY'
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unicodedata

script_path = sys.argv[1]
mode = sys.argv[2]

project_root = os.path.realpath(
    os.path.join(os.path.dirname(os.path.realpath(script_path)), "..", "..")
)

BIDI_AND_ZW_CHARS = {
    "\u200b",
    "\u200c",
    "\u200d",
    "\u200e",
    "\u200f",
    "\u202a",
    "\u202b",
    "\u202c",
    "\u202d",
    "\u202e",
    "\u2060",
    "\u2066",
    "\u2067",
    "\u2068",
    "\u2069",
    "\u061c",
    "\ufeff",
}

FORBIDDEN_LEAN_DIRECTIVES = {"#exit", "#eval", "#compile"}
ALWAYS_FORBIDDEN_LEAN = {
    "axiom",
    "sorryAx",
    "unsafe",
    "partial",
    "implemented_by",
    "extern",
    "csimp",
    "opaque",
    "run_cmd",
    "initialize",
    "builtin_initialize",
    "elab",
    "elab_rules",
    "macro",
    "macro_rules",
    "skipKernelTC",
    "byAsSorry",
    "admitGoal",
    "trustCompiler",
}
ALWAYS_FORBIDDEN_FSTAR = {
    "axiom",
    "assume",
    "unsafe",
    "implemented_by",
    "extern",
    "magic",
    "admitP",
    "unsafe_coerce",
}
PLACEHOLDER_TOKENS = {"sorry", "admit"}


def fail(msg: str) -> None:
    sys.stderr.write(f"[check-proof-axioms] FAIL: {msg}\n")
    sys.exit(1)


def clean_git_env(base_env: dict | None = None) -> dict:
    env = dict(base_env if base_env is not None else os.environ)
    for k in list(env.keys()):
        if k.startswith("GIT_"):
            del env[k]
    return env


def collect_formal_files(subdir: str) -> list[str]:
    root_dir = os.path.join(project_root, subdir)
    if not os.path.exists(root_dir) or not os.path.isdir(root_dir):
        fail(f"Required directory '{subdir}/' does not exist in {project_root}.")
    if os.path.islink(root_dir):
        fail(f"Directory '{subdir}/' must not be a symbolic link.")
    real_sub = os.path.realpath(root_dir)
    if not real_sub.startswith(project_root + "/"):
        fail(f"Directory '{subdir}/' resolves outside project root ({real_sub}).")

    found: list[str] = []
    for dirpath, dirnames, filenames in os.walk(root_dir, followlinks=False):
        dirnames.sort()
        filenames.sort()
        for d in dirnames:
            dp = os.path.join(dirpath, d)
            if os.path.islink(dp):
                fail(f"Symbolic link directory '{os.path.relpath(dp, project_root)}' is prohibited inside '{subdir}/'.")
        for fn in filenames:
            fp = os.path.join(dirpath, fn)
            rel = os.path.relpath(fp, project_root)
            if os.path.islink(fp):
                fail(f"Symbolic link '{rel}' is prohibited inside '{subdir}/'.")
            if fn.endswith((".lean", ".fst", ".fsti")):
                if not os.path.isfile(fp):
                    fail(f"Formal file '{rel}' is not a regular file.")
                found.append(fp)
    return sorted(found)


def is_ident_start(c: str) -> bool:
    return c.isalpha() or c == "_"


def is_lean_ident_rest(c: str) -> bool:
    return c.isalnum() or c in ("_", "'", "!", "?")


def is_fstar_ident_rest(c: str) -> bool:
    return c.isalnum() or c in ("_", "'")


def check_identifier_homoglyphs(rel: str, line: int, tok: str) -> None:
    if unicodedata.normalize("NFKC", tok) != tok:
        fail(f"{rel}:{line}: Identifier '{tok}' contains compatibility/homoglyph characters (NFKC mismatch).")
    if tok.isascii():
        return
    has_latin = False
    has_greek = False
    for ch in tok:
        if ch.isascii() and ch.isalpha():
            has_latin = True
            continue
        if ch.isascii():
            continue
        uname = unicodedata.name(ch, "")
        if "LATIN" in uname:
            has_latin = True
        elif "GREEK" in uname:
            has_greek = True
        elif any(
            bad_scr in uname
            for bad_scr in ("CYRILLIC", "ARMENIAN", "CHEROKEE", "HEBREW", "ARABIC", "HALFWIDTH", "FULLWIDTH")
        ):
            fail(f"{rel}:{line}: Identifier '{tok}' contains confusable Unicode script character U+{ord(ch):04X} ({uname}).")
    if has_latin and has_greek:
        fail(f"{rel}:{line}: Identifier '{tok}' mixes Latin and Greek scripts (confusable homoglyph rejected).")


def lex_lean_region(
    rel: str,
    text: str,
    start_idx: int,
    start_line: int,
    tokens: list[tuple[int, str]],
    stop_on_rbrace: bool = False,
) -> tuple[int, int]:
    """
    Lex Lean 4 source starting at `start_idx`. When `stop_on_rbrace=True`, stops
    when an unmatched `}` closes an interpolated string hole `{...}`.
    """
    i = start_idx
    n = len(text)
    line = start_line
    brace_depth = 1 if stop_on_rbrace else 0

    while i < n:
        c = text[i]

        if c == "\n":
            line += 1
            i += 1
            continue

        if c in (" ", "\t", "\r", "\f", "\v"):
            i += 1
            continue

        # 1. Nested block comment `/- ... -/`
        if c == "/" and i + 1 < n and text[i + 1] == "-":
            c_line = line
            depth = 1
            i += 2
            while i < n and depth > 0:
                if text[i] == "\n":
                    line += 1
                    i += 1
                elif text[i] == "/" and i + 1 < n and text[i + 1] == "-":
                    depth += 1
                    i += 2
                elif text[i] == "-" and i + 1 < n and text[i + 1] == "/":
                    depth -= 1
                    i += 2
                else:
                    i += 1
            if depth != 0:
                fail(f"{rel}:{c_line}: Unclosed Lean block comment '/-'.")
            continue

        # 2. Line comment `-- ...`
        if c == "-" and i + 1 < n and text[i + 1] == "-":
            i += 2
            while i < n and text[i] != "\n":
                i += 1
            continue

        # 3. Brace tracking inside `{...}` interpolation holes
        if stop_on_rbrace:
            if c == "{":
                brace_depth += 1
                i += 1
                continue
            if c == "}":
                brace_depth -= 1
                i += 1
                if brace_depth == 0:
                    return i, line
                continue

        # 4. Raw string literal `r#"..."#` (when `r` is not preceded by an identifier rest char)
        if c == "r" and (i == 0 or not is_lean_ident_rest(text[i - 1])):
            j = i + 1
            while j < n and text[j] == "#":
                j += 1
            hashes = j - (i + 1)
            if hashes >= 1 and j < n and text[j] == '"':
                s_line = line
                closing = '"' + ("#" * hashes)
                k = text.find(closing, j + 1)
                if k == -1:
                    fail(f"{rel}:{s_line}: Unclosed Lean raw string literal.")
                line += text[j + 1 : k].count("\n")
                i = k + len(closing)
                continue

        # 5. Normal string literal `"..."`
        if c == '"':
            s_line = line
            i += 1
            closed = False
            while i < n:
                sc = text[i]
                if sc == "\n":
                    line += 1
                    i += 1
                elif sc == "\\" and i + 1 < n:
                    if text[i + 1] == "\n":
                        line += 1
                    i += 2
                elif sc == '"':
                    closed = True
                    i += 1
                    break
                else:
                    i += 1
            if not closed:
                fail(f"{rel}:{s_line}: Unclosed string literal.")
            continue

        # 6. Character literal `'c'` or `'\x'`
        if c == "'" and (i == 0 or (not is_lean_ident_rest(text[i - 1]) and text[i - 1] != "»")):
            m_char = re.match(r"^'(?:\\(?:x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4}|.)|[^'\\\n])'", text[i:])
            if m_char:
                i += len(m_char.group(0))
                continue

        # 7. Guillemet escaped identifier `«...»`
        if c == "«":
            g_line = line
            end_g = text.find("»", i + 1)
            if end_g == -1:
                fail(f"{rel}:{g_line}: Unclosed guillemet identifier '«'.")
            inner = text[i + 1 : end_g]
            line += inner.count("\n")
            for part in inner.split("."):
                if part:
                    check_identifier_homoglyphs(rel, g_line, part)
                    tokens.append((g_line, part))
            i = end_g + 1
            continue

        # 8. Hash command directives (`#exit`, `#eval`, `#compile`, etc.)
        if c == "#":
            j = i + 1
            while j < n and (text[j].isalpha() or text[j] in ("_", "-")):
                j += 1
            if j > i + 1:
                tokens.append((line, text[i:j]))
                i = j
                continue
            i += 1
            continue

        # 9. Standard identifier (and `<ident>!"..."` interpolated string prefix!)
        if is_ident_start(c):
            j = i + 1
            while j < n and is_lean_ident_rest(text[j]):
                j += 1
            ident_tok = text[i:j]
            check_identifier_homoglyphs(rel, line, ident_tok)
            tokens.append((line, ident_tok))

            # Check for Lean 4 interpolated string `<ident>!"..."` (e.g. `s!"..."`, `m!"..."`, `f!"..."`)
            if ident_tok.endswith("!") and j < n and text[j] == '"':
                interp_start_line = line
                k = j + 1
                closed_interp = False
                while k < n:
                    ic = text[k]
                    if ic == "\n":
                        line += 1
                        k += 1
                    elif ic == "\\" and k + 1 < n:
                        if text[k + 1] == "\n":
                            line += 1
                        k += 2
                    elif ic == '"':
                        closed_interp = True
                        k += 1
                        break
                    elif ic == "{":
                        k, line = lex_lean_region(rel, text, k + 1, line, tokens, stop_on_rbrace=True)
                    else:
                        k += 1
                if not closed_interp:
                    fail(f"{rel}:{interp_start_line}: Unclosed Lean interpolated string literal '{ident_tok}\"...'.")
                i = k
                continue

            i = j
            continue

        i += 1

    if stop_on_rbrace and brace_depth != 0:
        fail(f"{rel}:{start_line}: Unclosed '{{' inside Lean interpolated string literal.")
    return i, line


def lex_lean_tokens(filepath: str, text: str) -> list[tuple[int, str]]:
    rel = os.path.relpath(filepath, project_root)
    tokens: list[tuple[int, str]] = []
    lex_lean_region(rel, text, 0, 1, tokens, stop_on_rbrace=False)
    return tokens


def lex_fstar_tokens(filepath: str, text: str) -> list[tuple[int, str]]:
    """
    Single-pass F* lexer:
    - Strips `//` line comments and nested `(* ... *)` block comments while treating
      `(*)` unconditionally as an operator (preventing `(f (*))` comment desync).
    - Inspects `#set-options`/`#push-options`/`#reset-options` pragma strings for
      `admit_smt_queries`, `admit_except`, and `--lax` before stripping normal strings.
    """
    rel = os.path.relpath(filepath, project_root)
    tokens: list[tuple[int, str]] = []
    i = 0
    n = len(text)
    line = 1
    in_pragma_options = False

    while i < n:
        c = text[i]
        if c == "\n":
            line += 1
            in_pragma_options = False
            i += 1
            continue
        if c in (" ", "\t", "\r", "\f", "\v"):
            i += 1
            continue

        # F* `(*)` operator vs `(* ... *)` block comment
        if c == "(" and i + 1 < n and text[i + 1] == "*":
            if i + 2 < n and text[i + 2] == ")":
                # Unconditionally treat `(*)` as the 3-char multiplication operator
                i += 3
                continue
            start_line = line
            depth = 1
            i += 2
            while i < n and depth > 0:
                if text[i] == "\n":
                    line += 1
                    i += 1
                elif text[i] == "(" and i + 1 < n and text[i + 1] == "*":
                    if i + 2 < n and text[i + 2] == ")":
                        i += 3
                    else:
                        depth += 1
                        i += 2
                elif text[i] == "*" and i + 1 < n and text[i + 1] == ")":
                    depth -= 1
                    i += 2
                else:
                    i += 1
            if depth != 0:
                fail(f"{rel}:{start_line}: Unclosed F* block comment '(*'.")
            continue

        if c == "/" and i + 1 < n and text[i + 1] == "/":
            i += 2
            while i < n and text[i] != "\n":
                i += 1
            continue

        # Character literal `'c'` or `'\x'` (prevents `'"'` from desynchronizing into string mode)
        if c == "'" and (i == 0 or not is_fstar_ident_rest(text[i - 1])):
            m_char = re.match(r"^'(?:\\(?:x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4}|[0-9]{1,3}|.)|[^'\\\n])'", text[i:])
            if m_char:
                i += len(m_char.group(0))
                continue

        if c == '"':
            start_line = line
            s_start = i + 1
            i += 1
            closed = False
            while i < n:
                if text[i] == "\n":
                    line += 1
                    i += 1
                elif text[i] == "\\" and i + 1 < n:
                    if text[i + 1] == "\n":
                        line += 1
                    i += 2
                elif text[i] == '"':
                    closed = True
                    s_body = text[s_start:i]
                    i += 1
                    if in_pragma_options:
                        s_low = s_body.lower()
                        for bad_opt in ("admit_smt_queries", "admit_except", "--lax"):
                            if bad_opt in s_low:
                                fail(f"{rel}:{start_line}: Soundness-bypassing F* option '{bad_opt}' in pragma.")
                    break
                else:
                    i += 1
            if not closed:
                fail(f"{rel}:{start_line}: Unclosed string literal.")
            continue

        if c == "#":
            j = i + 1
            while j < n and (text[j].isalpha() or text[j] in ("_", "-")):
                j += 1
            if j > i + 1:
                directive = text[i:j]
                tokens.append((line, directive))
                if directive in ("#set-options", "#push-options", "#reset-options"):
                    in_pragma_options = True
                i = j
                continue
            i += 1
            continue

        if is_ident_start(c):
            j = i + 1
            while j < n and is_fstar_ident_rest(text[j]):
                j += 1
            ident_tok = text[i:j]
            check_identifier_homoglyphs(rel, line, ident_tok)
            tokens.append((line, ident_tok))
            i = j
            continue

        i += 1

    return tokens


spec_files = collect_formal_files("specs")
proof_files = collect_formal_files("proofs")

if not spec_files:
    fail("Directory 'specs/' contains zero .lean/.fst formal specification files.")
if not proof_files:
    fail("Directory 'proofs/' contains zero .lean/.fst formal proof files.")

hard_violations: list[str] = []
placeholder_hits: list[str] = []
lean_tokens_by_file: dict[str, list[tuple[int, str]]] = {}

for fp in spec_files + proof_files:
    rel = os.path.relpath(fp, project_root)
    try:
        raw_bytes = open(fp, "rb").read()
    except Exception as exc:
        fail(f"Cannot read '{rel}': {exc}")
    if b"\x00" in raw_bytes:
        fail(f"Binary NUL byte found in '{rel}'.")
    try:
        text = raw_bytes.decode("utf-8", errors="strict")
    except UnicodeDecodeError as exc:
        fail(f"Invalid UTF-8 encoding in '{rel}': {exc}")

    for idx_ch, ch in enumerate(text):
        if ch in BIDI_AND_ZW_CHARS:
            ln = text[:idx_ch].count("\n") + 1
            fail(f"{rel}:{ln}: Forbidden Trojan-Source bidirectional/zero-width Unicode character U+{ord(ch):04X}.")

    is_lean = fp.endswith(".lean")
    toks = lex_lean_tokens(fp, text) if is_lean else lex_fstar_tokens(fp, text)
    if is_lean:
        lean_tokens_by_file[fp] = toks
    if not toks:
        fail(f"'{rel}' contains zero formal declarations/tokens (empty or comment-only file).")

    forbidden_set = ALWAYS_FORBIDDEN_LEAN if is_lean else ALWAYS_FORBIDDEN_FSTAR
    for ln, tok in toks:
        base_tok = tok.rstrip("!?")
        if (is_lean and tok in FORBIDDEN_LEAN_DIRECTIVES) or (not is_lean and tok == "#exit"):
            hard_violations.append(f"  {rel}:{ln}: unauthorized directive '{tok}'")
        elif tok in forbidden_set or base_tok in forbidden_set:
            hard_violations.append(f"  {rel}:{ln}: unauthorized '{tok}'")
        elif tok in PLACEHOLDER_TOKENS or base_tok in PLACEHOLDER_TOKENS:
            placeholder_hits.append(f"  {rel}:{ln}: unproven '{tok}'")

if hard_violations:
    sys.stderr.write(
        "[check-proof-axioms] FAIL: Soundness-breaking declarations/directives found:\n"
        + "\n".join(hard_violations)
        + "\n"
    )
    sys.exit(1)

if mode == "strict" and placeholder_hits:
    sys.stderr.write(
        "[check-proof-axioms] FAIL (Merge Gate): Unproven 'sorry' or 'admit' obligations remain:\n"
        + "\n".join(placeholder_hits)
        + "\n"
    )
    sys.exit(1)


def strip_lean_comments_and_strings_for_imports(text: str) -> str:
    """Return comment-free header text so `import A B` parsing ignores comments and captures multi-imports."""
    out: list[str] = []
    i = 0
    n = len(text)
    while i < n:
        if text[i] == "/" and i + 1 < n and text[i + 1] == "-":
            depth = 1
            i += 2
            while i < n and depth > 0:
                if text[i] == "\n":
                    out.append("\n")
                    i += 1
                elif text[i] == "/" and i + 1 < n and text[i + 1] == "-":
                    depth += 1
                    i += 2
                elif text[i] == "-" and i + 1 < n and text[i + 1] == "/":
                    depth -= 1
                    i += 2
                else:
                    i += 1
            out.append(" ")
            continue
        if text[i] == "-" and i + 1 < n and text[i + 1] == "-":
            while i < n and text[i] != "\n":
                i += 1
            continue
        out.append(text[i])
        i += 1
    return "".join(out)


def parse_lean_imports(fp: str, base_dir: str) -> tuple[str, list[str]]:
    rel_no_ext = os.path.relpath(fp, base_dir)[: -len(".lean")]
    mod_name = rel_no_ext.replace(os.sep, ".")
    imports: list[str] = []
    with open(fp, "r", encoding="utf-8") as f:
        cleaned = strip_lean_comments_and_strings_for_imports(f.read())
    for line in cleaned.splitlines():
        sline = line.strip()
        if not sline:
            continue
        m = re.match(r"^(?:public\s+|scoped\s+)?import\s+(.*)$", sline)
        if not m:
            if re.match(r"^(?:namespace|section|def|theorem|lemma|structure|inductive|class|abbrev|instance)\b", sline):
                break
            continue
        rest = m.group(1)
        for raw_mod in rest.split():
            clean_mod = raw_mod.replace("«", "").replace("»", "")
            if clean_mod in ("all", "runtime", "meta", "public"):
                continue
            if re.fullmatch(r"[A-Za-z0-9_.']+", clean_mod):
                imports.append(clean_mod)
    return mod_name, imports


def topo_sort_lean(files: list[str], base_dir: str) -> list[str]:
    mod_to_file: dict[str, str] = {}
    deps: dict[str, list[str]] = {}
    for fp in files:
        mod, imps = parse_lean_imports(fp, base_dir)
        mod_to_file[mod] = fp
        deps[mod] = imps

    visited: dict[str, int] = {}
    ordered: list[str] = []

    def dfs(m: str) -> None:
        state = visited.get(m, 0)
        if state == 2:
            return
        if state == 1:
            fail(f"Cyclic Lean import involving module '{m}'.")
        visited[m] = 1
        for imp in deps.get(m, []):
            if imp in mod_to_file:
                dfs(imp)
        visited[m] = 2
        ordered.append(mod_to_file[m])

    for m in sorted(mod_to_file.keys()):
        dfs(m)
    return ordered


# Read formal_system from declarative .agents/project.json (default "lean4")
formal_system = "lean4"
proj_cfg = os.path.join(project_root, ".agents", "project.json")
if os.path.isfile(proj_cfg) and not os.path.islink(proj_cfg):
    try:
        with open(proj_cfg, "r", encoding="utf-8") as pf:
            pdata = json.load(pf)
        if isinstance(pdata, dict) and isinstance(pdata.get("formal_system"), str):
            formal_system = pdata["formal_system"]
    except Exception as exc:
        fail(f"Malformed .agents/project.json: {exc}")


def resolve_elan_or_path_bin(name: str) -> str | None:
    found_p = shutil.which(name)
    if found_p:
        return found_p
    elan_cand = os.path.join(os.path.expanduser("~"), ".elan", "bin", name)
    if os.path.isfile(elan_cand) and os.access(elan_cand, os.X_OK):
        return elan_cand
    return None


lake_bin = resolve_elan_or_path_bin("lake")
lean_bin = resolve_elan_or_path_bin("lean")
has_lakefile = os.path.isfile(os.path.join(project_root, "lakefile.lean")) or os.path.isfile(
    os.path.join(project_root, "lakefile.toml")
)

lean_spec_files = [f for f in spec_files if f.endswith(".lean")]
lean_proof_files = [f for f in proof_files if f.endswith(".lean")]

if lake_bin and has_lakefile:
    print("[check-proof-axioms] Running `lake build` kernel verification...")
    try:
        proc = subprocess.run(
            [lake_bin, "-d", project_root, "build"],
            capture_output=True,
            text=True,
            env=clean_git_env(),
            timeout=60,
        )
    except subprocess.TimeoutExpired:
        fail("`lake build` timed out after 60 seconds.")
    combined_out = (proc.stdout or "") + "\n" + (proc.stderr or "")
    if proc.returncode != 0:
        sys.stderr.write(combined_out)
        fail("`lake build` failed formal kernel verification.")
    if mode == "strict" and "declaration uses 'sorry'" in combined_out:
        sys.stderr.write(combined_out)
        fail("Lean kernel reported `declaration uses 'sorry'` during `lake build`.")
elif lean_bin and (lean_spec_files or lean_proof_files):
    print("[check-proof-axioms] Verifying Lean 4 modules with `lean` kernel...")
    with tempfile.TemporaryDirectory(prefix="forge-lean-check-") as tmp_olean:
        specs_out = os.path.join(tmp_olean, "specs")
        proofs_out = os.path.join(tmp_olean, "proofs")
        os.makedirs(specs_out, exist_ok=True)
        os.makedirs(proofs_out, exist_ok=True)

        specs_root = os.path.join(project_root, "specs")
        proofs_root = os.path.join(project_root, "proofs")

        env_specs = clean_git_env()
        existing_lp = env_specs.get("LEAN_PATH", "")
        env_specs["LEAN_PATH"] = f"{specs_out}:{existing_lp}" if existing_lp else specs_out

        for sfile in topo_sort_lean(lean_spec_files, specs_root):
            rel_s = os.path.relpath(sfile, specs_root)[: -len(".lean")]
            out_olean = os.path.join(specs_out, rel_s + ".olean")
            os.makedirs(os.path.dirname(out_olean), exist_ok=True)
            try:
                proc = subprocess.run(
                    [lean_bin, f"-R{specs_root}", "-o", out_olean, sfile],
                    capture_output=True,
                    text=True,
                    env=env_specs,
                    timeout=60,
                )
            except subprocess.TimeoutExpired:
                fail(f"Lean kernel check timed out on '{os.path.relpath(sfile, project_root)}'.")
            comb = (proc.stdout or "") + "\n" + (proc.stderr or "")
            if proc.returncode != 0:
                sys.stderr.write(comb)
                fail(f"Lean kernel rejected specification '{os.path.relpath(sfile, project_root)}'.")
            if mode == "strict" and "declaration uses 'sorry'" in comb:
                sys.stderr.write(comb)
                fail(f"Lean kernel detected 'sorry' axiom in '{os.path.relpath(sfile, project_root)}'.")

        env_proofs = clean_git_env()
        lp_parts = [specs_out, proofs_out]
        if existing_lp:
            lp_parts.append(existing_lp)
        env_proofs["LEAN_PATH"] = ":".join(lp_parts)

        for pfile in topo_sort_lean(lean_proof_files, proofs_root):
            rel_p = os.path.relpath(pfile, proofs_root)[: -len(".lean")]
            out_olean = os.path.join(proofs_out, rel_p + ".olean")
            os.makedirs(os.path.dirname(out_olean), exist_ok=True)
            try:
                proc = subprocess.run(
                    [lean_bin, f"-R{proofs_root}", "-o", out_olean, pfile],
                    capture_output=True,
                    text=True,
                    env=env_proofs,
                    timeout=60,
                )
            except subprocess.TimeoutExpired:
                fail(f"Lean kernel check timed out on '{os.path.relpath(pfile, project_root)}'.")
            comb = (proc.stdout or "") + "\n" + (proc.stderr or "")
            if proc.returncode != 0:
                sys.stderr.write(comb)
                fail(f"Lean kernel rejected proof '{os.path.relpath(pfile, project_root)}'.")
            if mode == "strict" and "declaration uses 'sorry'" in comb:
                sys.stderr.write(comb)
                fail(f"Lean kernel detected 'sorry' axiom in '{os.path.relpath(pfile, project_root)}'.")
elif formal_system == "lean4" and (lean_spec_files or lean_proof_files):
    fail("Lean 4 toolchain ('lean'/'lake') not found; refusing to silently skip kernel verification.")

if mode == "rfc":
    print("[check-proof-axioms] RFC Phase Gate (non-blocking on sorry/admit placeholders):")
    if placeholder_hits:
        print("[check-proof-axioms] WARN: Open proof obligations remaining for Phase 2:")
        for hit in placeholder_hits:
            print(hit)
    else:
        print("[check-proof-axioms] OK: Zero open sorry obligations.")
    sys.exit(0)

print(
    "[check-proof-axioms] OK (Strict Merge Gate): Zero sorry/admit/axiom/unsafe obligations in specs/ and proofs/."
)
PY
