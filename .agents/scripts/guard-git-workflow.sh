#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# PreToolUse Hook (run_command|run_workflow) — Stateless (zero `cd`), Fail-Closed:
# Enforces git & forge workflow security invariants:
# - Blocks `gh pr merge`, `gh alias`, `mergePullRequest`, `enablePullRequestAutoMerge`,
#   and `gh api` merge endpoints (including URL-encoded / `--input` file payloads).
# - Blocks destructive worktree/history commands (`git clean`, `git reset --hard`,
#   `git checkout --` / 2-arg file checkouts, `git restore` worktree wipes,
#   destructive `git stash`, `git push --force`/`-f`/`--force-with-lease`/`+refspec`,
#   `git push` to `main`/`master` including `--repo`, `git branch -f main`,
#   non-`--ff-only` `git merge`, mutating `git config` / `git remote`,
#   `git update-ref`, `git commit-tree`, and `git symbolic-ref`).
# - Blocks `GIT_*` env overrides, `--git-dir`/`--work-tree`, dangerous `-c` keys,
#   `--no-verify` (`-n` on commit), `--amend` on protected refs, and shell/script
#   smuggling (heredocs, brace groups, compound keywords, wrappers, ANSI-C `\u`,
#   parameter expansions, globs, `< script`, `source`, direct scripts, interpreters).
# - Enforces `<subsystem>: <lowercase summary>` (<=72 chars, no trailing period or
#   whitespace) PLUS a blank separator line and non-empty commit body across `-m`,
#   `--message`, combined flags (`-am`), and `-F`/`--file`.
set -uo pipefail

DECIDED_FILE="$(mktemp "${TMPDIR:-/tmp}/agy-git-guard.XXXXXX" 2>/dev/null || echo "")"
cleanup_and_fail_closed() {
  if [ -z "$DECIDED_FILE" ] || [ ! -s "$DECIDED_FILE" ]; then
    printf '{"decision":"deny","reason":"Git workflow guard failed closed due to unexpected error or malformed input."}\n'
  fi
  [ -n "$DECIDED_FILE" ] && rm -f "$DECIDED_FILE" 2>/dev/null || true
  exit 0
}
trap cleanup_and_fail_closed EXIT
exec 3<&0

python3 - "${BASH_SOURCE[0]}" "$DECIDED_FILE" <<'PY'
import json
import os
import re
import shlex
import stat
import subprocess
import sys
import urllib.parse

script_path = sys.argv[1]
decided_file = sys.argv[2]

SUBJECT_RE = re.compile(r"^[a-z0-9_/-]+: [a-z0-9].*$", re.ASCII)

FORBIDDEN_GIT_ENVS = {
    "GIT_DIR",
    "GIT_WORK_TREE",
    "GIT_INDEX_FILE",
    "GIT_OBJECT_DIRECTORY",
    "GIT_ALTERNATE_OBJECT_DIRECTORIES",
    "GIT_COMMON_DIR",
    "GIT_NAMESPACE",
    "GIT_CEILING_DIRECTORIES",
    "GIT_EXEC_PATH",
    "GIT_TEMPLATE_DIR",
    "GIT_EXTERNAL_DIFF",
    "GIT_SSH_COMMAND",
    "GIT_CONFIG_GLOBAL",
    "GIT_CONFIG_SYSTEM",
    "GIT_CONFIG_PARAMETERS",
    "GIT_CONFIG_COUNT",
    "GIT_REPLACE_REF_BASE",
}

FORBIDDEN_GIT_C_PREFIXES = (
    "core.worktree",
    "core.hookspath",
    "core.gitproxy",
    "core.fsmonitor",
    "core.sshcommand",
    "core.editor",
    "core.pager",
    "core.askpass",
    "sequence.editor",
    "alias.",
    "protocol.",
    "credential.",
    "remote.",
    "branch.",
    "push.",
    "filter.",
    "diff.external",
    "merge.",
    "include.",
    "includeif.",
    "gpg.",
    "receive.",
    "uploadpack.",
    "transfer.",
    "http.",
    "fsck.",
    "safe.",
)

SHELL_BINARIES = {"sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh", "fish"}
INTERPRETER_BINARIES = {
    "python",
    "python3",
    "perl",
    "ruby",
    "node",
    "nodejs",
    "deno",
    "bun",
    "lua",
    "php",
    "osascript",
    "tclsh",
    "Rscript",
    "julia",
}
SYSTEM_BIN_DIRS = {
    "/bin",
    "/usr/bin",
    "/sbin",
    "/usr/sbin",
    "/usr/local/bin",
    "/opt/homebrew/bin",
    "/private/var/select",
}
SHELL_KEYWORDS = {
    "!",
    "if",
    "then",
    "elif",
    "else",
    "fi",
    "while",
    "until",
    "do",
    "done",
    "case",
    "esac",
    "{",
    "}",
    "time",
    "coproc",
}
ENV_ASSIGN_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)=(.*)$", re.DOTALL)


def emit(obj: dict) -> None:
    out = json.dumps(obj, separators=(",", ":"))
    sys.stdout.write(out + "\n")
    sys.stdout.flush()
    if decided_file:
        with open(decided_file, "w", encoding="utf-8") as f:
            f.write("1")
    sys.exit(0)


def deny(reason: str) -> None:
    emit({"decision": "deny", "reason": reason})


def allow() -> None:
    emit({"decision": "allow"})


def clean_git_env() -> dict:
    env = dict(os.environ)
    for k in list(env.keys()):
        if k.startswith("GIT_"):
            del env[k]
    return env


def run_git(repo_dir: str, args: list[str]) -> tuple[int, str, str]:
    try:
        proc = subprocess.run(
            ["git", "-C", repo_dir, *args],
            capture_output=True,
            text=True,
            env=clean_git_env(),
            timeout=8,
        )
        return proc.returncode, proc.stdout, proc.stderr
    except Exception as exc:
        return 1, "", str(exc)


class LexError(Exception):
    pass


def decode_ansi_c(s: str) -> str:
    out: list[str] = []
    i = 0
    n = len(s)
    escapes = {
        "n": "\n",
        "r": "\r",
        "t": "\t",
        "\\": "\\",
        "'": "'",
        '"': '"',
        "a": "\a",
        "b": "\b",
        "e": "\x1b",
        "E": "\x1b",
        "f": "\f",
        "v": "\v",
    }
    while i < n:
        ch = s[i]
        if ch != "\\":
            out.append(ch)
            i += 1
            continue
        i += 1
        if i >= n:
            out.append("\\")
            break
        esc = s[i]
        if esc in escapes:
            out.append(escapes[esc])
            i += 1
        elif esc == "x" and i + 1 < n:
            j = i + 1
            while j < min(i + 3, n) and s[j] in "0123456789abcdefABCDEF":
                j += 1
            if j > i + 1:
                out.append(chr(int(s[i + 1 : j], 16)))
                i = j
            else:
                out.append("x")
                i += 1
        elif esc == "u" and i + 1 < n:
            j = i + 1
            while j < min(i + 5, n) and s[j] in "0123456789abcdefABCDEF":
                j += 1
            if j > i + 1:
                out.append(chr(int(s[i + 1 : j], 16)))
                i = j
            else:
                out.append("u")
                i += 1
        elif esc == "U" and i + 1 < n:
            j = i + 1
            while j < min(i + 9, n) and s[j] in "0123456789abcdefABCDEF":
                j += 1
            if j > i + 1:
                cp = int(s[i + 1 : j], 16)
                if cp > 0x10FFFF:
                    raise LexError("Invalid Unicode code point in $'...'")
                out.append(chr(cp))
                i = j
            else:
                out.append("U")
                i += 1
        elif esc in "01234567":
            j = i
            while j < min(i + 3, n) and s[j] in "01234567":
                j += 1
            out.append(chr(int(s[i:j], 8)))
            i = j
        elif esc == "c" and i + 1 < n:
            out.append(chr(ord(s[i + 1]) & 0x1F))
            i += 2
        else:
            out.append(esc)
            i += 1
    return "".join(out)


def extract_balanced(s: str, start: int, open_ch: str, close_ch: str) -> tuple[str, int]:
    depth = 1
    i = start + 1
    n = len(s)
    in_sq = False
    in_dq = False
    while i < n and depth > 0:
        c = s[i]
        if in_sq:
            if c == "'":
                in_sq = False
            i += 1
        elif in_dq:
            if c == "\\" and i + 1 < n:
                i += 2
            elif c == '"':
                in_dq = False
                i += 1
            else:
                i += 1
        else:
            if c == "\\" and i + 1 < n:
                i += 2
            elif c == "'":
                in_sq = True
                i += 1
            elif c == '"':
                in_dq = True
                i += 1
            elif c == open_ch:
                depth += 1
                i += 1
            elif c == close_ch:
                depth -= 1
                i += 1
            else:
                i += 1
    if depth != 0:
        raise LexError(f"Unbalanced '{open_ch}...{close_ch}' expression")
    return s[start + 1 : i - 1], i


def scan_substitutions(s: str, subcommands: list[str]) -> None:
    i = 0
    n = len(s)
    while i < n:
        c = s[i]
        if c == "\\" and i + 1 < n:
            i += 2
            continue
        if c == "$" and i + 1 < n and s[i + 1] == "(":
            inner, nxt = extract_balanced(s, i + 1, "(", ")")
            if inner.startswith("(") and inner.endswith(")"):
                scan_substitutions(inner[1:-1], subcommands)
            else:
                subcommands.append(inner)
            i = nxt
            continue
        if c == "$" and i + 1 < n and s[i + 1] == "{":
            inner, nxt = extract_balanced(s, i + 1, "{", "}")
            scan_substitutions(inner, subcommands)
            i = nxt
            continue
        if c == "`":
            j = i + 1
            bk: list[str] = []
            while j < n and s[j] != "`":
                if s[j] == "\\" and j + 1 < n and s[j + 1] in ("\\", "`", "$", '"'):
                    bk.append(s[j + 1])
                    j += 2
                else:
                    bk.append(s[j])
                    j += 1
            if j >= n:
                raise LexError("Unclosed backtick substitution")
            subcommands.append("".join(bk))
            i = j + 1
            continue
        i += 1


def lex_heredoc_delim(s: str, pos: int) -> tuple[str, bool, int]:
    n = len(s)
    while pos < n and s[pos] in (" ", "\t"):
        pos += 1
    buf: list[str] = []
    quoted = False
    i = pos
    while i < n:
        c = s[i]
        if c in (" ", "\t", "\n", ";", "&", "|", "(", ")", "<", ">"):
            break
        if c == "\\" and i + 1 < n:
            if s[i + 1] == "\n":
                i += 2
                continue
            quoted = True
            buf.append(s[i + 1])
            i += 2
            continue
        if c == "'":
            quoted = True
            j = s.find("'", i + 1)
            if j == -1:
                raise LexError("Unclosed single quote in heredoc delimiter")
            buf.append(s[i + 1 : j])
            i = j + 1
            continue
        if c == '"':
            quoted = True
            j = i + 1
            while j < n and s[j] != '"':
                if s[j] == "\\" and j + 1 < n and s[j + 1] in ('"', "\\", "$", "`"):
                    buf.append(s[j + 1])
                    j += 2
                else:
                    buf.append(s[j])
                    j += 1
            if j >= n:
                raise LexError("Unclosed double quote in heredoc delimiter")
            i = j + 1
            continue
        buf.append(c)
        i += 1
    delim = "".join(buf)
    if not delim:
        raise LexError("Missing heredoc delimiter")
    return delim, quoted, i


def lex_full_shell(s: str, subcommands: list[str]) -> list[tuple[str, str]]:
    tokens: list[tuple[str, str]] = []
    buf: list[str] = []
    in_word = False
    pending_heredocs: list[tuple[bool, bool, str]] = []
    i = 0
    n = len(s)

    def flush() -> None:
        nonlocal in_word
        if in_word:
            tokens.append(("WORD", "".join(buf)))
            buf.clear()
            in_word = False

    multi_ops = ("&&", "||", ";;", "<<<", ">>", ">|", "<&", ">&", "<>", "&>>", "&>", "|&")

    while i < n:
        c = s[i]

        if c == "\\" and i + 1 < n and s[i + 1] == "\n":
            i += 2
            continue

        if c in (" ", "\t"):
            flush()
            i += 1
            continue

        if c == "#" and not in_word:
            while i < n and s[i] != "\n":
                i += 1
            continue

        if c == "\n":
            flush()
            tokens.append(("OP", "\n"))
            i += 1
            if pending_heredocs:
                for strip_tabs, hd_quoted, hd_delim in pending_heredocs:
                    body_lines: list[str] = []
                    found_end = False
                    while i <= n:
                        nl_pos = s.find("\n", i)
                        if nl_pos == -1:
                            bline = s[i:]
                            i = n + 1
                        else:
                            bline = s[i:nl_pos]
                            i = nl_pos + 1
                        check = bline.lstrip("\t") if strip_tabs else bline
                        if check == hd_delim:
                            found_end = True
                            break
                        if i > n and nl_pos == -1:
                            body_lines.append(bline)
                            break
                        body_lines.append(bline)
                    if not found_end:
                        raise LexError(f"Unterminated heredoc delimiter '{hd_delim}'")
                    if i > n:
                        i = n
                    btext = "\n".join(body_lines)
                    if not hd_quoted:
                        scan_substitutions(btext, subcommands)
                    tokens.append(("HEREDOC_BODY", btext))
                pending_heredocs.clear()
            continue

        if c in (";", "|", "&", "(", ")", "<", ">"):
            if c in ("<", ">") and in_word and "".join(buf).isdigit():
                buf.clear()
                in_word = False
            flush()
            if s.startswith("<<", i) and not s.startswith("<<<", i):
                strip_tabs = s.startswith("<<-", i)
                op_len = 3 if strip_tabs else 2
                delim, hd_quoted, nxt_i = lex_heredoc_delim(s, i + op_len)
                pending_heredocs.append((strip_tabs, hd_quoted, delim))
                tokens.append(("OP", "<<" if not strip_tabs else "<<-"))
                tokens.append(("WORD", "__HEREDOC__"))
                i = nxt_i
                continue
            matched_op = None
            for op in multi_ops:
                if s.startswith(op, i):
                    matched_op = op
                    break
            if matched_op:
                tokens.append(("OP", matched_op))
                i += len(matched_op)
            else:
                tokens.append(("OP", c))
                i += 1
            continue

        if c == "\\" and i + 1 < n:
            in_word = True
            buf.append(s[i + 1])
            i += 2
            continue
        if c == "\\":
            raise LexError("Trailing backslash escape")

        if c == "$" and i + 1 < n and s[i + 1] == "'":
            in_word = True
            j = i + 2
            raw_chars: list[str] = []
            while j < n and s[j] != "'":
                if s[j] == "\\" and j + 1 < n:
                    raw_chars.append(s[j : j + 2])
                    j += 2
                else:
                    raw_chars.append(s[j])
                    j += 1
            if j >= n:
                raise LexError("Unclosed ANSI-C $'...' quote")
            decoded = decode_ansi_c("".join(raw_chars))
            if "\x00" in decoded or "\r" in decoded:
                raise LexError("Forbidden control character in ANSI-C string")
            buf.append(decoded)
            i = j + 1
            continue

        if c == "'":
            in_word = True
            j = s.find("'", i + 1)
            if j == -1:
                raise LexError("Unclosed single quote")
            buf.append(s[i + 1 : j])
            i = j + 1
            continue

        if c == '"':
            in_word = True
            j = i + 1
            dq_chars: list[str] = []
            while j < n and s[j] != '"':
                if s[j] == "\\" and j + 1 < n and s[j + 1] == "\n":
                    j += 2
                elif s[j] == "\\" and j + 1 < n and s[j + 1] in ('"', "\\", "$", "`"):
                    dq_chars.append(s[j + 1])
                    j += 2
                elif s[j] == "$" and j + 1 < n and s[j + 1] == "(":
                    inner, nxt = extract_balanced(s, j + 1, "(", ")")
                    if inner.startswith("(") and inner.endswith(")"):
                        scan_substitutions(inner[1:-1], subcommands)
                    else:
                        subcommands.append(inner)
                    dq_chars.append("__CMD_SUB__")
                    j = nxt
                elif s[j] == "$" and j + 1 < n and s[j + 1] == "{":
                    inner, nxt = extract_balanced(s, j + 1, "{", "}")
                    scan_substitutions(inner, subcommands)
                    dq_chars.append("${" + inner + "}")
                    j = nxt
                elif s[j] == "`":
                    k = j + 1
                    bk: list[str] = []
                    while k < n and s[k] != "`":
                        if s[k] == "\\" and k + 1 < n and s[k + 1] in ("\\", "`", "$", '"'):
                            bk.append(s[k + 1])
                            k += 2
                        else:
                            bk.append(s[k])
                            k += 1
                    if k >= n:
                        raise LexError("Unclosed backtick in double quote")
                    subcommands.append("".join(bk))
                    dq_chars.append("__CMD_SUB__")
                    j = k + 1
                else:
                    dq_chars.append(s[j])
                    j += 1
            if j >= n:
                raise LexError("Unclosed double quote")
            buf.append("".join(dq_chars))
            i = j + 1
            continue

        if c == "$" and i + 1 < n and s[i + 1] == "(":
            in_word = True
            inner, nxt = extract_balanced(s, i + 1, "(", ")")
            if inner.startswith("(") and inner.endswith(")"):
                scan_substitutions(inner[1:-1], subcommands)
            else:
                subcommands.append(inner)
            buf.append("__CMD_SUB__")
            i = nxt
            continue

        if c == "$" and i + 1 < n and s[i + 1] == "{":
            in_word = True
            inner, nxt = extract_balanced(s, i + 1, "{", "}")
            scan_substitutions(inner, subcommands)
            buf.append("${" + inner + "}")
            i = nxt
            continue

        if c == "`":
            in_word = True
            j = i + 1
            bk2: list[str] = []
            while j < n and s[j] != "`":
                if s[j] == "\\" and j + 1 < n and s[j + 1] in ("\\", "`", "$"):
                    bk2.append(s[j + 1])
                    j += 2
                else:
                    bk2.append(s[j])
                    j += 1
            if j >= n:
                raise LexError("Unclosed backtick substitution")
            subcommands.append("".join(bk2))
            buf.append("__CMD_SUB__")
            i = j + 1
            continue

        in_word = True
        buf.append(c)
        i += 1

    flush()
    if pending_heredocs:
        raise LexError(f"Unterminated heredoc delimiter '{pending_heredocs[0][2]}'")
    return tokens


class SimpleCmd:
    def __init__(self, words: list[str], from_pipe: bool, input_files: list[str], inline_inputs: list[str]) -> None:
        self.words = words
        self.from_pipe = from_pipe
        self.input_files = input_files
        self.inline_inputs = inline_inputs


def split_commands_full(tokens: list[tuple[str, str]]) -> tuple[list[SimpleCmd], int]:
    cmds: list[SimpleCmd] = []
    cur_words: list[str] = []
    cur_in_files: list[str] = []
    cur_inline: list[str] = []
    pending_hd_targets: list[SimpleCmd] = []
    from_pipe = False
    redir_ops = {"<", ">", ">>", ">|", "<&", ">&", "<>", "&>", "&>>", "<<<", "<<", "<<-"}
    redir_count = 0

    def emit_cmd() -> SimpleCmd | None:
        nonlocal cur_words, cur_in_files, cur_inline
        if cur_words or cur_in_files or cur_inline:
            sc = SimpleCmd(cur_words, from_pipe, cur_in_files, cur_inline)
            cmds.append(sc)
            cur_words = []
            cur_in_files = []
            cur_inline = []
            return sc
        return None

    i = 0
    while i < len(tokens):
        ttype, tval = tokens[i]
        if ttype == "HEREDOC_BODY":
            if pending_hd_targets:
                target_sc = pending_hd_targets.pop(0)
                target_sc.inline_inputs.append(tval)
            else:
                cur_inline.append(tval)
            i += 1
            continue
        if ttype == "WORD" and tval in ("{", "}") and not cur_words:
            i += 1
            continue
        if ttype == "WORD" and tval == "}" and cur_words:
            emit_cmd()
            from_pipe = False
            i += 1
            continue
        if ttype == "OP":
            if tval in redir_ops:
                redir_count += 1
                arg_tok = tokens[i + 1][1] if (i + 1 < len(tokens) and tokens[i + 1][0] == "WORD") else ""
                if tval in ("<", "<>"):
                    if arg_tok and arg_tok != "__HEREDOC__":
                        cur_in_files.append(arg_tok)
                elif tval == "<<<":
                    cur_inline.append(arg_tok)
                elif tval in ("<<", "<<-"):
                    cur_inline.append("__PENDING_HD__")
                i += 2 if (i + 1 < len(tokens) and tokens[i + 1][0] == "WORD") else 1
                continue

            sc_made = emit_cmd()
            if sc_made is not None:
                while "__PENDING_HD__" in sc_made.inline_inputs:
                    sc_made.inline_inputs.remove("__PENDING_HD__")
                    pending_hd_targets.append(sc_made)
            from_pipe = tval in ("|", "|&")
            i += 1
            continue

        cur_words.append(tval)
        i += 1

    sc_last = emit_cmd()
    if sc_last is not None:
        while "__PENDING_HD__" in sc_last.inline_inputs:
            sc_last.inline_inputs.remove("__PENDING_HD__")
            pending_hd_targets.append(sc_last)

    return cmds, redir_count


def expand_param_expr(expr: str, var_map: dict[str, str]) -> str:
    if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", expr):
        if expr in var_map:
            return var_map[expr]
        return "${" + expr + "}"
    m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)(:-|:=|:\+|-|=|\+)(.*)$", expr, re.DOTALL)
    if m:
        vname, op, rest = m.group(1), m.group(2), m.group(3)
        rest_exp = expand_vars(rest, var_map)
        is_set = vname in var_map
        val = var_map.get(vname, "")
        if op == ":-":
            return val if (is_set and val != "") else rest_exp
        if op == "-":
            return val if is_set else rest_exp
        if op == ":=":
            if is_set and val != "":
                return val
            var_map[vname] = rest_exp
            return rest_exp
        if op == "=":
            if is_set:
                return val
            var_map[vname] = rest_exp
            return rest_exp
        if op in (":+", "+"):
            if is_set:
                return rest_exp if (val != "" or op == "+") else ""
            return "${" + expr + "}"
    m_sub = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)(//?)([^/]*)/(.*)$", expr, re.DOTALL)
    if m_sub and m_sub.group(1) in var_map:
        vval = var_map[m_sub.group(1)]
        pat, rep = m_sub.group(3), m_sub.group(4)
        if m_sub.group(2) == "//":
            return vval.replace(pat, rep) if pat else vval
        return vval.replace(pat, rep, 1) if pat else vval
    return "${" + expr + "}"


def expand_vars(word: str, var_map: dict[str, str]) -> str:
    out: list[str] = []
    i = 0
    n = len(word)
    while i < n:
        if word[i] == "$" and i + 1 < n and word[i + 1] == "{":
            try:
                inner, nxt = extract_balanced(word, i + 1, "{", "}")
                out.append(expand_param_expr(inner, var_map))
                i = nxt
                continue
            except LexError:
                return word
        if word[i] == "$" and i + 1 < n and (word[i + 1].isalpha() or word[i + 1] == "_"):
            j = i + 2
            while j < n and (word[j].isalnum() or word[j] == "_"):
                j += 1
            vname = word[i + 1 : j]
            if vname in var_map:
                out.append(var_map[vname])
            else:
                out.append("$" + vname)
            i = j
            continue
        out.append(word[i])
        i += 1
    return "".join(out)


def has_unresolved_or_glob(s: str) -> bool:
    return ("__CMD_SUB__" in s) or bool(re.search(r"\$[A-Za-z_{]", s)) or any(g in s for g in ("*", "?", "["))


def unwrap_wrappers_and_keywords(
    words: list[str],
    cmd_cwd: str,
    var_map: dict[str, str],
) -> tuple[int, str, bool, bool]:
    idx = 0
    n = len(words)
    has_git_editor_env = False

    while idx < n:
        w = words[idx]
        if w in SHELL_KEYWORDS:
            idx += 1
            continue
        if w == "function":
            idx += 1
            if idx < n and not words[idx].startswith("{"):
                idx += 1
            if idx < n and words[idx] == "()":
                idx += 1
            continue
        if w == "for":
            return n, cmd_cwd, has_git_editor_env, True
        break

    if idx < n and words[idx] == "export":
        for w in words[idx + 1 :]:
            m = ENV_ASSIGN_RE.match(w)
            if m:
                k, v = m.group(1), m.group(2)
                if k in FORBIDDEN_GIT_ENVS:
                    deny(f"Environment override `{k}=...` is prohibited.")
                var_map[k] = v
        return n, cmd_cwd, has_git_editor_env, True

    while idx < n:
        m = ENV_ASSIGN_RE.match(words[idx])
        if not m:
            break
        k, v = m.group(1), m.group(2)
        if k in FORBIDDEN_GIT_ENVS:
            deny(f"Environment override `{k}=...` is prohibited.")
        if k in ("GIT_EDITOR", "EDITOR", "VISUAL"):
            has_git_editor_env = True
        var_map[k] = v
        idx += 1

    while idx < n:
        raw_b = words[idx]
        if has_unresolved_or_glob(raw_b):
            deny(f"Dynamic expansion or glob in command position (`{raw_b}`) is prohibited.")
        bname = os.path.basename(raw_b)

        if bname == "env":
            idx += 1
            while idx < n:
                ew = words[idx]
                if ew in ("-S", "--split-string") or ew.startswith(("-S", "--split-string=")):
                    deny("`env -S` / `--split-string` command smuggling is prohibited.")
                if ew in ("-i", "-0", "-v", "--ignore-environment", "--null", "--debug"):
                    idx += 1
                    continue
                if ew in ("-u", "--unset", "-C", "--chdir", "-P", "--altpath") and idx + 1 < n:
                    if ew in ("-C", "--chdir"):
                        d = words[idx + 1]
                        cmd_cwd = d if os.path.isabs(d) else os.path.join(cmd_cwd, d)
                    idx += 2
                    continue
                if ew.startswith(("--unset=", "--chdir=", "--altpath=")):
                    if ew.startswith("--chdir="):
                        d = ew.split("=", 1)[1]
                        cmd_cwd = d if os.path.isabs(d) else os.path.join(cmd_cwd, d)
                    idx += 1
                    continue
                if ew == "--":
                    idx += 1
                    break
                m = ENV_ASSIGN_RE.match(ew)
                if m:
                    k, v = m.group(1), m.group(2)
                    if k in FORBIDDEN_GIT_ENVS:
                        deny(f"Environment override `env {k}=...` is prohibited.")
                    if k in ("GIT_EDITOR", "EDITOR", "VISUAL"):
                        has_git_editor_env = True
                    var_map[k] = v
                    idx += 1
                    continue
                break
            continue

        if bname == "exec":
            idx += 1
            while idx < n and words[idx].startswith("-"):
                ew = words[idx]
                if ew == "--":
                    idx += 1
                    break
                if ew == "-a" and idx + 1 < n:
                    idx += 2
                    continue
                idx += 1
            continue

        if bname in ("timeout", "gtimeout"):
            idx += 1
            while idx < n and words[idx].startswith("-"):
                tw = words[idx]
                if tw == "--":
                    idx += 1
                    break
                if tw in ("-k", "-s", "--kill-after", "--signal") and idx + 1 < n:
                    idx += 2
                    continue
                idx += 1
            if idx < n:
                idx += 1
            continue

        if bname == "nice":
            idx += 1
            while idx < n and words[idx].startswith("-"):
                nw = words[idx]
                if nw == "--":
                    idx += 1
                    break
                if nw in ("-n", "--adjustment") and idx + 1 < n:
                    idx += 2
                    continue
                idx += 1
            continue

        if bname == "stdbuf":
            idx += 1
            while idx < n and words[idx].startswith("-"):
                sw = words[idx]
                if sw == "--":
                    idx += 1
                    break
                if sw in ("-i", "-o", "-e", "--input", "--output", "--error") and idx + 1 < n:
                    idx += 2
                    continue
                idx += 1
            continue

        if bname == "arch":
            idx += 1
            while idx < n and words[idx].startswith("-"):
                aw = words[idx]
                if aw == "-arch" and idx + 1 < n:
                    idx += 2
                    continue
                idx += 1
            continue

        if bname == "caffeinate":
            idx += 1
            while idx < n and words[idx].startswith("-"):
                cw = words[idx]
                if cw in ("-t", "-w") and idx + 1 < n:
                    idx += 2
                    continue
                idx += 1
            continue

        if bname in ("sudo", "doas"):
            idx += 1
            while idx < n and words[idx].startswith("-"):
                sw = words[idx]
                if sw == "--":
                    idx += 1
                    break
                if sw in ("-u", "-g", "-C", "-D", "-R", "-T", "-h", "-p") and idx + 1 < n:
                    idx += 2
                    continue
                idx += 1
            continue

        if bname == "script":
            deny("`script` pty wrapper is prohibited by workflow guard.")

        if bname in ("command", "builtin", "nohup", "setsid", "time"):
            idx += 1
            while idx < n and words[idx].startswith("-"):
                if words[idx] in ("-v", "-V"):
                    return n, cmd_cwd, has_git_editor_env, True
                if words[idx] == "--":
                    idx += 1
                    break
                idx += 1
            continue

        break

    return idx, cmd_cwd, has_git_editor_env, False


def validate_commit_subject_and_body(
    subject: str,
    second_line: str,
    body_lines: list[str],
    actual_repo: str,
) -> None:
    if "\n" in subject or "\r" in subject:
        deny("Commit subject must be a single line.")
    if not SUBJECT_RE.fullmatch(subject):
        deny(
            "Commit subject must match '<subsystem>: <lowercase imperative summary>' "
            "(ASCII lowercase, e.g., 'specs: define batch conservation invariant')."
        )
    proj_cfg = os.path.join(actual_repo, ".agents", "project.json")
    if os.path.isfile(proj_cfg) and not os.path.islink(proj_cfg):
        try:
            with open(proj_cfg, "r", encoding="utf-8") as pf:
                pdata = json.load(pf)
            allowed_subs = pdata.get("allowed_subsystems")
            if isinstance(allowed_subs, list) and allowed_subs:
                subsys = subject.split(": ", 1)[0]
                if subsys not in allowed_subs:
                    deny(
                        f"Commit subsystem '{subsys}' is not in .agents/project.json allowed_subsystems "
                        f"({', '.join(str(x) for x in allowed_subs)})."
                    )
        except Exception:
            deny("Malformed .agents/project.json encountered during commit validation (fail-closed).")
    if len(subject) > 72:
        deny(
            f"Commit subject line exceeds 72 characters ({len(subject)} chars). "
            "Keep the subject concise and move details to a commit body paragraph."
        )
    if subject != subject.rstrip() or subject[-1].isspace():
        deny("Commit subject line must not end with trailing whitespace.")
    if subject.endswith("."):
        deny("Commit subject line must not end with a trailing period ('.').")
    if second_line != "":
        deny("Commit message must separate subject and body with an empty blank second line.")
    body_joined = "".join(ln.strip() for ln in body_lines)
    if not body_joined:
        deny(
            "Commit message must include a non-empty explanatory commit body paragraph "
            "(pass a second `-m \"<why>\"` flag or a multi-line message with blank line 2)."
        )


def check_git_invocation(
    args: list[str],
    base_cwd: str,
    project_root: str,
    total_commands: int,
    total_redirs: int,
    has_git_editor_env: bool,
) -> None:
    for raw_a in args:
        if "__CMD_SUB__" in raw_a or re.search(r"\$[A-Za-z_{]", raw_a):
            deny(f"Unresolved variable or command substitution in `git` argument (`{raw_a}`) is prohibited.")

    i = 0
    n = len(args)
    candidate_dir = base_cwd
    while i < n:
        tok = args[i]
        if tok == "--":
            i += 1
            break
        if not tok.startswith("-") or tok == "-":
            break
        if tok == "-C":
            if i + 1 >= n:
                deny("Malformed `git -C` invocation without directory argument.")
            nxt_dir = args[i + 1]
            candidate_dir = nxt_dir if os.path.isabs(nxt_dir) else os.path.join(candidate_dir, nxt_dir)
            i += 2
            continue
        if tok.startswith("-C") and len(tok) > 2:
            nxt_dir = tok[2:]
            candidate_dir = nxt_dir if os.path.isabs(nxt_dir) else os.path.join(candidate_dir, nxt_dir)
            i += 1
            continue
        if (
            tok in ("--git-dir", "--work-tree", "--namespace", "--bare", "--exec-path")
            or tok.startswith(("--git-dir=", "--work-tree=", "--namespace=", "--exec-path="))
        ):
            deny(f"Git repository/worktree override flag '{tok}' is prohibited.")
        if tok == "-c":
            if i + 1 >= n:
                deny("Malformed `git -c` option.")
            cfg = args[i + 1].lower().lstrip()
            if cfg.startswith(FORBIDDEN_GIT_C_PREFIXES):
                deny(f"Git `-c {args[i + 1]}` configuration override is prohibited.")
            i += 2
            continue
        if tok.startswith("-c") and len(tok) > 2:
            cfg = tok[2:].lower().lstrip()
            if cfg.startswith(FORBIDDEN_GIT_C_PREFIXES):
                deny(f"Git `{tok}` configuration override is prohibited.")
            i += 1
            continue
        if tok.startswith("--config-env"):
            deny("Git `--config-env` override is prohibited.")
        if tok in (
            "--no-pager",
            "-p",
            "--paginate",
            "--no-replace-objects",
            "--literal-pathspecs",
            "--glob-pathspecs",
            "--noglob-pathspecs",
            "--icase-pathspecs",
            "--no-optional-locks",
            "-v",
            "--version",
            "-h",
            "--help",
        ):
            i += 1
            continue
        deny(f"Unrecognized or disallowed global git flag '{tok}'.")

    if i >= n:
        return

    subcmd = args[i]
    subargs = args[i + 1 :]

    for sa in subargs:
        if sa == "--":
            break
        if sa == "--no-verify":
            deny(f"`git {subcmd} --no-verify` is prohibited; verification hooks must never be bypassed.")

    if subcmd in (
        "update-ref",
        "commit-tree",
        "symbolic-ref",
        "replace",
        "filter-branch",
        "filter-repo",
        "fast-import",
        "update-index",
        "read-tree",
        "write-tree",
    ):
        deny(f"Low-level plumbing command `git {subcmd}` is prohibited; use standard branch and commit workflows.")

    if subcmd == "hash-object" and any(
        a == "-w" or (a.startswith("-") and not a.startswith("--") and "w" in a[1:]) for a in subargs
    ):
        deny("`git hash-object -w` direct object-store writes are prohibited.")

    if subcmd == "config":
        read_only_cfg = any(a in ("--get", "--get-all", "--get-regexp", "--list", "-l") for a in subargs)
        mutating_cfg = any(
            a in ("--unset", "--unset-all", "--replace-all", "--add", "--remove-section", "--rename-section", "-e", "--edit")
            for a in subargs
        )
        if not read_only_cfg or mutating_cfg:
            deny("Mutating `git config` settings is prohibited.")

    if subcmd == "remote":
        non_flags = [a for a in subargs if not a.startswith("-")]
        if non_flags and non_flags[0] not in ("show", "get-url"):
            deny(f"`git remote {non_flags[0]}` mutation is prohibited.")

    if subcmd == "stash":
        non_flags = [a for a in subargs if not a.startswith("-")]
        if not non_flags or non_flags[0] not in ("list", "show"):
            deny("Destructive/mutating `git stash` operations are prohibited; commit work on a scoped branch instead.")

    if subcmd == "clean":
        deny("Destructive command `git clean` is prohibited to prevent deletion of untracked files.")

    if subcmd == "fetch":
        for sa in subargs:
            if sa in ("-u", "--update-head-ok"):
                deny(f"`git fetch {sa}` overwriting local branch HEAD is prohibited.")
            if not sa.startswith("-") and ":" in sa:
                dst = sa.split(":", 1)[1]
                if not dst.startswith("refs/remotes/"):
                    deny(f"`git fetch` refspec `{sa}` writing directly to local ref '{dst}' is prohibited.")
                dst_low = dst.lower().removeprefix("refs/remotes/origin/")
                if sa.startswith("+") and dst_low in ("main", "master"):
                    deny(f"Force-fetching `{sa}` is prohibited.")

    if subcmd == "worktree":
        for idx_w, sa in enumerate(subargs):
            if sa == "-B":
                deny("`git worktree add -B` force-resetting branches is prohibited; use `-b` on a new branch.")
            if sa in ("-f", "--force") and any(x.lower() in ("main", "master") for x in subargs):
                deny("Force-checking out protected branch `main`/`master` in `git worktree` is prohibited.")

    if subcmd == "reset":
        for sa in subargs:
            if sa == "--":
                break
            if sa in ("--hard", "--merge", "--keep"):
                deny(f"Destructive command `git reset {sa}` is prohibited to prevent data loss.")
        if os.path.isdir(candidate_dir):
            rc_b, b_out, _ = run_git(candidate_dir, ["rev-parse", "--abbrev-ref", "HEAD"])
            if rc_b == 0 and b_out.strip().lower() in ("main", "master"):
                deny(f"`git reset` while on protected branch '{b_out.strip()}' is prohibited.")

    if subcmd == "checkout":
        if "--" in subargs:
            deny("Destructive working-tree overwrite `git checkout ... -- <path>` is prohibited.")
        idx = 0
        creating_branch = False
        pos_co: list[str] = []
        while idx < len(subargs):
            sa = subargs[idx]
            if sa in ("-f", "--force", "-m", "--merge", "-p", "--patch", "--ours", "--theirs"):
                deny(f"Destructive `git checkout {sa}` flag is prohibited.")
            if sa in ("-b", "-B", "--orphan"):
                creating_branch = True
                target_br = subargs[idx + 1] if idx + 1 < len(subargs) else ""
                if sa == "-B" and target_br.lower() in ("main", "master"):
                    deny(f"`git checkout -B {target_br}` force-resetting protected branch is prohibited.")
                idx += 2
                continue
            if sa.startswith("-"):
                idx += 1
                continue
            pos_co.append(sa)
            idx += 1

        if not creating_branch:
            if len(pos_co) >= 2:
                deny("`git checkout <tree-ish> <path>` file overwrite is prohibited.")
            if len(pos_co) == 1:
                sa = pos_co[0]
                if sa in (".", "./") or any(g in sa for g in ("*", "?", "[")):
                    deny(f"Destructive `git checkout {sa}` working-tree wipe is prohibited.")
                if os.path.isdir(candidate_dir):
                    rc_ref, _, _ = run_git(candidate_dir, ["rev-parse", "--verify", "--quiet", f"{sa}^{{commit}}", "--"])
                    if rc_ref != 0:
                        deny(f"Destructive file checkout `git checkout {sa}` (not a valid commit/branch ref) is prohibited.")

    if subcmd == "switch":
        idx = 0
        while idx < len(subargs):
            sa = subargs[idx]
            if sa in ("-f", "--force", "--discard-changes"):
                deny(f"Destructive `git switch {sa}` working-tree wipe is prohibited.")
            if sa in ("-C", "--force-create"):
                target_br = subargs[idx + 1] if idx + 1 < len(subargs) else ""
                if target_br.lower() in ("main", "master"):
                    deny(f"`git switch {sa} {target_br}` overwriting protected branch is prohibited.")
                idx += 2
                continue
            idx += 1

    if subcmd == "restore":
        has_staged = False
        has_worktree_or_source = False
        for sa in subargs:
            if sa == "--":
                break
            if sa in ("-S", "--staged"):
                has_staged = True
            elif sa in ("-W", "--worktree", "-s", "-p", "--patch") or sa.startswith("--source"):
                has_worktree_or_source = True
            elif sa.startswith("-") and not sa.startswith("--"):
                if "S" in sa[1:]:
                    has_staged = True
                if any(ch in sa[1:] for ch in ("W", "s", "p")):
                    has_worktree_or_source = True
        if not has_staged or has_worktree_or_source:
            deny("Destructive working-tree wipe `git restore` is prohibited (only `git restore --staged <file>` is permitted).")

    if subcmd == "push":
        pos_args: list[str] = []
        idx = 0
        after_dd = False
        delete_flag = False
        has_repo_flag = False
        while idx < len(subargs):
            sa = subargs[idx]
            if after_dd:
                pos_args.append(sa)
                idx += 1
                continue
            if sa == "--":
                after_dd = True
                idx += 1
                continue
            if (
                sa in ("--force", "--force-with-lease", "--force-if-includes", "--mirror", "--all")
                or sa.startswith(("--force-with-lease=", "--receive-pack=", "--exec="))
            ):
                deny(f"`git push {sa}` is prohibited.")
            if sa == "--repo":
                has_repo_flag = True
                idx += 2
                continue
            if sa.startswith("--repo="):
                has_repo_flag = True
                idx += 1
                continue
            if sa in ("-d", "--delete"):
                delete_flag = True
                idx += 1
                continue
            if sa in ("-o", "--push-option"):
                idx += 2
                continue
            if sa.startswith("-"):
                if not sa.startswith("--") and "f" in sa[1:]:
                    deny(f"Force-push flag `git push {sa}` is prohibited.")
                if not sa.startswith("--") and "d" in sa[1:]:
                    delete_flag = True
                idx += 1
                continue
            pos_args.append(sa)
            idx += 1

        refspecs = pos_args if has_repo_flag else (pos_args[1:] if len(pos_args) >= 2 else [])
        for rs in refspecs:
            if rs.startswith("+"):
                deny(f"Force-push refspec `{rs}` (leading `+`) is prohibited.")
            dst = rs.split(":", 1)[1] if ":" in rs else rs
            dst_low = dst.lower().removeprefix("refs/heads/").removeprefix("refs/remotes/origin/")
            if dst_low in ("main", "master"):
                deny(f"Pushing directly to protected branch '{dst}' is prohibited; open a Pull Request instead.")
            if delete_flag and dst_low in ("main", "master"):
                deny(f"Deleting protected branch '{dst}' is prohibited.")
            if dst.upper() == "HEAD" and os.path.isdir(candidate_dir):
                rc_b, b_out, _ = run_git(candidate_dir, ["rev-parse", "--abbrev-ref", "HEAD"])
                if rc_b == 0 and b_out.strip().lower() in ("main", "master"):
                    deny(f"Pushing HEAD while on protected branch '{b_out.strip()}' is prohibited.")

        if not refspecs and os.path.isdir(candidate_dir):
            rc_b, b_out, _ = run_git(candidate_dir, ["rev-parse", "--abbrev-ref", "HEAD"])
            if rc_b == 0 and b_out.strip().lower() in ("main", "master"):
                deny(f"`git push` from protected branch '{b_out.strip()}' is prohibited.")

    if subcmd == "branch":
        has_force_or_mut = False
        mentioned_protected = False
        for sa in subargs:
            if sa in ("--force", "-f", "-M", "-D", "-m", "-d", "--move", "--delete", "--copy", "-C"):
                has_force_or_mut = True
            elif sa.startswith("-") and not sa.startswith("--") and any(c in sa[1:] for c in "fMDmdC"):
                has_force_or_mut = True
            if sa.lower().removeprefix("refs/heads/") in ("main", "master"):
                mentioned_protected = True
        if has_force_or_mut and mentioned_protected:
            deny("Force-updating, renaming, or deleting protected branch `main`/`master` is prohibited.")
        if any(
            sa in ("--force", "-f", "-M")
            or (sa.startswith("-") and not sa.startswith("--") and ("f" in sa[1:] or "M" in sa[1:]))
            for sa in subargs
        ):
            deny("`git branch -f` / `-M` force-repointing branches is prohibited; create a fresh scoped branch instead.")

    if subcmd == "merge":
        if "--" in subargs:
            deny("`git merge` with `--` path arguments is prohibited.")
        has_ff_only = False
        allowed_merge_flags = {
            "--ff-only",
            "-q",
            "--quiet",
            "-v",
            "--verbose",
            "--stat",
            "--no-stat",
            "--summary",
            "--no-summary",
        }
        mrefs: list[str] = []
        for sa in subargs:
            if sa == "--ff-only":
                has_ff_only = True
            elif sa.startswith("-"):
                if sa not in allowed_merge_flags:
                    deny(f"`git merge {sa}` is prohibited; linear commit history requires `--ff-only` only.")
            else:
                mrefs.append(sa)
        if not has_ff_only:
            deny("Non-fast-forward `git merge` is prohibited (linear commit history required; pass `--ff-only`).")
        if os.path.isdir(candidate_dir):
            rc_b, b_out, _ = run_git(candidate_dir, ["rev-parse", "--abbrev-ref", "HEAD"])
            if rc_b == 0 and b_out.strip().lower() in ("main", "master"):
                if not mrefs:
                    deny("`git merge --ff-only` on `main`/`master` requires an explicit scoped branch argument.")
                scoped_re = re.compile(r"^(?:gov|spec|issue|proof)-[a-z0-9][a-z0-9._/-]*$", re.ASCII)
                for mr in mrefs:
                    nr = mr[len("refs/heads/") :] if mr.startswith("refs/heads/") else mr
                    if not scoped_re.fullmatch(nr):
                        deny(
                            f"`git merge --ff-only {mr}` onto '{b_out.strip()}' is prohibited: "
                            "expected a valid scoped branch ('gov-*', 'spec-*', 'issue-*', or 'proof-*')."
                        )

    if subcmd == "commit":
        if not os.path.isdir(candidate_dir):
            deny(f"`git commit` target directory '{candidate_dir}' does not exist.")

        rc_top, top_out, _ = run_git(candidate_dir, ["rev-parse", "--path-format=absolute", "--show-toplevel"])
        if rc_top != 0 or not top_out.strip():
            deny(f"`git commit` target '{candidate_dir}' is not a valid git repository.")
        actual_repo = os.path.realpath(top_out.strip())

        rc_br, br_out, _ = run_git(actual_repo, ["rev-parse", "--abbrev-ref", "HEAD"])
        branch = br_out.strip() if rc_br == 0 else ""
        if not branch or branch.upper() == "HEAD":
            deny("Commits on detached HEAD (or uninitialized HEAD) are prohibited; checkout a scoped branch first.")
        if branch.lower() in ("main", "master"):
            deny(
                f"Direct commits to '{branch}' are prohibited. Create and checkout a scoped branch first "
                "(spec-<issue>-<slug>, issue-<issue>-<slug>, proof-<issue>-<slug>, or gov-<issue>-<slug>)."
            )

        is_amend = False
        no_edit = False
        cleanup_verbatim = False
        messages: list[str] = []
        msg_file: str | None = None

        idx = 0
        while idx < len(subargs):
            sa = subargs[idx]
            if sa == "--":
                break
            if sa == "--amend":
                is_amend = True
                idx += 1
                continue
            if sa == "--no-edit":
                no_edit = True
                idx += 1
                continue
            if sa == "--cleanup=verbatim":
                cleanup_verbatim = True
                idx += 1
                continue
            if sa == "--cleanup" and idx + 1 < len(subargs):
                cleanup_verbatim = subargs[idx + 1] == "verbatim"
                idx += 2
                continue
            if sa in ("-c", "-C", "--reedit-message", "--reuse-message", "--fixup", "--squash", "-t", "--template") or sa.startswith(
                ("--reedit-message=", "--reuse-message=", "--fixup=", "--squash=", "--template=")
            ):
                deny(f"`git commit {sa}` is prohibited; provide commit message explicitly via `-m` or `-F`.")
            if sa in ("-m", "--message"):
                if idx + 1 >= len(subargs):
                    deny(f"`git commit {sa}` missing message argument.")
                messages.append(subargs[idx + 1])
                idx += 2
                continue
            if sa.startswith("--message="):
                messages.append(sa.split("=", 1)[1])
                idx += 1
                continue
            if sa in ("-F", "--file"):
                if idx + 1 >= len(subargs):
                    deny(f"`git commit {sa}` missing file path argument.")
                msg_file = subargs[idx + 1]
                idx += 2
                continue
            if sa.startswith("--file="):
                msg_file = sa.split("=", 1)[1]
                idx += 1
                continue
            if sa.startswith("-") and not sa.startswith("--") and len(sa) > 1:
                shorts = sa[1:]
                pos_s = 0
                consumed_next = False
                while pos_s < len(shorts):
                    ch = shorts[pos_s]
                    if ch == "n":
                        deny("`git commit -n` (`--no-verify`) is prohibited.")
                    if ch in ("c", "C", "t"):
                        deny(f"`git commit -{ch}` is prohibited; use `-m` or `-F`.")
                    if ch == "m":
                        rest = shorts[pos_s + 1 :]
                        if rest:
                            messages.append(rest)
                        else:
                            if idx + 1 >= len(subargs):
                                deny("`git commit -m` missing message argument.")
                            messages.append(subargs[idx + 1])
                            consumed_next = True
                        break
                    if ch == "F":
                        rest = shorts[pos_s + 1 :]
                        if rest:
                            msg_file = rest
                        else:
                            if idx + 1 >= len(subargs):
                                deny("`git commit -F` missing file path argument.")
                            msg_file = subargs[idx + 1]
                            consumed_next = True
                        break
                    pos_s += 1
                idx += 2 if consumed_next else 1
                continue
            idx += 1

        if is_amend:
            for pref in ("refs/heads/main", "refs/heads/master", "refs/remotes/origin/main", "refs/remotes/origin/master"):
                rc_ref, _, _ = run_git(actual_repo, ["rev-parse", "--verify", "--quiet", pref])
                if rc_ref == 0:
                    rc_anc, _, _ = run_git(actual_repo, ["merge-base", "--is-ancestor", "HEAD", pref])
                    if rc_anc == 0:
                        deny(f"`git commit --amend` is prohibited because HEAD is reachable from protected ref '{pref}'.")

        if messages and msg_file is not None:
            deny("Cannot combine `-m`/`--message` and `-F`/`--file` in `git commit`.")

        if has_git_editor_env and not messages and msg_file is None:
            deny("Setting GIT_EDITOR/EDITOR to bypass `-m`/`-F` commit validation is prohibited.")

        if msg_file is not None:
            if msg_file == "-" or msg_file.startswith(("/dev/", "/proc/")):
                deny("`git commit -F -` / device-stream message input is prohibited; pass a regular file path or `-m`.")
            if total_commands > 1 or total_redirs > 0:
                deny(
                    "Chaining commands or redirections with `git commit -F <file>` is prohibited (TOCTOU protection); "
                    "create the commit message file in a prior step or use `-m`."
                )
            resolved_msg_file = msg_file if os.path.isabs(msg_file) else os.path.join(candidate_dir, msg_file)
            try:
                st = os.stat(resolved_msg_file)
                if not stat.S_ISREG(st.st_mode):
                    deny(f"Commit message path '{msg_file}' must be an existing regular file.")
                with open(resolved_msg_file, "r", encoding="utf-8", errors="strict") as mf:
                    content = mf.read()
            except Exception:
                deny(f"Cannot read commit message file '{msg_file}' (fail-closed).")

            if not content or not content.strip():
                deny(f"Commit message file '{msg_file}' is empty.")
            raw_lines = content.splitlines()
            if not cleanup_verbatim:
                raw_lines = [ln for ln in raw_lines if not ln.startswith("#")]
            if not raw_lines or not raw_lines[0].strip():
                deny(
                    f"Commit message file '{msg_file}' must start directly with '<subsystem>: <summary>' on line 1."
                )
            second_ln = raw_lines[1] if len(raw_lines) >= 2 else ""
            body_lns = raw_lines[2:] if len(raw_lines) >= 3 else []
            validate_commit_subject_and_body(raw_lines[0], second_ln, body_lns, actual_repo)
        elif messages:
            full_msg = "\n\n".join(messages)
            if not full_msg.strip():
                deny("Commit message cannot be empty.")
            msg_lines = full_msg.splitlines()
            if not msg_lines or not msg_lines[0].strip():
                deny("Commit message subject cannot start with a blank line.")
            second_ln = msg_lines[1] if len(msg_lines) >= 2 else ""
            body_lns = msg_lines[2:] if len(msg_lines) >= 3 else []
            validate_commit_subject_and_body(msg_lines[0], second_ln, body_lns, actual_repo)
        elif is_amend and no_edit:
            rc_full, full_out, _ = run_git(actual_repo, ["log", "-1", "--format=%B", "HEAD"])
            if rc_full != 0 or not full_out.strip():
                deny("Cannot verify existing HEAD commit message for `--amend --no-edit`.")
            h_lines = full_out.splitlines()
            second_ln = h_lines[1] if len(h_lines) >= 2 else ""
            body_lns = h_lines[2:] if len(h_lines) >= 3 else []
            validate_commit_subject_and_body(h_lines[0], second_ln, body_lns, actual_repo)
        else:
            deny("`git commit` must explicitly supply a commit message via `-m`/`--message` or `-F`/`--file`.")


def check_gh_invocation(cmd_args: list[str], cmd_cwd: str) -> None:
    for raw_a in cmd_args:
        if "__CMD_SUB__" in raw_a or re.search(r"\$[A-Za-z_{]", raw_a):
            deny(f"Unresolved variable or command substitution in `gh` argument (`{raw_a}`) is prohibited.")

    gh_sub: list[str] = []
    extra_texts: list[str] = []
    gi = 0
    while gi < len(cmd_args):
        ga = cmd_args[gi]
        if ga in ("--input",) and gi + 1 < len(cmd_args):
            inp = cmd_args[gi + 1]
            if inp == "-" or inp.startswith(("/dev/", "/proc/")):
                deny("`gh --input -` stdin payload is prohibited.")
            inp_abs = inp if os.path.isabs(inp) else os.path.join(cmd_cwd, inp)
            try:
                with open(inp_abs, "r", encoding="utf-8", errors="replace") as f:
                    extra_texts.append(f.read())
            except Exception:
                deny(f"Cannot inspect `gh --input` file '{inp}' (fail-closed).")
            gi += 2
            continue
        if ga.startswith("--input="):
            inp = ga.split("=", 1)[1]
            if inp == "-" or inp.startswith(("/dev/", "/proc/")):
                deny("`gh --input=-` stdin payload is prohibited.")
            inp_abs = inp if os.path.isabs(inp) else os.path.join(cmd_cwd, inp)
            try:
                with open(inp_abs, "r", encoding="utf-8", errors="replace") as f:
                    extra_texts.append(f.read())
            except Exception:
                deny(f"Cannot inspect `gh --input` file '{inp}' (fail-closed).")
            gi += 1
            continue
        if ga in ("-F", "--field") and gi + 1 < len(cmd_args):
            fval = cmd_args[gi + 1]
            if "=@" in fval:
                fpath = fval.split("=@", 1)[1]
                if fpath == "-":
                    deny("`gh -F key=@-` stdin payload is prohibited.")
                fp_abs = fpath if os.path.isabs(fpath) else os.path.join(cmd_cwd, fpath)
                try:
                    with open(fp_abs, "r", encoding="utf-8", errors="replace") as f:
                        extra_texts.append(f.read())
                except Exception:
                    deny(f"Cannot inspect `gh -F` file '{fpath}' (fail-closed).")
            gi += 2
            continue
        if ga in ("-R", "--repo", "--hostname", "--jq", "-q", "-t", "--template", "-H", "--header", "-X", "--method", "-f", "--raw-field") and gi + 1 < len(cmd_args):
            extra_texts.append(cmd_args[gi + 1])
            gi += 2
            continue
        if ga.startswith("-"):
            gi += 1
            continue
        gh_sub.append(ga)
        gi += 1

    if gh_sub and gh_sub[0].lower() == "alias":
        deny("`gh alias` configuration is prohibited.")

    if len(gh_sub) >= 2 and gh_sub[0].lower() == "pr" and gh_sub[1].lower() == "merge":
        deny(
            "Self-merging (`gh pr merge`) is prohibited. Human-in-the-loop approval and merging "
            "must happen on GitHub via CODEOWNERS review."
        )

    all_gh_raw = " ".join(cmd_args + extra_texts)
    decoded_gh = urllib.parse.unquote(urllib.parse.unquote(all_gh_raw))
    norm_gh = re.sub(r"/+", "/", decoded_gh).lower()
    if (
        re.search(r"/pulls/[^/\s]+/merge\b", norm_gh)
        or "mergepullrequest" in norm_gh
        or "enablepullrequestautomerge" in norm_gh
    ):
        deny("Self-merging or auto-merging Pull Requests via `gh api`/GraphQL is prohibited.")


def decode_code_escapes(text: str) -> str:
    t = re.sub(r"\\x([0-9a-fA-F]{2})", lambda m: chr(int(m.group(1), 16)), text)
    t = re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m.group(1), 16)), t)
    t = re.sub(
        r"\\U([0-9a-fA-F]{8})",
        lambda m: chr(int(m.group(1), 16)) if int(m.group(1), 16) <= 0x10FFFF else m.group(0),
        t,
    )
    t = re.sub(r"\\([0-7]{1,3})", lambda m: chr(int(m.group(1), 8)), t)
    t = re.sub(r"""(['"])\s*(?:\+|\.)?\s*\1""", "", t)
    return t


def audit_interpreter_for_git_gh(exe: str, blobs: list[str]) -> None:
    decoded = decode_code_escapes("\n".join(blobs))
    low = decoded.lower()
    if re.search(
        r"(\[::-1\]|\b(b64decode|urlsafe_b64decode|fromhex|a2b_base64|atob|chr\s*\(|fromcharcode|reversed\s*\(|bytes\s*\(|bytearray\s*\(|memoryview\s*\(|codecs\.))",
        low,
    ):
        deny(f"Obfuscated byte/slice/base64 decoding inside `{exe}` command is prohibited.")
    if re.search(r"\b(subprocess|os\.system|os\.popen|os\.exec|os\.spawn|child_process|execsync|spawnsync|pty\.spawn|system\s*\(|popen\s*\()", low):
        if re.search(r"\b(git|gh)\b", low) or ".git" in low:
            deny(f"Invoking `git` or `gh` via `{exe}` subprocess wrapper is prohibited; run `git`/`gh` directly.")


def audit_command_string(cmd_str: str, start_cwd: str, project_root: str, depth: int = 0) -> None:
    if depth > 8:
        deny("Excessive nested shell/subshell command depth (fail-closed).")
    if "\x00" in cmd_str or "\r" in cmd_str:
        deny("Control characters (NUL/CR) in CommandLine are prohibited.")

    subcommands: list[str] = []
    try:
        tokens = lex_full_shell(cmd_str, subcommands)
    except LexError as exc:
        deny(f"Rejected malformed or obfuscated shell syntax: {exc}")

    scmds, total_redirs = split_commands_full(tokens)
    total_commands = len(scmds)
    effective_cwd = start_cwd
    var_map: dict[str, str] = {}
    trusted_scripts_dir = os.path.join(project_root, ".agents", "scripts")

    for sc in scmds:
        words = [expand_vars(w, var_map) for w in sc.words]
        in_files = [expand_vars(f, var_map) for f in sc.input_files]
        inline_ins = list(sc.inline_inputs)

        if not words:
            continue

        idx, cmd_cwd, has_git_editor_env, skip_cmd = unwrap_wrappers_and_keywords(words, effective_cwd, var_map)
        if skip_cmd or idx >= len(words):
            continue

        exe_raw = words[idx]
        exe = os.path.basename(exe_raw)
        cmd_args = words[idx + 1 :]

        if exe in ("cd", "pushd"):
            dest_d = cmd_args[0] if cmd_args else os.path.expanduser("~")
            if has_unresolved_or_glob(dest_d):
                deny(f"Dynamic or wildcard `cd {dest_d}` directory switching is prohibited.")
            dest_exp = os.path.expanduser(dest_d)
            effective_cwd = (
                os.path.realpath(dest_exp)
                if os.path.isabs(dest_exp)
                else os.path.realpath(os.path.join(cmd_cwd, dest_exp))
            )
            continue

        if exe in ("eval", "source", "."):
            if exe in ("source", "."):
                if not cmd_args or has_unresolved_or_glob(cmd_args[0]):
                    deny(f"Invalid or dynamic `{exe}` target is prohibited.")
                sf = cmd_args[0]
                sf_abs = sf if os.path.isabs(sf) else os.path.join(cmd_cwd, sf)
                try:
                    with open(sf_abs, "r", encoding="utf-8", errors="replace") as f:
                        stext = f.read()
                except Exception:
                    deny(f"Cannot inspect sourced script '{sf}' (fail-closed).")
                audit_command_string(stext, cmd_cwd, project_root, depth + 1)
            else:
                joined_eval = " ".join(cmd_args)
                if "__CMD_SUB__" in joined_eval or re.search(r"\$[A-Za-z_{]", joined_eval):
                    deny("`eval` with dynamic expansion is prohibited.")
                audit_command_string(joined_eval, cmd_cwd, project_root, depth + 1)
            continue

        if exe == "xargs":
            for xa in cmd_args:
                xb = os.path.basename(xa)
                if (
                    xb in ("git", "gh", "find", "make", "gmake", "bmake", "sed", "gsed", "awk", "gawk")
                    or xb in SHELL_BINARIES | INTERPRETER_BINARIES
                    or ("/" in xa and not xa.startswith("-"))
                ):
                    deny(f"`xargs` invoking `{xa}` is prohibited.")
            continue

        if exe == "find":
            fi = 0
            while fi < len(cmd_args):
                fa = cmd_args[fi]
                if fa in ("-exec", "-execdir", "-ok", "-okdir"):
                    fj = fi + 1
                    while fj < len(cmd_args) and cmd_args[fj] not in (";", "+"):
                        fj += 1
                    exec_slice = cmd_args[fi + 1 : fj]
                    if not exec_slice:
                        deny(f"Malformed `find {fa}` without command arguments.")
                    rebuilt = shlex.join("./__FIND_ITEM__" if t == "{}" else t for t in exec_slice)
                    audit_command_string(rebuilt, cmd_cwd, project_root, depth + 1)
                    fi = fj + 1
                    continue
                fi += 1
            continue

        if exe in ("make", "gmake", "bmake"):
            mi = 0
            mk_dir = cmd_cwd
            custom_mk: list[str] = []
            while mi < len(cmd_args):
                ma = cmd_args[mi]
                if ma in ("-C", "--directory") and mi + 1 < len(cmd_args):
                    d = cmd_args[mi + 1]
                    mk_dir = d if os.path.isabs(d) else os.path.join(mk_dir, d)
                    mi += 2
                    continue
                if ma.startswith("--directory="):
                    d = ma.split("=", 1)[1]
                    mk_dir = d if os.path.isabs(d) else os.path.join(mk_dir, d)
                    mi += 1
                    continue
                if ma in ("-f", "--file", "--makefile") and mi + 1 < len(cmd_args):
                    custom_mk.append(cmd_args[mi + 1])
                    mi += 2
                    continue
                if ma.startswith(("--file=", "--makefile=")):
                    custom_mk.append(ma.split("=", 1)[1])
                    mi += 1
                    continue
                if ma.startswith("-f") and len(ma) > 2:
                    custom_mk.append(ma[2:])
                    mi += 1
                    continue
                mi += 1
            for cmk in custom_mk:
                cmk_real = os.path.realpath(cmk if os.path.isabs(cmk) else os.path.join(mk_dir, cmk))
                if os.path.basename(cmk_real) != "Makefile" or os.path.dirname(cmk_real) != project_root:
                    deny(f"Custom makefile `{exe} -f {cmk}` is prohibited; use repository `Makefile` only.")
            continue

        if exe in SHELL_BINARIES:
            if sc.from_pipe:
                deny(f"Piping commands into `{exe}` is prohibited.")
            if (
                exe in {"sh", "bash", "zsh", "dash", "ksh"}
                and not in_files
                and not inline_ins
                and [a for a in cmd_args if a.startswith("-")] == ["-n"]
            ):
                continue
            has_c = False
            for si, sa in enumerate(cmd_args):
                if sa == "-c" or (sa.startswith("-") and not sa.startswith("--") and "c" in sa[1:]):
                    has_c = True
                    if si + 1 < len(cmd_args):
                        sub_payload = cmd_args[si + 1]
                        if "__CMD_SUB__" in sub_payload:
                            deny(f"`{exe} -c` with dynamic command substitution is prohibited.")
                        audit_command_string(sub_payload, cmd_cwd, project_root, depth + 1)
                    break
            if not has_c:
                for sf in [a for a in cmd_args if not a.startswith("-")] + in_files:
                    if has_unresolved_or_glob(sf):
                        deny(f"Dynamic script path `{sf}` passed to `{exe}` is prohibited.")
                    sf_real = os.path.realpath(sf if os.path.isabs(sf) else os.path.join(cmd_cwd, sf))
                    if sf_real.startswith(trusted_scripts_dir + "/"):
                        continue
                    try:
                        with open(sf_real, "r", encoding="utf-8", errors="replace") as f:
                            stext = f.read()
                    except Exception:
                        deny(f"Cannot inspect shell script '{sf}' prior to execution (fail-closed).")
                    audit_command_string(stext, cmd_cwd, project_root, depth + 1)
                for btext in inline_ins:
                    audit_command_string(btext, cmd_cwd, project_root, depth + 1)
            continue

        if exe in INTERPRETER_BINARIES or exe.startswith(("python3.", "python2.", "perl5", "ruby3", "node")):
            if sc.from_pipe and not cmd_args:
                deny(f"Piping arbitrary code into `{exe}` is prohibited.")
            blobs = list(cmd_args) + list(inline_ins)
            for sf in [a for a in cmd_args if not a.startswith("-")] + in_files:
                sf_abs = sf if os.path.isabs(sf) else os.path.join(cmd_cwd, sf)
                if os.path.isfile(sf_abs) or sf in in_files:
                    try:
                        with open(sf_abs, "r", encoding="utf-8", errors="replace") as f:
                            blobs.append(f.read())
                    except Exception:
                        deny(f"Cannot inspect `{exe}` script '{sf}' (fail-closed).")
            audit_interpreter_for_git_gh(exe, blobs)
            continue

        if exe == "gh":
            check_gh_invocation(cmd_args, cmd_cwd)
            continue

        if exe == "git":
            check_git_invocation(
                cmd_args,
                cmd_cwd,
                project_root,
                total_commands,
                total_redirs,
                has_git_editor_env,
            )
            continue

        if "/" in exe_raw:
            exe_abs = exe_raw if os.path.isabs(exe_raw) else os.path.join(cmd_cwd, exe_raw)
            exe_real = os.path.realpath(exe_abs)
            exe_dir = os.path.dirname(exe_real)
            if not exe_real.startswith(trusted_scripts_dir + "/") and exe_dir not in SYSTEM_BIN_DIRS:
                if not os.path.isfile(exe_real):
                    deny(f"Executing unverified or not-yet-existing path '{exe_raw}' in a command chain is prohibited.")
                try:
                    with open(exe_real, "rb") as ef:
                        head_bytes = ef.read(65536)
                except Exception:
                    deny(f"Cannot inspect executable '{exe_raw}' (fail-closed).")
                if b"\x00" not in head_bytes:
                    stext = head_bytes.decode("utf-8", errors="replace")
                    first_ln = stext.splitlines()[0] if stext else ""
                    if any(ip in first_ln for ip in ("python", "perl", "ruby", "node")):
                        audit_interpreter_for_git_gh(exe, [stext] + cmd_args)
                    else:
                        audit_command_string(stext, cmd_cwd, project_root, depth + 1)

    for sub in subcommands:
        audit_command_string(sub, effective_cwd, project_root, depth + 1)


with os.fdopen(3, "rb") as _stdin_f:
    raw = _stdin_f.read()

if not raw or not raw.strip():
    deny("Empty hook payload on stdin (fail-closed).")

try:
    payload = json.loads(raw.decode("utf-8", errors="strict"))
except Exception:
    deny("Malformed JSON payload on stdin (fail-closed).")

if not isinstance(payload, dict):
    deny("Hook payload must be a JSON object (fail-closed).")

tool_call = payload.get("toolCall")
if not isinstance(tool_call, dict):
    deny("Missing or malformed toolCall object in hook payload (fail-closed).")

tool_name = tool_call.get("name")
if not isinstance(tool_name, str) or not tool_name:
    deny("Missing or invalid toolCall.name in hook payload (fail-closed).")

tool_args = tool_call.get("args")
if not isinstance(tool_args, dict):
    deny("Missing or malformed toolCall.args in hook payload (fail-closed).")

project_root = os.path.realpath(
    os.path.join(os.path.dirname(os.path.realpath(script_path)), "..", "..")
)

cwd_raw = payload.get("cwd")
if isinstance(cwd_raw, str) and cwd_raw.strip():
    base_cwd = os.path.realpath(cwd_raw)
else:
    base_cwd = project_root

if tool_name == "run_command":
    cmd_line = tool_args.get("CommandLine")
    if not isinstance(cmd_line, str):
        deny("Missing or non-string toolCall.args.CommandLine (fail-closed).")
    audit_command_string(cmd_line, base_cwd, project_root, 0)
    allow()

if tool_name == "run_workflow":
    wf_blobs: list[str] = []
    if "Script" in tool_args:
        if not isinstance(tool_args["Script"], str):
            deny("Invalid non-string Script in run_workflow (fail-closed).")
        wf_blobs.append(tool_args["Script"])
    if "ScriptPath" in tool_args and tool_args["ScriptPath"] is not None:
        sp = tool_args["ScriptPath"]
        if not isinstance(sp, str) or not sp.strip():
            deny("Invalid ScriptPath in run_workflow (fail-closed).")
        sp_abs = sp if os.path.isabs(sp) else os.path.join(base_cwd, sp)
        try:
            with open(sp_abs, "r", encoding="utf-8", errors="replace") as f:
                wf_blobs.append(f.read())
        except Exception:
            deny(f"Cannot inspect run_workflow ScriptPath '{sp}' (fail-closed).")
    if "Args" in tool_args and tool_args["Args"] is not None:
        wf_blobs.append(json.dumps(tool_args["Args"]))
    audit_interpreter_for_git_gh("run_workflow", wf_blobs)
    allow()

allow()
PY
