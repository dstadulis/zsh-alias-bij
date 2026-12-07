#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# PreToolUse & PostToolUse Hook (edit_file|write_file|run_command|run_workflow)
# Stateless (zero `cd`), Fail-Closed:
# Enforces full Spec & Governance Trusted Computing Base (TCB) and 4-Role
# isolation boundaries across direct file tools, workflows, AND shell commands
# across ALL worktrees of this repository (including case-insensitive APFS paths):
# - Governance TCB (`.agents/**`, `.github/**`, `AGENTS.md`, `Makefile`,
#   `lakefile.*`, `lake-manifest.json`, `lean-toolchain`): ONLY `gov-*` branches.
# - Specification TCB (`specs/**`, `docs/specs/**`): ONLY `spec-*` branches
#   (except exact `specs/traceability.json`, permitted on `spec-*`, `issue-*`, `gov-*`).
# - Role Isolation:
#   - `spec-*` branches may ONLY modify `specs/**`, `docs/specs/**`,
#     `docs/architecture/**`, and `tests/vectors/**`.
#   - `issue-*` branches may ONLY modify `src/**`, `tests/**`, `scripts/**`,
#     `nix/**`, `README.md`, and exact `specs/traceability.json` (hard-blocking
#     `proofs/**`, `specs/*.lean`, `docs/specs/**`, and governance/build TCB).
#   - `proof-*` branches may ONLY modify `proofs/**`.
#   - `main`, `master`, and detached `HEAD` block direct edits, commits, resets,
#     and non-`--ff-only` merges, while permitting `git merge --ff-only` of
#     verified `gov-*`, `spec-*`, `issue-*`, or `proof-*` branches onto `main`.
#   - `.git/**` internals are blocked from direct file/shell tampering on all branches.
set -uo pipefail

DECIDED_FILE="$(mktemp "${TMPDIR:-/tmp}/agy-spec-guard.XXXXXX" 2>/dev/null || echo "")"
EVENT_FILE="$(mktemp "${TMPDIR:-/tmp}/agy-spec-event.XXXXXX" 2>/dev/null || echo "")"
cleanup_and_fail_closed() {
  local rc=$?
  if [ -z "$DECIDED_FILE" ] || [ ! -s "$DECIDED_FILE" ]; then
    local ev=""
    [ -n "$EVENT_FILE" ] && [ -f "$EVENT_FILE" ] && ev="$(cat "$EVENT_FILE" 2>/dev/null || true)"
    if [ "$ev" = "PostToolUse" ]; then
      printf '{}\n'
      [ -n "$DECIDED_FILE" ] && rm -f "$DECIDED_FILE" 2>/dev/null || true
      [ -n "$EVENT_FILE" ] && rm -f "$EVENT_FILE" 2>/dev/null || true
      exit 1
    fi
    printf '{"decision":"deny","reason":"Trusted TCB guard failed closed due to unexpected error or malformed input."}\n'
    [ -n "$DECIDED_FILE" ] && rm -f "$DECIDED_FILE" 2>/dev/null || true
    [ -n "$EVENT_FILE" ] && rm -f "$EVENT_FILE" 2>/dev/null || true
    exit 0
  fi
  [ -n "$DECIDED_FILE" ] && rm -f "$DECIDED_FILE" 2>/dev/null || true
  [ -n "$EVENT_FILE" ] && rm -f "$EVENT_FILE" 2>/dev/null || true
  exit "$rc"
}
trap cleanup_and_fail_closed EXIT
exec 3<&0

python3 - "${BASH_SOURCE[0]}" "$DECIDED_FILE" "$EVENT_FILE" <<'PY'
import fnmatch
import glob
import json
import os
import re
import shlex
import subprocess
import sys

script_path = sys.argv[1]
decided_file = sys.argv[2]
event_file = sys.argv[3]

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
DIRECT_MUTATORS_ALL_ARGS = {
    "rm",
    "rmdir",
    "unlink",
    "tee",
    "touch",
    "truncate",
    "chmod",
    "chown",
    "chgrp",
    "chflags",
    "xattr",
    "mkdir",
    "mkfifo",
    "mknod",
    "patch",
    "sponge",
    "ed",
    "ex",
    "vi",
    "vim",
    "nvim",
    "nano",
    "mv",
    "gzip",
    "gunzip",
    "bzip2",
    "bunzip2",
    "xz",
    "unxz",
    "lzma",
    "zstd",
    "unzstd",
    "shred",
}
DEST_MUTATORS = {"cp", "install", "rsync", "scp", "ditto"}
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
GOV_ROOT_FILES_LOWER = {
    "agents.md",
    "makefile",
    "gnumakefile",
    "lakefile.lean",
    "lakefile.toml",
    "lake-manifest.json",
    "lean-toolchain",
}
ENV_ASSIGN_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)=(.*)$", re.DOTALL)


def mark_decided() -> None:
    if decided_file:
        with open(decided_file, "w", encoding="utf-8") as f:
            f.write("1")


def deny_pre(reason: str) -> None:
    out = json.dumps({"decision": "deny", "reason": reason}, separators=(",", ":"))
    sys.stdout.write(out + "\n")
    sys.stdout.flush()
    mark_decided()
    sys.exit(0)


def allow_pre() -> None:
    sys.stdout.write('{"decision":"allow"}\n')
    sys.stdout.flush()
    mark_decided()
    sys.exit(0)


def finish_post(ok: bool, err_msg: str = "") -> None:
    if not ok and err_msg:
        sys.stderr.write(f"[guard-trusted-specs][PostToolUse] {err_msg}\n")
        sys.stderr.flush()
    sys.stdout.write("{}\n")
    sys.stdout.flush()
    mark_decided()
    sys.exit(0 if ok else 1)


def clean_git_env() -> dict:
    env = dict(os.environ)
    for k in list(env.keys()):
        if k.startswith("GIT_"):
            del env[k]
    return env


def run_git(repo_dir: str, args: list[str], binary: bool = False) -> tuple[int, str | bytes, str]:
    try:
        proc = subprocess.run(
            ["git", "-C", repo_dir, *args],
            capture_output=True,
            text=not binary,
            env=clean_git_env(),
            timeout=8,
        )
        stderr_str = proc.stderr.decode("utf-8", errors="replace") if binary else proc.stderr
        return proc.returncode, proc.stdout, stderr_str
    except Exception as exc:
        return 1, b"" if binary else "", str(exc)


def is_tcb_rel_path(rel: str) -> bool:
    rel_exact = rel.strip("/")
    rel_low = rel_exact.lower()
    return (
        rel_low in ("", ".", ".git", ".agents", ".github", "specs", "docs/specs")
        or rel_low in GOV_ROOT_FILES_LOWER
        or rel_low.startswith((".git/", ".agents/", ".github/", "specs/", "docs/specs/"))
    )


def check_repo_rel_write(rel: str, branch: str, check_git_dir: bool = True) -> str | None:
    """
    Return None if modifying `rel` inside a repo worktree is permitted on `branch`,
    else a human-readable denial reason. Uses case-insensitive matching (`rel.lower()`)
    to defeat macOS APFS case-folding bypasses, while requiring exact case for
    `specs/traceability.json`, `proofs/`, and `issue-*` paths.
    """
    rel_exact = rel.strip("/")
    rel_low = rel_exact.lower()

    if rel_low in ("", "."):
        return "Mutating the repository root directory directly is prohibited."

    if check_git_dir and (rel_low == ".git" or rel_low.startswith(".git/")):
        return "Direct filesystem tampering with `.git/` internals is strictly prohibited."

    # Block shadow makefiles (`GNUmakefile`, `*/GNUmakefile`, or non-canonical `makefile`) on ALL branches
    if (
        rel_low == "gnumakefile"
        or rel_low.endswith("/gnumakefile")
        or (rel_low == "makefile" and rel_exact != "Makefile")
    ):
        return (
            f"Shadow Makefile Lock: Creating or modifying '{rel_exact}' is prohibited on all branches; "
            "only canonical root 'Makefile' is permitted on 'gov-*' branches."
        )

    if not branch or branch.upper() == "HEAD" or branch.lower() in ("main", "master"):
        b_disp = branch if branch and branch.upper() != "HEAD" else "detached HEAD"
        return (
            f"Protected Branch Lock: Modifying '{rel_exact}' on '{b_disp}' is prohibited. "
            "Checkout a scoped branch ('spec-<id>-<slug>', 'issue-<id>-<slug>', "
            "'proof-<id>-<slug>', or 'gov-<id>-<slug>') first."
        )

    is_gov = branch.startswith("gov-")
    is_spec = branch.startswith("spec-")
    is_issue = branch.startswith("issue-")
    is_proof = branch.startswith("proof-")

    # 1. Governance TCB: .agents/**, .github/**, AGENTS.md, Makefile, lakefile.*, lake-manifest.json, lean-toolchain -> ONLY gov-*
    if (
        rel_low in (".agents", ".github")
        or rel_low in GOV_ROOT_FILES_LOWER
        or rel_low.startswith((".agents/", ".github/"))
    ):
        if not is_gov:
            return (
                f"Governance TCB Lock: Modifying '{rel_exact}' is hard-denied on branch '{branch}'. "
                "Only a governance maintenance branch ('gov-<issue>-<slug>') may modify "
                "'.agents/**', '.github/**', 'AGENTS.md', 'Makefile', 'lakefile.*', "
                "'lake-manifest.json', or 'lean-toolchain' for Human CODEOWNERS review."
            )
        return None

    # 2. Specification TCB: specs/**, docs/specs/** (and direct deletion/rename of `docs` root)
    if rel_low == "specs/traceability.json":
        if rel_exact != "specs/traceability.json":
            return (
                f"Trusted Specification Lock: Case-variant path '{rel_exact}' is rejected; "
                "use exact casing 'specs/traceability.json'."
            )
        if is_spec or is_issue or is_gov:
            return None
        return (
            f"Trusted Specification Lock: Modifying 'specs/traceability.json' is denied on branch '{branch}'. "
            "Only 'spec-*', 'issue-*', or 'gov-*' branches may update 'specs/traceability.json'."
        )

    if rel_low in ("specs", "docs/specs", "docs") or rel_low.startswith(("specs/", "docs/specs/")):
        if not is_spec:
            return (
                f"Trusted Specification Lock: Modifying '{rel_exact}' is hard-denied on branch '{branch}'. "
                "Only a spec-architect on a 'spec-<issue>-<slug>' branch may propose specification changes "
                "for Human TPM review via GitHub CODEOWNERS."
            )
        return None

    # 3. Phase-1 `spec-*` branch strict allowlist: ONLY specs/**, docs/specs/**, docs/architecture/**, tests/vectors/**
    if is_spec:
        if (
            rel_exact in ("specs", "docs/specs", "docs/architecture", "tests/vectors")
            or rel_exact.startswith(("specs/", "docs/specs/", "docs/architecture/", "tests/vectors/"))
        ):
            return None
        return (
            f"Phase-1 Role Isolation: Modifying '{rel_exact}' is hard-denied on spec branch '{branch}'. "
            "'spec-*' branches may ONLY modify 'specs/**', 'docs/specs/**', 'docs/architecture/**', "
            "and 'tests/vectors/**'; implementation, build manifests, and proofs belong on 'issue-*', 'proof-*', or 'gov-*' branches."
        )

    # 4. Phase-2 `proof-*` branch strict isolation: ONLY `proofs/**` is writable
    if is_proof:
        if rel_exact == "proofs" or rel_exact.startswith("proofs/"):
            return None
        return (
            f"Prover Role Isolation: Modifying '{rel_exact}' is hard-denied on proof branch '{branch}'. "
            "Provers on 'proof-*' branches may only modify 'proofs/**'."
        )

    # 5. Phase-2 `issue-*` branch strict isolation:
    #    ONLY `src/**`, `tests/**`, `scripts/**`, `nix/**`, `README.md`, `flake.nix`, `flake.lock`,
    #    and exact `specs/traceability.json` (exact `specs/traceability.json` already returned None above).
    if is_issue:
        if (
            rel_exact in ("src", "tests", "scripts", "nix", "README.md", "flake.nix", "flake.lock")
            or rel_exact.startswith(("src/", "tests/", "scripts/", "nix/"))
        ):
            return None
        return (
            f"Implementation Role Isolation: Modifying '{rel_exact}' is hard-denied on implementation branch '{branch}'. "
            "'issue-*' branches may ONLY modify 'src/**', 'tests/**', 'scripts/**', 'nix/**', 'README.md', "
            "'flake.nix', 'flake.lock', and exact 'specs/traceability.json' ('proofs/**', 'specs/**', 'docs/specs/**', "
            "and governance/build TCB paths are locked)."
        )

    # 6. Unrecognized branch prefixes
    if not (is_gov or is_spec or is_issue or is_proof):
        return (
            f"Unscoped Branch Lock: Branch '{branch}' does not match any valid role prefix "
            "('spec-*', 'issue-*', 'proof-*', or 'gov-*')."
        )

    return None


def normalize_macos_tmp_prefix(p: str) -> str:
    norm = os.path.normpath(p)
    for alias, real_pref in (("/tmp", "/private/tmp"), ("/var", "/private/var"), ("/etc", "/private/etc")):
        if norm == alias and os.path.islink(alias):
            return real_pref
        if norm.startswith(alias + "/") and os.path.islink(alias):
            return real_pref + norm[len(alias) :]
    return norm


def resolve_worktree_hits(
    raw_path: str,
    effective_cwd: str,
    worktrees: dict[str, str],
) -> list[tuple[str, str, str]]:
    if not raw_path or raw_path in ("-", "/dev/null", "/dev/stdout", "/dev/stderr", "__HEREDOC__"):
        return []
    p = os.path.expanduser(raw_path)
    abs_from_real_cwd = p if os.path.isabs(p) else os.path.join(effective_cwd, p)

    cand_fulls: list[str] = []
    real_p = os.path.realpath(abs_from_real_cwd)
    cand_fulls.append(real_p)

    lex_p = normalize_macos_tmp_prefix(abs_from_real_cwd)
    if lex_p not in cand_fulls:
        cand_fulls.append(lex_p)

    sorted_wts = sorted(worktrees.items(), key=lambda kv: len(kv[0]), reverse=True)
    hits: list[tuple[str, str, str]] = []
    for cf in cand_fulls:
        for wt_root, wt_branch in sorted_wts:
            if cf == wt_root:
                tup = (wt_root, wt_branch, "")
                if tup not in hits:
                    hits.append(tup)
                break
            if cf.startswith(wt_root + "/") or (
                sys.platform == "darwin" and cf.lower().startswith(wt_root.lower() + "/")
            ):
                rel = cf[len(wt_root) + 1 :]
                tup = (wt_root, wt_branch, rel)
                if tup not in hits:
                    hits.append(tup)
                break
    return hits


def enforce_path_allowed(raw_path: str, effective_cwd: str, worktrees: dict[str, str]) -> None:
    if not raw_path or raw_path in ("-", "/dev/null", "/dev/stdout", "/dev/stderr", "__HEREDOC__"):
        return
    if "__CMD_SUB__" in raw_path or re.search(r"\$[A-Za-z_{]", raw_path):
        deny_pre(f"Dynamic expansion or unresolved variable in target path `{raw_path}` is prohibited.")

    if any(g in raw_path for g in ("*", "?", "[")):
        p_exp = os.path.expanduser(raw_path)
        abs_pat = p_exp if os.path.isabs(p_exp) else os.path.join(effective_cwd, p_exp)
        first_glob = min(idx for idx, ch in enumerate(abs_pat) if ch in ("*", "?", "["))
        static_dir = abs_pat[:first_glob]
        if "/" in static_dir:
            static_parent = static_dir.rsplit("/", 1)[0] or "/"
        else:
            static_parent = effective_cwd
        for _, wt_br, rel_static in resolve_worktree_hits(static_parent, effective_cwd, worktrees):
            if rel_static:
                reason = check_repo_rel_write(rel_static, wt_br)
                if reason:
                    deny_pre(reason)
        try:
            matched = glob.glob(abs_pat, recursive=True, include_hidden=True)
        except TypeError:
            matched = glob.glob(abs_pat, recursive=True)
        for mp in matched:
            for _, wt_br, rel_m in resolve_worktree_hits(mp, effective_cwd, worktrees):
                reason = check_repo_rel_write(rel_m, wt_br)
                if reason:
                    deny_pre(reason)
        norm_pat = normalize_macos_tmp_prefix(abs_pat).lower()
        for wt_root, wt_br in worktrees.items():
            wt_low = wt_root.lower()
            for synth in (
                ".git",
                ".git/config",
                ".agents",
                ".agents/hooks.json",
                ".github",
                ".github/CODEOWNERS",
                "agents.md",
                "makefile",
                "gnumakefile",
                "lakefile.lean",
                "lakefile.toml",
                "lake-manifest.json",
                "lean-toolchain",
                "specs",
                "specs/protocol/basic.lean",
                "docs/specs",
                "src",
                "src/lib.rs",
                "proofs",
                "proofs/protocol/basicproofs.lean",
            ):
                if fnmatch.fnmatchcase(f"{wt_low}/{synth}", norm_pat):
                    reason = check_repo_rel_write(synth, wt_br)
                    if reason:
                        deny_pre(reason)
        return

    for _, wt_br, rel in resolve_worktree_hits(raw_path, effective_cwd, worktrees):
        reason = check_repo_rel_write(rel, wt_br)
        if reason:
            deny_pre(reason)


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
            raise LexError("Trailing backslash")

        if c == "$" and i + 1 < n and s[i + 1] == "'":
            in_word = True
            j = i + 2
            rc_list: list[str] = []
            while j < n and s[j] != "'":
                if s[j] == "\\" and j + 1 < n:
                    rc_list.append(s[j : j + 2])
                    j += 2
                else:
                    rc_list.append(s[j])
                    j += 1
            if j >= n:
                raise LexError("Unclosed $'...' quote")
            decoded = decode_ansi_c("".join(rc_list))
            if "\x00" in decoded or "\r" in decoded:
                raise LexError("Control char in ANSI-C string")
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
            dq: list[str] = []
            while j < n and s[j] != '"':
                if s[j] == "\\" and j + 1 < n and s[j + 1] == "\n":
                    j += 2
                elif s[j] == "\\" and j + 1 < n and s[j + 1] in ('"', "\\", "$", "`"):
                    dq.append(s[j + 1])
                    j += 2
                elif s[j] == "$" and j + 1 < n and s[j + 1] == "(":
                    inner, nxt = extract_balanced(s, j + 1, "(", ")")
                    if inner.startswith("(") and inner.endswith(")"):
                        scan_substitutions(inner[1:-1], subcommands)
                    else:
                        subcommands.append(inner)
                    dq.append("__CMD_SUB__")
                    j = nxt
                elif s[j] == "$" and j + 1 < n and s[j + 1] == "{":
                    inner, nxt = extract_balanced(s, j + 1, "{", "}")
                    scan_substitutions(inner, subcommands)
                    dq.append("${" + inner + "}")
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
                    dq.append("__CMD_SUB__")
                    j = k + 1
                else:
                    dq.append(s[j])
                    j += 1
            if j >= n:
                raise LexError("Unclosed double quote")
            buf.append("".join(dq))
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
                raise LexError("Unclosed backtick")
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
    def __init__(
        self,
        words: list[str],
        from_pipe: bool,
        input_files: list[str],
        write_targets: list[str],
        inline_inputs: list[str],
    ) -> None:
        self.words = words
        self.from_pipe = from_pipe
        self.input_files = input_files
        self.write_targets = write_targets
        self.inline_inputs = inline_inputs


def split_commands_full(tokens: list[tuple[str, str]]) -> list[SimpleCmd]:
    cmds: list[SimpleCmd] = []
    cur_words: list[str] = []
    cur_in_files: list[str] = []
    cur_writes: list[str] = []
    cur_inline: list[str] = []
    pending_hd_targets: list[SimpleCmd] = []
    from_pipe = False

    write_redir_ops = {">", ">>", ">|", "<>", "&>", "&>>"}
    all_redir_ops = {"<", ">", ">>", ">|", "<&", ">&", "<>", "&>", "&>>", "<<<", "<<", "<<-"}

    def emit_cmd() -> SimpleCmd | None:
        nonlocal cur_words, cur_in_files, cur_writes, cur_inline
        if cur_words or cur_in_files or cur_writes or cur_inline:
            sc = SimpleCmd(cur_words, from_pipe, cur_in_files, cur_writes, cur_inline)
            cmds.append(sc)
            cur_words = []
            cur_in_files = []
            cur_writes = []
            cur_inline = []
            return sc
        return None

    i = 0
    while i < len(tokens):
        ttype, tval = tokens[i]
        if ttype == "HEREDOC_BODY":
            if pending_hd_targets:
                pending_hd_targets.pop(0).inline_inputs.append(tval)
            else:
                cur_inline.append(tval)
            i += 1
            continue
        if ttype == "WORD" and tval in ("{", "}") and not cur_words and not cur_writes:
            i += 1
            continue
        if ttype == "WORD" and tval == "}" and (cur_words or cur_writes):
            emit_cmd()
            from_pipe = False
            i += 1
            continue
        if ttype == "OP":
            if tval in all_redir_ops:
                has_arg = i + 1 < len(tokens) and tokens[i + 1][0] == "WORD"
                arg_tok = tokens[i + 1][1] if has_arg else ""
                if tval in write_redir_ops:
                    cur_writes.append(arg_tok if arg_tok else "__EMPTY_REDIR__")
                if tval in ("<", "<>"):
                    if arg_tok and arg_tok != "__HEREDOC__":
                        cur_in_files.append(arg_tok)
                elif tval == "<<<":
                    cur_inline.append(arg_tok)
                elif tval in ("<<", "<<-"):
                    cur_inline.append("__PENDING_HD__")
                i += 2 if has_arg else 1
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
    return cmds


def expand_param_expr(expr: str, var_map: dict[str, str]) -> str:
    if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", expr):
        return var_map[expr] if expr in var_map else ("${" + expr + "}")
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
            out.append(var_map[vname] if vname in var_map else ("$" + vname))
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
) -> tuple[int, str, bool]:
    idx = 0
    n = len(words)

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
            return n, cmd_cwd, True
        break

    if idx < n and words[idx] == "export":
        for w in words[idx + 1 :]:
            m = ENV_ASSIGN_RE.match(w)
            if m:
                var_map[m.group(1)] = m.group(2)
        return n, cmd_cwd, True

    while idx < n:
        m = ENV_ASSIGN_RE.match(words[idx])
        if not m:
            break
        var_map[m.group(1)] = m.group(2)
        idx += 1

    while idx < n:
        raw_b = words[idx]
        if has_unresolved_or_glob(raw_b):
            deny_pre(f"Dynamic expansion or glob in command position (`{raw_b}`) is prohibited.")
        bname = os.path.basename(raw_b)

        if bname == "env":
            idx += 1
            while idx < n:
                ew = words[idx]
                if ew in ("-S", "--split-string") or ew.startswith(("-S", "--split-string=")):
                    deny_pre("`env -S` / `--split-string` command smuggling is prohibited.")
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
                    var_map[m.group(1)] = m.group(2)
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
            deny_pre("`script` pty wrapper is prohibited by TCB protection.")

        if bname in ("command", "builtin", "nohup", "setsid", "time"):
            idx += 1
            while idx < n and words[idx].startswith("-"):
                if words[idx] in ("-v", "-V"):
                    return n, cmd_cwd, True
                if words[idx] == "--":
                    idx += 1
                    break
                idx += 1
            continue

        break

    return idx, cmd_cwd, False


def decode_code_escapes(text: str) -> str:
    t = re.sub(r"\\x([0-9a-fA-F]{2})", lambda m: chr(int(m.group(1), 16)), text)
    t = re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m.group(1), 16)), t)
    t = re.sub(
        r"\\U([0-9a-fA-F]{8})",
        lambda m: chr(int(m.group(1), 16)) if int(m.group(1), 16) <= 0x10FFFF else m.group(0),
        t,
    )
    t = re.sub(r"\\([0-7]{1,3})", lambda m: chr(int(m.group(1), 8)), t)
    prev = None
    while prev != t:
        prev = t
        t = re.sub(r"""(['"])\s*(?:\+|\.)?\s*\1""", "", t)
    return t


def audit_interpreter_code(
    exe: str,
    code_and_args: list[str],
    effective_cwd: str,
    worktrees: dict[str, str],
    primary_branch: str,
) -> None:
    combined = "\n".join(code_and_args)
    decoded = decode_code_escapes(combined)
    low = decoded.lower()

    if re.search(
        r"(\[::-1\]|\b(b64decode|urlsafe_b64decode|fromhex|a2b_base64|atob|chr\s*\(|fromcharcode|reversed\s*\(|bytes\s*\(|bytearray\s*\(|memoryview\s*\(|codecs\.))",
        low,
    ):
        deny_pre(f"Obfuscated character/slice/bytes/base64 decoding inside `{exe}` command is prohibited by TCB protection.")

    cwd_entries_low: set[str] = set()
    if os.path.isdir(effective_cwd):
        try:
            cwd_entries_low = {e.lower() for e in os.listdir(effective_cwd)}
        except Exception:
            cwd_entries_low = set()

    def is_plausible_path(c: str) -> bool:
        if not c or any(ws in c for ws in ("\n", "\r", "\t")):
            return False
        cl = c.lower()
        if "/" in c or c.startswith(("~", ".")) or any(g in c for g in ("*", "?", "[")):
            return True
        if "." in c or cl in GOV_ROOT_FILES_LOWER or cl in {"specs", "proofs", "docs", "src", "tests", "scripts", "nix", "license"}:
            return True
        if cl in cwd_entries_low:
            return True
        return False

    candidates: set[str] = set()
    idx_ca = 0
    while idx_ca < len(code_and_args):
        item = code_and_args[idx_ca]
        dec_item = decode_code_escapes(item)
        if item in ("-c", "-e", "-E", "--eval") and idx_ca + 1 < len(code_and_args):
            nxt_dec = decode_code_escapes(code_and_args[idx_ca + 1])
            for m in re.finditer(r"""['"]([^'"\n]{1,256})['"]""", nxt_dec):
                if is_plausible_path(m.group(1)):
                    candidates.add(m.group(1))
            idx_ca += 2
            continue
        if not item.startswith("-") and "\n" not in item and len(item) <= 256:
            if not (exe in {"awk", "gawk", "mawk", "nawk"} and ("{" in dec_item or "}" in dec_item)):
                if is_plausible_path(dec_item):
                    candidates.add(dec_item)
        for m in re.finditer(r"""['"]([^'"\n]{1,256})['"]""", dec_item):
            if is_plausible_path(m.group(1)):
                candidates.add(m.group(1))
        idx_ca += 1

    for cand in candidates:
        if not ("__CMD_SUB__" in cand or re.search(r"\$[A-Za-z_{]", cand)):
            enforce_path_allowed(cand, effective_cwd, worktrees)

    segments_exact = set(re.findall(r"[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*", decoded))
    segments_low = {s.lower() for s in segments_exact}

    branches_to_check = set(worktrees.values()) | {primary_branch}
    for branch in branches_to_check:
        is_gov = branch.startswith("gov-")
        is_spec = branch.startswith("spec-")
        is_issue = branch.startswith("issue-")
        is_proof = branch.startswith("proof-")

        if ".git" in segments_low or "/.git" in low or ".git/" in low:
            deny_pre(f"`{exe}` invocation referencing '.git' internals is prohibited.")

        if not is_gov:
            for gov_tok in (
                ".agents",
                ".github",
                "agents.md",
                "makefile",
                "gnumakefile",
                "lakefile.lean",
                "lakefile.toml",
                "lake-manifest.json",
                "lean-toolchain",
            ):
                if gov_tok in segments_low or f"/{gov_tok}" in low or f"{gov_tok}/" in low:
                    deny_pre(
                        f"Governance TCB Lock: `{exe}` invocation referencing '{gov_tok}' is prohibited on branch '{branch}'."
                    )

        if not is_spec:
            has_specs_ref = (
                "specs" in segments_low
                or "docs/specs" in low
                or any(
                    s.startswith("specs/") or s.endswith((".lean", ".fst", ".fsti"))
                    for s in {c.lower() for c in candidates} | segments_low
                )
            )
            if has_specs_ref:
                all_low = {c.lower() for c in candidates} | segments_low
                other_spec = any(
                    (
                        s == "specs"
                        or (s.startswith("specs/") and s != "specs/traceability.json")
                        or s.endswith((".lean", ".fst", ".fsti"))
                        or "docs/specs" in s
                    )
                    for s in all_low
                )
                has_exact_trace = "specs/traceability.json" in decoded
                if not (is_issue or is_gov) or other_spec or not has_exact_trace:
                    deny_pre(
                        f"Trusted Specification Lock: `{exe}` invocation referencing specification paths is prohibited on branch '{branch}'."
                    )

        if is_spec:
            for forbidden_seg in (
                "src",
                "proofs",
                "scripts",
                "nix",
                "flake.nix",
                "flake.lock",
                "cargo.toml",
                "cargo.lock",
                "build.rs",
                "cmakelists.txt",
                "go.mod",
                "go.sum",
                "readme.md",
                "contributing.md",
            ):
                if forbidden_seg in segments_low or any(s.startswith(f"{forbidden_seg}/") for s in segments_low):
                    deny_pre(
                        f"Phase-1 Role Isolation: `{exe}` invocation referencing '{forbidden_seg}' is prohibited on spec branch '{branch}'."
                    )

        if is_proof:
            for forbidden_seg in (
                "src",
                "tests",
                "scripts",
                "nix",
                "flake.nix",
                "flake.lock",
                "docs",
                "readme.md",
                "contributing.md",
                "cargo.toml",
                "go.mod",
            ):
                if forbidden_seg in segments_low or any(s.startswith(f"{forbidden_seg}/") for s in segments_low):
                    deny_pre(
                        f"Prover Role Isolation: `{exe}` invocation referencing '{forbidden_seg}' is prohibited on proof branch '{branch}'."
                    )

        if is_issue:
            for forbidden_seg in ("proofs", "contributing.md"):
                if forbidden_seg in segments_low or any(s.startswith(f"{forbidden_seg}/") for s in segments_low):
                    deny_pre(
                        f"Implementation Role Isolation: `{exe}` invocation referencing '{forbidden_seg}' is prohibited on implementation branch '{branch}'."
                    )


def get_dirty_repo_paths(repo_dir: str) -> tuple[bool, list[str]]:
    rc, out_bytes, _ = run_git(
        repo_dir,
        ["-c", "core.quotePath=false", "status", "--porcelain=v1", "-z", "--untracked-files=all", "--ignore-submodules=none"],
        binary=True,
    )
    if rc != 0 or not isinstance(out_bytes, bytes):
        return False, []
    entries = out_bytes.split(b"\x00")
    paths: list[str] = []
    idx = 0
    while idx < len(entries):
        ent = entries[idx]
        if not ent or len(ent) < 4:
            idx += 1
            continue
        xy = ent[:2].decode("ascii", errors="replace")
        p1 = ent[3:].decode("utf-8", errors="replace")
        paths.append(p1)
        if "R" in xy or "C" in xy:
            if idx + 1 < len(entries) and entries[idx + 1]:
                paths.append(entries[idx + 1].decode("utf-8", errors="replace"))
            idx += 2
        else:
            idx += 1
    return True, paths


def get_committed_branch_paths(repo_dir: str) -> list[str]:
    """Return paths modified in commits ahead of local `main` (or `origin/main`) inside `repo_dir`."""
    base_sha = ""
    for candidate_ref in ("refs/heads/main", "refs/remotes/origin/main", "refs/heads/master", "refs/remotes/origin/master"):
        rc_r, r_out, _ = run_git(repo_dir, ["rev-parse", "--verify", "--quiet", f"{candidate_ref}^{{commit}}", "--"])
        if rc_r == 0 and isinstance(r_out, str) and r_out.strip():
            base_sha = r_out.strip()
            break
    if not base_sha:
        return []
    rc_mb, mb_out, _ = run_git(repo_dir, ["merge-base", base_sha, "HEAD"])
    if rc_mb != 0 or not isinstance(mb_out, str) or not mb_out.strip():
        return []
    mb = mb_out.strip()
    if mb == base_sha:
        rc_head, h_out, _ = run_git(repo_dir, ["rev-parse", "HEAD"])
        if rc_head == 0 and isinstance(h_out, str) and h_out.strip() == mb:
            return []

    paths: set[str] = set()
    rc_d, d_bytes, _ = run_git(
        repo_dir,
        ["-c", "core.quotePath=false", "diff", "--name-only", "-z", mb, "HEAD", "--"],
        binary=True,
    )
    if rc_d == 0 and isinstance(d_bytes, bytes):
        for item in d_bytes.split(b"\x00"):
            if item:
                paths.add(item.decode("utf-8", errors="replace"))

    rc_revs, revs_out, _ = run_git(repo_dir, ["rev-list", f"{mb}..HEAD", "--"])
    if rc_revs == 0 and isinstance(revs_out, str):
        for sha in revs_out.split():
            rc_dt, dt_bytes, _ = run_git(
                repo_dir,
                ["-c", "core.quotePath=false", "diff-tree", "--root", "--no-commit-id", "--name-only", "-r", "-z", "-m", sha, "--"],
                binary=True,
            )
            if rc_dt == 0 and isinstance(dt_bytes, bytes):
                for item in dt_bytes.split(b"\x00"):
                    if item:
                        paths.add(item.decode("utf-8", errors="replace"))
    return sorted(paths)


def strip_patch_prefix(raw_p: str, strip_n: int, apply_dir: str) -> str:
    parts = [seg for seg in raw_p.strip().split("/") if seg]
    stripped = parts[strip_n:] if strip_n <= len(parts) else []
    rel = "/".join(stripped)
    if apply_dir:
        return os.path.normpath(os.path.join(apply_dir, rel)).replace(os.sep, "/")
    return rel


def audit_git_tcb(
    args: list[str],
    effective_cwd: str,
    worktrees: dict[str, str],
    project_common_git: str,
) -> None:
    i = 0
    n = len(args)
    cand_dir = effective_cwd
    while i < n:
        tok = args[i]
        if tok == "--":
            i += 1
            break
        if not tok.startswith("-") or tok == "-":
            break
        if tok == "-C" and i + 1 < n:
            nxt = args[i + 1]
            cand_dir = nxt if os.path.isabs(nxt) else os.path.join(cand_dir, nxt)
            i += 2
            continue
        if tok.startswith("-C") and len(tok) > 2:
            nxt = tok[2:]
            cand_dir = nxt if os.path.isabs(nxt) else os.path.join(cand_dir, nxt)
            i += 1
            continue
        if tok in ("-c", "--git-dir", "--work-tree", "--namespace") and i + 1 < n:
            i += 2
            continue
        i += 1

    if i >= n:
        return
    subcmd = args[i]
    subargs = args[i + 1 :]

    if not os.path.isdir(cand_dir):
        return
    rc_c, c_out, _ = run_git(cand_dir, ["rev-parse", "--path-format=absolute", "--git-common-dir"])
    rc_t, t_out, _ = run_git(cand_dir, ["rev-parse", "--path-format=absolute", "--show-toplevel"])
    if rc_c != 0 or rc_t != 0 or not isinstance(c_out, str) or not isinstance(t_out, str):
        return
    if os.path.realpath(c_out.strip()) != project_common_git:
        return

    repo_here = os.path.realpath(t_out.strip())
    rc_b, b_out, _ = run_git(repo_here, ["rev-parse", "--abbrev-ref", "HEAD"])
    branch_here = b_out.strip() if rc_b == 0 and isinstance(b_out, str) else ""
    worktrees[repo_here] = branch_here

    if subcmd in ("apply", "am"):
        strip_n = 1
        apply_dir = ""
        patch_files: list[str] = []
        ai = 0
        after_dd = False
        while ai < len(subargs):
            sa = subargs[ai]
            if after_dd:
                patch_files.append(sa)
                ai += 1
                continue
            if sa == "--":
                after_dd = True
                ai += 1
                continue
            if sa == "-p" and ai + 1 < len(subargs) and subargs[ai + 1].isdigit():
                strip_n = int(subargs[ai + 1])
                ai += 2
                continue
            if sa.startswith("-p") and sa[2:].isdigit():
                strip_n = int(sa[2:])
                ai += 1
                continue
            if sa == "--directory" and ai + 1 < len(subargs):
                apply_dir = subargs[ai + 1]
                ai += 2
                continue
            if sa.startswith("--directory="):
                apply_dir = sa.split("=", 1)[1]
                ai += 1
                continue
            if sa.startswith("-"):
                ai += 1
                continue
            patch_files.append(sa)
            ai += 1

        if not patch_files:
            deny_pre(f"`git {subcmd}` reading from stdin is prohibited; pass an explicit patch file path.")
        for pf in patch_files:
            if pf == "-":
                deny_pre(f"`git {subcmd} -` reading from stdin is prohibited.")
            pf_abs = pf if os.path.isabs(pf) else os.path.join(cand_dir, pf)
            try:
                with open(pf_abs, "r", encoding="utf-8", errors="replace") as f:
                    ptext = f.read()
            except Exception:
                deny_pre(f"Cannot inspect `git {subcmd}` patch file '{pf}' (fail-closed).")
            for line in ptext.splitlines():
                if line.startswith(("+++ ", "--- ")):
                    raw_t = line[4:].split("\t", 1)[0].strip().strip('"')
                    if raw_t and raw_t != "/dev/null":
                        rel_p = strip_patch_prefix(raw_t, strip_n, apply_dir)
                        reason = check_repo_rel_write(rel_p, branch_here)
                        if reason:
                            deny_pre(f"`git {subcmd}` modifies locked path '{rel_p}': {reason}")
                elif line.startswith(("rename from ", "rename to ", "copy from ", "copy to ")):
                    raw_t = line.split(" ", 2)[2].strip().strip('"')
                    rel_p = os.path.normpath(os.path.join(apply_dir, raw_t)).replace(os.sep, "/") if apply_dir else raw_t
                    reason = check_repo_rel_write(rel_p, branch_here)
                    if reason:
                        deny_pre(f"`git {subcmd}` modifies locked path '{rel_p}': {reason}")
                elif line.startswith("diff --git "):
                    for m_dg in re.finditer(r'(?:"([ab]/[^"]+)"|([ab]/\S+))', line):
                        raw_t = m_dg.group(1) or m_dg.group(2)
                        rel_p = strip_patch_prefix(raw_t, strip_n, apply_dir)
                        reason = check_repo_rel_write(rel_p, branch_here)
                        if reason:
                            deny_pre(f"`git {subcmd}` modifies locked path '{rel_p}': {reason}")
        return

    # Local autonomous fast-forward merge gate onto `main` / `master`:
    # Allowed ONLY when `--ff-only` is present (with no non-ff override flags) and
    # every merged ref is a valid local `gov-*`, `spec-*`, `issue-*`, or `proof-*`
    # branch whose commits obey that branch tier's TCB write rules.
    if subcmd == "merge" and branch_here.lower() in ("main", "master"):
        if "--" in subargs:
            deny_pre(f"`git merge` with `--` path arguments on '{branch_here}' is prohibited.")
        has_ff_only = False
        allowed_main_merge_flags = {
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
        merge_refs: list[str] = []
        for sa in subargs:
            if sa == "--ff-only":
                has_ff_only = True
            elif sa.startswith("-"):
                if sa not in allowed_main_merge_flags:
                    deny_pre(
                        f"`git merge {sa}` on protected branch '{branch_here}' is prohibited; "
                        "only `--ff-only` fast-forward merges of verified scoped branches are permitted."
                    )
            else:
                merge_refs.append(sa)
        if not has_ff_only:
            deny_pre(
                f"Non-fast-forward `git merge` on protected branch '{branch_here}' is prohibited; "
                "pass `--ff-only` with a verified scoped branch ('gov-*', 'spec-*', 'issue-*', or 'proof-*')."
            )
        if not merge_refs:
            deny_pre(
                f"`git merge --ff-only` on '{branch_here}' requires an explicit scoped branch argument "
                "('gov-*', 'spec-*', 'issue-*', or 'proof-*')."
            )
        scoped_branch_re = re.compile(r"^(?:gov|spec|issue|proof)-[a-z0-9][a-z0-9._/-]*$", re.ASCII)
        for mref in merge_refs:
            norm_ref = mref[len("refs/heads/") :] if mref.startswith("refs/heads/") else mref
            if not scoped_branch_re.fullmatch(norm_ref):
                deny_pre(
                    f"`git merge --ff-only {mref}` onto '{branch_here}' is prohibited: "
                    f"'{mref}' is not a valid scoped branch ('gov-*', 'spec-*', 'issue-*', or 'proof-*')."
                )
            rc_v, _, _ = run_git(repo_here, ["rev-parse", "--verify", "--quiet", f"refs/heads/{norm_ref}^{{commit}}", "--"])
            if rc_v != 0:
                deny_pre(
                    f"`git merge --ff-only {mref}` failed verification: local branch 'refs/heads/{norm_ref}' does not exist."
                )
            checked_paths: set[str] = set()
            rc_d, d_bytes, _ = run_git(
                repo_here,
                ["-c", "core.quotePath=false", "diff", "--name-only", "-z", f"HEAD..refs/heads/{norm_ref}", "--"],
                binary=True,
            )
            if rc_d != 0 or not isinstance(d_bytes, bytes):
                deny_pre(f"Cannot verify TCB diff of `git merge --ff-only {mref}` (fail-closed).")
            for item in d_bytes.split(b"\x00"):
                if item:
                    checked_paths.add(item.decode("utf-8", errors="replace"))
            rc_rl, rl_out, _ = run_git(repo_here, ["rev-list", f"HEAD..refs/heads/{norm_ref}", "--"])
            if rc_rl == 0 and isinstance(rl_out, str):
                for sha in rl_out.split():
                    rc_dt, dt_bytes, _ = run_git(
                        repo_here,
                        ["-c", "core.quotePath=false", "diff-tree", "--root", "--no-commit-id", "--name-only", "-r", "-z", "-m", sha, "--"],
                        binary=True,
                    )
                    if rc_dt == 0 and isinstance(dt_bytes, bytes):
                        for item in dt_bytes.split(b"\x00"):
                            if item:
                                checked_paths.add(item.decode("utf-8", errors="replace"))
            for rp in sorted(checked_paths):
                reason = check_repo_rel_write(rp, norm_ref, check_git_dir=False)
                if reason:
                    deny_pre(
                        f"`git merge --ff-only {mref}` contains unauthorized path '{rp}' for branch '{norm_ref}': {reason}"
                    )
        return

    if subcmd in ("cherry-pick", "revert", "merge", "rebase", "pull"):
        revs = [a for a in subargs if not a.startswith("-") and a != "--"]
        if subcmd == "pull":
            deny_pre("`git pull` is prohibited; fetch and inspect commits explicitly.")
        for rev in revs:
            if ".." in rev:
                rc_d, d_bytes, _ = run_git(
                    repo_here,
                    ["-c", "core.quotePath=false", "diff", "--name-only", "-z", rev, "--"],
                    binary=True,
                )
            else:
                rc_d, d_bytes, _ = run_git(
                    repo_here,
                    ["-c", "core.quotePath=false", "diff-tree", "--root", "--no-commit-id", "--name-only", "-r", "-z", "-m", rev, "--"],
                    binary=True,
                )
                if rc_d != 0:
                    rc_d, d_bytes, _ = run_git(
                        repo_here,
                        ["-c", "core.quotePath=false", "diff", "--name-only", "-z", f"HEAD...{rev}", "--"],
                        binary=True,
                    )
            if rc_d != 0 or not isinstance(d_bytes, bytes):
                deny_pre(f"Cannot verify TCB impact of `git {subcmd} {rev}` (fail-closed).")
            for item in d_bytes.split(b"\x00"):
                if item:
                    rp = item.decode("utf-8", errors="replace")
                    reason = check_repo_rel_write(rp, branch_here)
                    if reason:
                        deny_pre(f"`git {subcmd}` touches locked path '{rp}': {reason}")
        return

    if subcmd == "switch":
        return

    if subcmd == "checkout":
        if "--" in subargs:
            dd_idx = subargs.index("--")
            for pa in subargs[dd_idx + 1 :]:
                enforce_path_allowed(pa, cand_dir, worktrees)
            return
        creating_br = False
        pos_co: list[str] = []
        ci = 0
        while ci < len(subargs):
            sa = subargs[ci]
            if sa in ("-b", "-B", "--orphan"):
                creating_br = True
                ci += 2
                continue
            if sa.startswith("-"):
                ci += 1
                continue
            pos_co.append(sa)
            ci += 1
        if creating_br:
            return
        if len(pos_co) == 1 and pos_co[0] not in (".", "./"):
            rc_ref, _, _ = run_git(repo_here, ["rev-parse", "--verify", "--quiet", f"{pos_co[0]}^{{commit}}", "--"])
            if rc_ref == 0:
                return
            enforce_path_allowed(pos_co[0], cand_dir, worktrees)
        elif len(pos_co) >= 2:
            for pa in pos_co[1:]:
                enforce_path_allowed(pa, cand_dir, worktrees)
        elif len(pos_co) == 1:
            enforce_path_allowed(pos_co[0], cand_dir, worktrees)
        return

    if subcmd in ("rm", "mv", "restore"):
        after_dd = False
        for sa in subargs:
            if sa == "--":
                after_dd = True
                continue
            if not after_dd and sa.startswith("-"):
                continue
            enforce_path_allowed(sa, cand_dir, worktrees)
        return

    if subcmd == "add":
        stage_all = False
        path_args: list[str] = []
        after_dd = False
        for sa in subargs:
            if sa == "--":
                after_dd = True
                continue
            if not after_dd and sa.startswith("-"):
                if sa in ("-A", "--all", "-u", "--update") or (
                    not sa.startswith("--") and any(c in sa[1:] for c in "Au")
                ):
                    stage_all = True
                continue
            path_args.append(sa)

        for pa in path_args:
            if pa in (".", "./") or os.path.realpath(os.path.join(cand_dir, pa)) == repo_here:
                stage_all = True
            else:
                enforce_path_allowed(pa, cand_dir, worktrees)

        if stage_all:
            ok_d, dirty_list = get_dirty_repo_paths(repo_here)
            if not ok_d:
                deny_pre("Cannot inspect repository status during `git add` (fail-closed).")
            for dp in dirty_list:
                reason = check_repo_rel_write(dp, branch_here)
                if reason:
                    deny_pre(f"Cannot stage unauthorized modification '{dp}': {reason}")
        return

    if subcmd == "commit":
        rc_st, staged_bytes, _ = run_git(
            repo_here,
            ["-c", "core.quotePath=false", "diff", "--cached", "--name-only", "-z"],
            binary=True,
        )
        if rc_st != 0 or not isinstance(staged_bytes, bytes):
            deny_pre("Cannot inspect staged index before `git commit` (fail-closed).")
        for item in staged_bytes.split(b"\x00"):
            if item:
                sp = item.decode("utf-8", errors="replace")
                reason = check_repo_rel_write(sp, branch_here)
                if reason:
                    deny_pre(f"Cannot commit staged modification to locked path '{sp}': {reason}")

        has_all_flag = any(
            sa in ("-a", "--all")
            or (sa.startswith("-") and not sa.startswith("--") and "a" in sa[1:].split("m")[0].split("F")[0])
            for sa in subargs
        )
        if has_all_flag:
            rc_df, diff_bytes, _ = run_git(
                repo_here,
                ["-c", "core.quotePath=false", "diff", "--name-only", "-z"],
                binary=True,
            )
            if rc_df != 0 or not isinstance(diff_bytes, bytes):
                deny_pre("Cannot inspect working-tree diff before `git commit -a` (fail-closed).")
            for item in diff_bytes.split(b"\x00"):
                if item:
                    dp = item.decode("utf-8", errors="replace")
                    reason = check_repo_rel_write(dp, branch_here)
                    if reason:
                        deny_pre(f"Cannot commit modification to locked path '{dp}': {reason}")

        ci = 0
        after_dd = False
        while ci < len(subargs):
            sa = subargs[ci]
            if after_dd:
                enforce_path_allowed(sa, cand_dir, worktrees)
                ci += 1
                continue
            if sa == "--":
                after_dd = True
                ci += 1
                continue
            if sa in ("-m", "--message", "-F", "--file", "--author", "--date", "--cleanup") and ci + 1 < len(subargs):
                ci += 2
                continue
            if sa.startswith("-") and not sa.startswith("--") and len(sa) > 1:
                shorts = sa[1:]
                if ("m" in shorts and shorts.endswith("m")) or ("F" in shorts and shorts.endswith("F")):
                    ci += 2
                    continue
                ci += 1
                continue
            if sa.startswith("-"):
                ci += 1
                continue
            enforce_path_allowed(sa, cand_dir, worktrees)
            ci += 1


def audit_shell_command(
    cmd_str: str,
    start_cwd: str,
    worktrees: dict[str, str],
    project_root: str,
    project_common_git: str,
    primary_branch: str,
    depth: int = 0,
) -> None:
    if depth > 8:
        deny_pre("Excessive nested command depth in run_command (fail-closed).")
    if "\x00" in cmd_str or "\r" in cmd_str:
        deny_pre("Control characters (NUL/CR) in CommandLine are prohibited.")

    subcommands: list[str] = []
    try:
        tokens = lex_full_shell(cmd_str, subcommands)
    except LexError as exc:
        deny_pre(f"Rejected malformed or obfuscated shell syntax: {exc}")

    scmds = split_commands_full(tokens)
    effective_cwd = start_cwd
    var_map: dict[str, str] = {}
    trusted_scripts_dir = os.path.join(project_root, ".agents", "scripts")

    for sc in scmds:
        for wt_target in sc.write_targets:
            if wt_target == "__EMPTY_REDIR__":
                deny_pre("Empty output redirection target is prohibited.")
            exp_wt = expand_vars(wt_target, var_map)
            enforce_path_allowed(exp_wt, effective_cwd, worktrees)

        words = [expand_vars(w, var_map) for w in sc.words]
        in_files = [expand_vars(f, var_map) for f in sc.input_files]
        inline_ins = list(sc.inline_inputs)

        if not words:
            continue

        idx, cmd_cwd, skip_cmd = unwrap_wrappers_and_keywords(words, effective_cwd, var_map)
        if skip_cmd or idx >= len(words):
            continue

        exe_raw = words[idx]
        exe = os.path.basename(exe_raw)
        cmd_args = words[idx + 1 :]

        if exe in ("cd", "pushd"):
            dest_d = cmd_args[0] if cmd_args else os.path.expanduser("~")
            if has_unresolved_or_glob(dest_d):
                deny_pre(f"Dynamic or wildcard `cd {dest_d}` directory switching is prohibited.")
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
                    deny_pre(f"Invalid or dynamic `{exe}` target is prohibited.")
                sf = cmd_args[0]
                sf_abs = sf if os.path.isabs(sf) else os.path.join(cmd_cwd, sf)
                try:
                    with open(sf_abs, "r", encoding="utf-8", errors="replace") as f:
                        stext = f.read()
                except Exception:
                    deny_pre(f"Cannot inspect sourced script '{sf}' (fail-closed).")
                audit_shell_command(stext, cmd_cwd, worktrees, project_root, project_common_git, primary_branch, depth + 1)
            else:
                joined_ev = " ".join(cmd_args)
                if "__CMD_SUB__" in joined_ev or re.search(r"\$[A-Za-z_{]", joined_ev):
                    deny_pre("`eval` with dynamic substitution is prohibited.")
                audit_shell_command(joined_ev, cmd_cwd, worktrees, project_root, project_common_git, primary_branch, depth + 1)
            continue

        if exe == "xargs":
            xargs_forbidden = (
                DIRECT_MUTATORS_ALL_ARGS
                | DEST_MUTATORS
                | INTERPRETER_BINARIES
                | SHELL_BINARIES
                | {
                    "ln",
                    "sed",
                    "gsed",
                    "awk",
                    "gawk",
                    "mawk",
                    "nawk",
                    "dd",
                    "git",
                    "gh",
                    "tar",
                    "bsdtar",
                    "gtar",
                    "unzip",
                    "find",
                    "make",
                    "gmake",
                    "bmake",
                    "uniq",
                    "split",
                    "csplit",
                    "curl",
                    "wget",
                }
            )
            for xa in cmd_args:
                x_exe = os.path.basename(xa)
                if x_exe in xargs_forbidden or ("/" in xa and not xa.startswith("-")):
                    deny_pre(f"`xargs` invoking mutating or scripting tool `{xa}` is prohibited.")
            continue

        if exe == "find":
            roots: list[str] = []
            for a in cmd_args:
                if a.startswith("-") or a in ("!", "(", ")", ",", ";", "+"):
                    break
                roots.append(a)
            if not roots:
                roots = ["."]

            fi = 0
            while fi < len(cmd_args):
                fa = cmd_args[fi]
                if fa == "-delete":
                    for r in roots:
                        r_real = os.path.realpath(r if os.path.isabs(r) else os.path.join(cmd_cwd, r))
                        if r in (".", "./") or r_real in worktrees:
                            deny_pre("`find -delete` across repository root is prohibited by TCB protection.")
                        enforce_path_allowed(r, cmd_cwd, worktrees)
                    fi += 1
                    continue
                if fa in ("-fprint", "-fprint0", "-fls") and fi + 1 < len(cmd_args):
                    enforce_path_allowed(cmd_args[fi + 1], cmd_cwd, worktrees)
                    fi += 2
                    continue
                if fa == "-fprintf" and fi + 1 < len(cmd_args):
                    enforce_path_allowed(cmd_args[fi + 1], cmd_cwd, worktrees)
                    fi += 3
                    continue
                if fa in ("-exec", "-execdir", "-ok", "-okdir"):
                    fj = fi + 1
                    while fj < len(cmd_args) and cmd_args[fj] not in (";", "+"):
                        fj += 1
                    exec_slice = cmd_args[fi + 1 : fj]
                    if not exec_slice:
                        deny_pre(f"Malformed `find {fa}` without command arguments.")
                    rebuilt = shlex.join("./__FIND_ITEM__" if t == "{}" else t for t in exec_slice)
                    audit_shell_command(
                        rebuilt,
                        cmd_cwd,
                        worktrees,
                        project_root,
                        project_common_git,
                        primary_branch,
                        depth + 1,
                    )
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
                if os.path.basename(cmk_real) != "Makefile" or os.path.dirname(cmk_real) not in worktrees:
                    deny_pre(f"Custom makefile `{exe} -f {cmk}` is prohibited; use repository `Makefile` only.")
            continue

        if exe in SHELL_BINARIES:
            if sc.from_pipe:
                deny_pre(f"Piping commands into `{exe}` is prohibited.")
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
                        sub_s = cmd_args[si + 1]
                        if "__CMD_SUB__" in sub_s:
                            deny_pre(f"`{exe} -c` with dynamic command substitution is prohibited.")
                        audit_shell_command(sub_s, cmd_cwd, worktrees, project_root, project_common_git, primary_branch, depth + 1)
                    break
            if not has_c:
                for sf in [a for a in cmd_args if not a.startswith("-")] + in_files:
                    if has_unresolved_or_glob(sf):
                        deny_pre(f"Dynamic script path `{sf}` passed to `{exe}` is prohibited.")
                    sf_real = os.path.realpath(sf if os.path.isabs(sf) else os.path.join(cmd_cwd, sf))
                    if sf_real.startswith(trusted_scripts_dir + "/"):
                        continue
                    try:
                        with open(sf_real, "r", encoding="utf-8", errors="replace") as f:
                            stext = f.read()
                    except Exception:
                        deny_pre(f"Cannot inspect shell script '{sf}' prior to execution (fail-closed).")
                    audit_shell_command(stext, cmd_cwd, worktrees, project_root, project_common_git, primary_branch, depth + 1)
                for btext in inline_ins:
                    audit_shell_command(btext, cmd_cwd, worktrees, project_root, project_common_git, primary_branch, depth + 1)
            continue

        if exe in INTERPRETER_BINARIES or exe.startswith(("python3.", "python2.", "perl5", "ruby3", "node")):
            if sc.from_pipe and not cmd_args:
                deny_pre(f"Piping arbitrary code into `{exe}` is prohibited by TCB protection.")
            code_blobs = list(cmd_args) + list(inline_ins)
            for ca in [a for a in cmd_args if not a.startswith("-")] + in_files:
                cand_script = ca if os.path.isabs(ca) else os.path.join(cmd_cwd, ca)
                if os.path.isfile(cand_script) or ca in in_files:
                    try:
                        with open(cand_script, "r", encoding="utf-8", errors="replace") as sf:
                            code_blobs.append(sf.read())
                    except Exception:
                        deny_pre(f"Cannot inspect `{exe}` script '{ca}' (fail-closed).")
            if exe.startswith(("perl", "ruby")) and any(
                a.startswith("-i") or (a.startswith("-") and not a.startswith("--") and "i" in a[1:])
                for a in cmd_args
            ):
                for ca in cmd_args:
                    if not ca.startswith("-"):
                        enforce_path_allowed(ca, cmd_cwd, worktrees)
            audit_interpreter_code(exe, code_blobs, cmd_cwd, worktrees, primary_branch)
            continue

        if exe in ("sed", "gsed"):
            in_place = any(
                a == "--in-place"
                or a.startswith("--in-place=")
                or (a.startswith("-") and not a.startswith("--") and "i" in a[1:])
                for a in cmd_args
            )
            sed_scripts = list(cmd_args) + list(inline_ins)
            si = 0
            while si < len(cmd_args):
                sa = cmd_args[si]
                sf_path: str | None = None
                if sa in ("-f", "--file") and si + 1 < len(cmd_args):
                    sf_path = cmd_args[si + 1]
                    si += 2
                elif sa.startswith("--file="):
                    sf_path = sa.split("=", 1)[1]
                    si += 1
                elif sa.startswith("-") and not sa.startswith("--") and "f" in sa[1:]:
                    idx_f = sa[1:].index("f")
                    rest_f = sa[1:][idx_f + 1 :]
                    if rest_f:
                        sf_path = rest_f
                        si += 1
                    elif si + 1 < len(cmd_args):
                        sf_path = cmd_args[si + 1]
                        si += 2
                    else:
                        si += 1
                else:
                    si += 1
                if sf_path is not None:
                    sf_abs = sf_path if os.path.isabs(sf_path) else os.path.join(cmd_cwd, sf_path)
                    try:
                        with open(sf_abs, "r", encoding="utf-8", errors="replace") as f:
                            sed_scripts.append(f.read())
                    except Exception:
                        deny_pre(f"Cannot inspect `sed -f` script file '{sf_path}' (fail-closed).")

            if in_place:
                for ca in cmd_args:
                    if not ca.startswith("-"):
                        enforce_path_allowed(ca, cmd_cwd, worktrees)
            for ca in sed_scripts:
                for m_w in re.finditer(r"(?:^|[;\s\}])[wW]\s*([^\s;\}]+)", ca):
                    enforce_path_allowed(m_w.group(1), cmd_cwd, worktrees)
                for m_sw in re.finditer(r"s([^\w\s])(?:\\.|(?!\1).)*\1(?:\\.|(?!\1).)*\1[0-9gIimMpP]*[wW]\s*([^\s;\}]+)", ca):
                    enforce_path_allowed(m_sw.group(2), cmd_cwd, worktrees)
                if (
                    re.search(r"(?:^|[;\s\}])e(?:\s|$|;)", ca)
                    or re.search(r"s([^\w\s])(?:\\.|(?!\1).)*\1(?:\\.|(?!\1).)*\1[0-9gIimMpP]*e\b", ca)
                ):
                    deny_pre("GNU `sed` `e` command-execution modifier is prohibited by TCB protection.")
            continue

        if exe == "uniq":
            pos_u: list[str] = []
            ui = 0
            after_dd = False
            while ui < len(cmd_args):
                ua = cmd_args[ui]
                if after_dd:
                    pos_u.append(ua)
                    ui += 1
                    continue
                if ua == "--":
                    after_dd = True
                    ui += 1
                    continue
                if ua in ("-f", "-s", "-w", "--skip-fields", "--skip-chars", "--check-chars") and ui + 1 < len(cmd_args):
                    ui += 2
                    continue
                if ua.startswith("-"):
                    ui += 1
                    continue
                pos_u.append(ua)
                ui += 1
            if len(pos_u) >= 2:
                enforce_path_allowed(pos_u[1], cmd_cwd, worktrees)
            continue

        if exe == "split":
            pos_sp: list[str] = []
            spi = 0
            after_dd = False
            while spi < len(cmd_args):
                spa = cmd_args[spi]
                if after_dd:
                    pos_sp.append(spa)
                    spi += 1
                    continue
                if spa == "--":
                    after_dd = True
                    spi += 1
                    continue
                if spa in ("-a", "-b", "-C", "-l", "-n", "--Filter", "--additional-suffix") and spi + 1 < len(cmd_args):
                    spi += 2
                    continue
                if spa.startswith("--filter"):
                    deny_pre("`split --filter` shell execution is prohibited by TCB protection.")
                if spa.startswith("-"):
                    spi += 1
                    continue
                pos_sp.append(spa)
                spi += 1
            if len(pos_sp) >= 2:
                pref = pos_sp[1]
                enforce_path_allowed(pref + "aa", cmd_cwd, worktrees)
                enforce_path_allowed(os.path.dirname(pref) or ".", cmd_cwd, worktrees)
            else:
                enforce_path_allowed(os.path.join(cmd_cwd, "xaa"), cmd_cwd, worktrees)
            continue

        if exe == "csplit":
            cs_pref = os.path.join(cmd_cwd, "xx00")
            for csi, csa in enumerate(cmd_args):
                if csa in ("-f", "--prefix") and csi + 1 < len(cmd_args):
                    cs_pref = cmd_args[csi + 1] + "00"
                elif csa.startswith("--prefix="):
                    cs_pref = csa.split("=", 1)[1] + "00"
            enforce_path_allowed(cs_pref, cmd_cwd, worktrees)
            continue

        if exe in ("awk", "gawk", "mawk", "nawk"):
            in_place = any(a in ("-i", "inplace") for a in cmd_args)
            if in_place:
                for ca in cmd_args:
                    if not ca.startswith("-"):
                        enforce_path_allowed(ca, cmd_cwd, worktrees)
            awk_blobs = list(cmd_args) + list(inline_ins)
            if any("system(" in b or "system (" in b for b in awk_blobs):
                deny_pre("`awk system(...)` shell execution is prohibited by TCB protection.")
            audit_interpreter_code(exe, awk_blobs, cmd_cwd, worktrees, primary_branch)
            continue

        if exe == "ln":
            is_symbolic = any(
                a in ("-s", "--symbolic") or (a.startswith("-") and not a.startswith("--") and "s" in a[1:])
                for a in cmd_args
            )
            target_dir: str | None = None
            pos_ln: list[str] = []
            after_dd = False
            li = 0
            while li < len(cmd_args):
                la = cmd_args[li]
                if after_dd:
                    pos_ln.append(la)
                    li += 1
                    continue
                if la == "--":
                    after_dd = True
                    li += 1
                    continue
                if la in ("-t", "--target-directory") and li + 1 < len(cmd_args):
                    target_dir = cmd_args[li + 1]
                    li += 2
                    continue
                if la.startswith("--target-directory="):
                    target_dir = la.split("=", 1)[1]
                    li += 1
                    continue
                if la.startswith("-"):
                    li += 1
                    continue
                pos_ln.append(la)
                li += 1

            if target_dir is not None:
                enforce_path_allowed(target_dir, cmd_cwd, worktrees)
                dest_hits = resolve_worktree_hits(target_dir, cmd_cwd, worktrees)
                link_parent = os.path.realpath(
                    target_dir if os.path.isabs(target_dir) else os.path.join(cmd_cwd, target_dir)
                )
                for src_t in pos_ln:
                    enforce_path_allowed(os.path.join(link_parent, os.path.basename(src_t)), cmd_cwd, worktrees)
                    if is_symbolic and not dest_hits:
                        for _, _, rel_s in resolve_worktree_hits(src_t, link_parent, worktrees) + resolve_worktree_hits(src_t, cmd_cwd, worktrees):
                            if is_tcb_rel_path(rel_s):
                                deny_pre(f"Creating symbolic link targeting TCB path '{rel_s}' is prohibited.")
                    else:
                        enforce_path_allowed(src_t, link_parent, worktrees)
                        enforce_path_allowed(src_t, cmd_cwd, worktrees)
            elif len(pos_ln) >= 2:
                dest_l = pos_ln[-1]
                enforce_path_allowed(dest_l, cmd_cwd, worktrees)
                dest_hits = resolve_worktree_hits(dest_l, cmd_cwd, worktrees)
                dest_abs = dest_l if os.path.isabs(dest_l) else os.path.join(cmd_cwd, dest_l)
                link_parent = dest_abs if os.path.isdir(dest_abs) else os.path.dirname(dest_abs)
                for src_t in pos_ln[:-1]:
                    if is_symbolic and not dest_hits:
                        for _, _, rel_s in resolve_worktree_hits(src_t, link_parent, worktrees) + resolve_worktree_hits(src_t, cmd_cwd, worktrees):
                            if is_tcb_rel_path(rel_s):
                                deny_pre(f"Creating symbolic link targeting TCB path '{rel_s}' is prohibited.")
                    else:
                        enforce_path_allowed(src_t, link_parent, worktrees)
                        enforce_path_allowed(src_t, cmd_cwd, worktrees)
            elif len(pos_ln) == 1:
                src_t = pos_ln[0]
                implicit_link = os.path.join(cmd_cwd, os.path.basename(src_t.rstrip("/")))
                enforce_path_allowed(implicit_link, cmd_cwd, worktrees)
                enforce_path_allowed(src_t, cmd_cwd, worktrees)
            continue

        if exe == "dd":
            for da in cmd_args:
                if da.startswith("of="):
                    enforce_path_allowed(da[3:], cmd_cwd, worktrees)
            continue

        if exe in DEST_MUTATORS:
            target_dir = None
            pos_cp: list[str] = []
            after_dd = False
            ci = 0
            while ci < len(cmd_args):
                ca = cmd_args[ci]
                if after_dd:
                    pos_cp.append(ca)
                    ci += 1
                    continue
                if ca == "--":
                    after_dd = True
                    ci += 1
                    continue
                if ca in ("-t", "--target-directory") and ci + 1 < len(cmd_args):
                    target_dir = cmd_args[ci + 1]
                    ci += 2
                    continue
                if ca.startswith("--target-directory="):
                    target_dir = ca.split("=", 1)[1]
                    ci += 1
                    continue
                if ca in ("-S", "--suffix") and ci + 1 < len(cmd_args):
                    ci += 2
                    continue
                if ca.startswith("-"):
                    ci += 1
                    continue
                pos_cp.append(ca)
                ci += 1

            if target_dir is not None:
                enforce_path_allowed(target_dir, cmd_cwd, worktrees)
                for s_item in pos_cp:
                    enforce_path_allowed(os.path.join(target_dir, os.path.basename(s_item.rstrip("/"))), cmd_cwd, worktrees)
            elif len(pos_cp) >= 2:
                dest_p = pos_cp[-1]
                enforce_path_allowed(dest_p, cmd_cwd, worktrees)
                dest_abs = dest_p if os.path.isabs(dest_p) else os.path.join(cmd_cwd, dest_p)
                if os.path.isdir(dest_abs):
                    for s_item in pos_cp[:-1]:
                        enforce_path_allowed(
                            os.path.join(dest_p, os.path.basename(s_item.rstrip("/"))),
                            cmd_cwd,
                            worktrees,
                        )
            continue

        if exe in DIRECT_MUTATORS_ALL_ARGS:
            if exe in {"gzip", "gunzip", "bzip2", "bunzip2", "xz", "unxz", "lzma", "zstd", "unzstd"}:
                if any(a in ("-c", "--stdout", "--to-stdout") or (a.startswith("-") and not a.startswith("--") and "c" in a[1:]) for a in cmd_args):
                    continue
            after_dd = False
            mi = 0
            while mi < len(cmd_args):
                ma = cmd_args[mi]
                if after_dd:
                    enforce_path_allowed(ma, cmd_cwd, worktrees)
                    mi += 1
                    continue
                if ma == "--":
                    after_dd = True
                    mi += 1
                    continue
                if exe == "patch" and ma in ("-i", "--input", "-r", "--reject-file", "-o", "--output") and mi + 1 < len(cmd_args):
                    if ma in ("-r", "--reject-file", "-o", "--output"):
                        enforce_path_allowed(cmd_args[mi + 1], cmd_cwd, worktrees)
                    mi += 2
                    continue
                if ma.startswith("-"):
                    mi += 1
                    continue
                enforce_path_allowed(ma, cmd_cwd, worktrees)
                mi += 1
            continue

        if exe in ("tar", "bsdtar", "gtar"):
            if any(
                a in ("-P", "--absolute-names", "--absolute-paths")
                or (a.startswith("-") and not a.startswith("--") and "P" in a[1:])
                or (not a.startswith("-") and cmd_args.index(a) == 0 and "P" in a)
                for a in cmd_args
            ):
                deny_pre("`tar -P` / `--absolute-names` is prohibited by TCB protection.")
            extracting = any(
                a in ("-x", "--extract", "--get")
                or (a.startswith("-") and not a.startswith("--") and "x" in a[1:])
                or (not a.startswith("-") and cmd_args.index(a) == 0 and "x" in a)
                for a in cmd_args
            )
            if extracting:
                ext_dir = cmd_cwd
                for ti, ta in enumerate(cmd_args):
                    if ta in ("-C", "--directory") and ti + 1 < len(cmd_args):
                        d = cmd_args[ti + 1]
                        ext_dir = d if os.path.isabs(d) else os.path.join(cmd_cwd, d)
                    elif ta.startswith("--directory="):
                        d = ta.split("=", 1)[1]
                        ext_dir = d if os.path.isabs(d) else os.path.join(cmd_cwd, d)
                if os.path.realpath(ext_dir) in worktrees:
                    deny_pre("Extracting tar archives directly into a repository worktree root is prohibited by TCB protection.")
                enforce_path_allowed(ext_dir, cmd_cwd, worktrees)
            continue

        if exe == "curl":
            remote_name = any(
                a in ("-O", "--remote-name", "--remote-name-all", "-J", "--remote-header-name")
                or (a.startswith("-") and not a.startswith("--") and ("O" in a[1:] or "J" in a[1:]))
                for a in cmd_args
            )
            if remote_name:
                enforce_path_allowed(os.path.join(cmd_cwd, "__curl_remote_file__"), cmd_cwd, worktrees)
                for ca in cmd_args:
                    if "://" in ca:
                        b_url = os.path.basename(ca.split("?", 1)[0].rstrip("/"))
                        if b_url:
                            enforce_path_allowed(os.path.join(cmd_cwd, b_url), cmd_cwd, worktrees)

        if exe == "unzip":
            ext_dir = cmd_cwd
            for ui, ua in enumerate(cmd_args):
                if ua == "-d" and ui + 1 < len(cmd_args):
                    d = cmd_args[ui + 1]
                    ext_dir = d if os.path.isabs(d) else os.path.join(cmd_cwd, d)
            if os.path.realpath(ext_dir) in worktrees:
                deny_pre("Extracting zip archives directly into a repository worktree root is prohibited by TCB protection.")
            enforce_path_allowed(ext_dir, cmd_cwd, worktrees)
            continue

        if exe == "git":
            audit_git_tcb(cmd_args, cmd_cwd, worktrees, project_common_git)
            continue

        if "/" in exe_raw:
            exe_abs = exe_raw if os.path.isabs(exe_raw) else os.path.join(cmd_cwd, exe_raw)
            exe_real = os.path.realpath(exe_abs)
            exe_dir = os.path.dirname(exe_real)
            if not exe_real.startswith(trusted_scripts_dir + "/") and exe_dir not in SYSTEM_BIN_DIRS:
                if not os.path.isfile(exe_real):
                    deny_pre(f"Executing unverified or not-yet-existing path '{exe_raw}' in a command chain is prohibited.")
                try:
                    with open(exe_real, "rb") as ef:
                        head_bytes = ef.read(65536)
                except Exception:
                    deny_pre(f"Cannot inspect executable '{exe_raw}' (fail-closed).")
                if b"\x00" not in head_bytes:
                    stext = head_bytes.decode("utf-8", errors="replace")
                    first_ln = stext.splitlines()[0] if stext else ""
                    if any(ip in first_ln for ip in ("python", "perl", "ruby", "node")):
                        audit_interpreter_code(exe, [stext] + cmd_args, cmd_cwd, worktrees, primary_branch)
                    else:
                        audit_shell_command(stext, cmd_cwd, worktrees, project_root, project_common_git, primary_branch, depth + 1)

        if exe not in {"grep", "egrep", "fgrep", "rg", "ripgrep", "ag", "ack"}:
            gi = 0
            while gi < len(cmd_args):
                ga = cmd_args[gi]
                if ga in ("-o", "--output", "--out-dir") and gi + 1 < len(cmd_args):
                    enforce_path_allowed(cmd_args[gi + 1], cmd_cwd, worktrees)
                    gi += 2
                    continue
                if ga.startswith(("--output=", "--out-dir=", "--output-document=")):
                    enforce_path_allowed(ga.split("=", 1)[1], cmd_cwd, worktrees)
                    gi += 1
                    continue
                if exe == "wget" and ga == "-O" and gi + 1 < len(cmd_args):
                    enforce_path_allowed(cmd_args[gi + 1], cmd_cwd, worktrees)
                    gi += 2
                    continue
                gi += 1

    for sub in subcommands:
        audit_shell_command(sub, effective_cwd, worktrees, project_root, project_common_git, primary_branch, depth + 1)


with os.fdopen(3, "rb") as _stdin_f:
    raw = _stdin_f.read()
if not raw or not raw.strip():
    deny_pre("Empty hook payload on stdin (fail-closed).")

try:
    payload = json.loads(raw.decode("utf-8", errors="strict"))
except Exception:
    if b"PostToolUse" in raw:
        finish_post(False, "Malformed JSON payload on stdin (fail-closed).")
    deny_pre("Malformed JSON payload on stdin (fail-closed).")

if not isinstance(payload, dict):
    deny_pre("Hook payload must be a JSON object (fail-closed).")

hook_event = payload.get("hookEventName", "PreToolUse")
if hook_event is None:
    hook_event = "PreToolUse"
if not isinstance(hook_event, str):
    deny_pre("Invalid hookEventName in hook payload (fail-closed).")

if event_file:
    with open(event_file, "w", encoding="utf-8") as ef:
        ef.write(hook_event)

is_post = hook_event == "PostToolUse"


def fail_event(reason: str) -> None:
    if is_post:
        finish_post(False, reason)
    else:
        deny_pre(reason)


project_root = os.path.realpath(
    os.path.join(os.path.dirname(os.path.realpath(script_path)), "..", "..")
)

rc_top, top_out, _ = run_git(project_root, ["rev-parse", "--path-format=absolute", "--show-toplevel"])
rc_com, com_out, _ = run_git(project_root, ["rev-parse", "--path-format=absolute", "--git-common-dir"])
project_toplevel = os.path.realpath(top_out.strip()) if rc_top == 0 and isinstance(top_out, str) and top_out.strip() else ""
project_common_git = os.path.realpath(com_out.strip()) if rc_com == 0 and isinstance(com_out, str) and com_out.strip() else ""

if not project_common_git or project_toplevel != project_root:
    fail_event(f"Repository '{project_root}' is missing a valid .git directory (fail-closed).")


def get_branch(repo_p: str) -> str:
    rc_b, b_out, _ = run_git(repo_p, ["rev-parse", "--abbrev-ref", "HEAD"])
    return b_out.strip() if rc_b == 0 and isinstance(b_out, str) else ""


worktrees: dict[str, str] = {project_root: get_branch(project_root)}
rc_wt, wt_bytes, _ = run_git(project_root, ["worktree", "list", "--porcelain", "-z"], binary=True)
if rc_wt == 0 and isinstance(wt_bytes, bytes):
    for item in wt_bytes.split(b"\x00"):
        if item.startswith(b"worktree "):
            wt_p = item[len(b"worktree ") :].decode("utf-8", errors="replace")
            if os.path.isdir(wt_p):
                wt_real = os.path.realpath(wt_p)
                worktrees[wt_real] = get_branch(wt_real)

primary_repo = project_root
cwd_raw = payload.get("cwd")
effective_cwd = project_root
if isinstance(cwd_raw, str) and cwd_raw.strip():
    effective_cwd = os.path.realpath(cwd_raw)
    if os.path.isdir(effective_cwd):
        rc_cc, cc_out, _ = run_git(effective_cwd, ["rev-parse", "--path-format=absolute", "--git-common-dir"])
        rc_ct, ct_out, _ = run_git(effective_cwd, ["rev-parse", "--path-format=absolute", "--show-toplevel"])
        if rc_cc == 0 and rc_ct == 0 and isinstance(cc_out, str) and isinstance(ct_out, str):
            if os.path.realpath(cc_out.strip()) == project_common_git and ct_out.strip():
                primary_repo = os.path.realpath(ct_out.strip())
                worktrees[primary_repo] = get_branch(primary_repo)

primary_branch = worktrees[primary_repo]

if is_post:
    for wt_root, wt_br in worktrees.items():
        ok_d, dirty_paths = get_dirty_repo_paths(wt_root)
        if not ok_d:
            finish_post(False, f"PostToolUse failed closed: could not run `git status` in '{wt_root}'.")
        for dp in dirty_paths:
            reason = check_repo_rel_write(dp, wt_br)
            if reason:
                finish_post(
                    False,
                    f"TCB Integrity Violation detected in '{wt_root}' on branch '{wt_br}' at '{dp}': {reason}",
                )
        if wt_br.lower() not in ("main", "master"):
            for cp in get_committed_branch_paths(wt_root):
                reason = check_repo_rel_write(cp, wt_br, check_git_dir=False)
                if reason:
                    finish_post(
                        False,
                        f"Committed TCB Integrity Violation detected in '{wt_root}' on branch '{wt_br}' at '{cp}': {reason}",
                    )
    finish_post(True)

tool_call = payload.get("toolCall")
if not isinstance(tool_call, dict):
    deny_pre("Missing or malformed toolCall object in hook payload (fail-closed).")

tool_name = tool_call.get("name")
if not isinstance(tool_name, str) or not tool_name:
    deny_pre("Missing or invalid toolCall.name in hook payload (fail-closed).")

tool_args = tool_call.get("args")
if not isinstance(tool_args, dict):
    deny_pre("Missing or malformed toolCall.args in hook payload (fail-closed).")

if tool_name in ("edit_file", "write_file"):
    raw_target = None
    for key in ("Path", "path", "TargetFile", "target_file"):
        if key in tool_args:
            val = tool_args[key]
            if not isinstance(val, str) or not val.strip():
                deny_pre(f"Invalid or empty `{key}` argument in `{tool_name}` (fail-closed).")
            raw_target = val
            break
    if raw_target is None:
        deny_pre(f"Missing target `Path` argument in `{tool_name}` (fail-closed).")
    if "\x00" in raw_target:
        deny_pre("Null byte in file path is prohibited.")

    for _, wt_br, rel in resolve_worktree_hits(raw_target, effective_cwd, worktrees):
        reason = check_repo_rel_write(rel, wt_br)
        if reason:
            deny_pre(reason)
    allow_pre()

if tool_name == "run_command":
    cmd_line = tool_args.get("CommandLine")
    if not isinstance(cmd_line, str):
        deny_pre("Missing or non-string toolCall.args.CommandLine (fail-closed).")
    audit_shell_command(cmd_line, effective_cwd, worktrees, project_root, project_common_git, primary_branch, 0)
    allow_pre()

if tool_name == "run_workflow":
    wf_cwd = effective_cwd
    if "Cwd" in tool_args and tool_args["Cwd"] is not None:
        if not isinstance(tool_args["Cwd"], str) or not tool_args["Cwd"].strip():
            deny_pre("Invalid Cwd in run_workflow (fail-closed).")
        wf_cwd = os.path.realpath(tool_args["Cwd"])
    blobs: list[str] = []
    if "Script" in tool_args and tool_args["Script"] is not None:
        if not isinstance(tool_args["Script"], str):
            deny_pre("Invalid non-string Script in run_workflow (fail-closed).")
        blobs.append(tool_args["Script"])
    if "ScriptPath" in tool_args and tool_args["ScriptPath"] is not None:
        sp = tool_args["ScriptPath"]
        if not isinstance(sp, str) or not sp.strip():
            deny_pre("Invalid ScriptPath in run_workflow (fail-closed).")
        sp_abs = sp if os.path.isabs(sp) else os.path.join(wf_cwd, sp)
        try:
            with open(sp_abs, "r", encoding="utf-8", errors="replace") as f:
                blobs.append(f.read())
        except Exception:
            deny_pre(f"Cannot inspect run_workflow ScriptPath '{sp}' (fail-closed).")
    if "Args" in tool_args and tool_args["Args"] is not None:
        blobs.append(json.dumps(tool_args["Args"]))
    audit_interpreter_code("run_workflow", blobs, wf_cwd, worktrees, primary_branch)
    allow_pre()

allow_pre()
PY
