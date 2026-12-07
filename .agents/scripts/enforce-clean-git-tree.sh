#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Stop Hook: Statelessly verifies (zero `cd`) that all worktrees belonging to
# this repository (including untracked files, symlinks, and submodules) have no
# uncommitted or untracked state at turn end, while ignoring unrelated parent
# git directories such as `/Users/<user>/.git`. Fails closed
# (`"decision":"continue"`) on malformed stdin JSON or git inspection errors.
set -uo pipefail

DECIDED_FILE="$(mktemp "${TMPDIR:-/tmp}/agy-stop-gate.XXXXXX" 2>/dev/null || echo "")"
cleanup_and_fail_closed() {
  if [ -z "$DECIDED_FILE" ] || [ ! -s "$DECIDED_FILE" ]; then
    printf '{"decision":"continue","reason":"Stop gate failed closed due to unexpected hook error or malformed input."}\n'
  fi
  [ -n "$DECIDED_FILE" ] && rm -f "$DECIDED_FILE" 2>/dev/null || true
  exit 0
}
trap cleanup_and_fail_closed EXIT
exec 3<&0

python3 - "${BASH_SOURCE[0]}" "$DECIDED_FILE" <<'PY'
import json
import os
import subprocess
import sys

script_path = sys.argv[1]
decided_file = sys.argv[2]


def emit(obj: dict) -> None:
    out = json.dumps(obj, separators=(",", ":"))
    sys.stdout.write(out + "\n")
    sys.stdout.flush()
    if decided_file:
        with open(decided_file, "w", encoding="utf-8") as f:
            f.write("1")
    sys.exit(0)


def block_stop(reason: str) -> None:
    emit({"decision": "continue", "reason": reason})


def allow_stop() -> None:
    emit({"decision": "allow"})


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
            timeout=10,
        )
        err_s = proc.stderr.decode("utf-8", errors="replace") if binary else proc.stderr
        return proc.returncode, proc.stdout, err_s
    except Exception as exc:
        return 1, b"" if binary else "", str(exc)


with os.fdopen(3, "rb") as _stdin_f:
    raw = _stdin_f.read()

if not raw or not raw.strip():
    block_stop("Stop gate failed closed: empty hook payload on stdin.")

try:
    payload = json.loads(raw.decode("utf-8", errors="strict"))
except Exception:
    block_stop("Stop gate failed closed: malformed JSON payload on stdin.")

if not isinstance(payload, dict):
    block_stop("Stop gate failed closed: hook payload must be a JSON object.")

term_reason = payload.get("terminationReason", "NO_TOOL_CALL")
if term_reason is None:
    term_reason = "NO_TOOL_CALL"
if not isinstance(term_reason, str):
    block_stop("Stop gate failed closed: invalid terminationReason type.")

cont_active = payload.get("continuationActive", False)
if cont_active is None:
    cont_active = False
if not isinstance(cont_active, bool):
    block_stop("Stop gate failed closed: invalid continuationActive type.")

exec_num = payload.get("executionNum", 0)
if exec_num is None:
    exec_num = 0
if isinstance(exec_num, bool) or not isinstance(exec_num, int) or exec_num < 0:
    block_stop("Stop gate failed closed: invalid executionNum value.")

# Only gate normal turn completion and never loop more than once per user turn
if term_reason != "NO_TOOL_CALL" or cont_active is True or exec_num > 0:
    allow_stop()

project_root = os.path.realpath(
    os.path.join(os.path.dirname(os.path.realpath(script_path)), "..", "..")
)

rc_top, top_out, _ = run_git(project_root, ["rev-parse", "--path-format=absolute", "--show-toplevel"])
rc_com, com_out, _ = run_git(project_root, ["rev-parse", "--path-format=absolute", "--git-common-dir"])
project_toplevel = os.path.realpath(top_out.strip()) if rc_top == 0 and isinstance(top_out, str) and top_out.strip() else ""
project_common_git = os.path.realpath(com_out.strip()) if rc_com == 0 and isinstance(com_out, str) and com_out.strip() else ""

if not project_common_git or project_toplevel != project_root:
    block_stop(
        f"Stop gate failed closed: '{project_root}' is missing its repository .git directory."
    )

worktree_dirs: list[str] = [project_root]
rc_wt, wt_bytes, _ = run_git(project_root, ["worktree", "list", "--porcelain", "-z"], binary=True)
if rc_wt == 0 and isinstance(wt_bytes, bytes):
    for item in wt_bytes.split(b"\x00"):
        if item.startswith(b"worktree "):
            wt_p = item[len(b"worktree ") :].decode("utf-8", errors="replace")
            if os.path.isdir(wt_p):
                wt_real = os.path.realpath(wt_p)
                if wt_real not in worktree_dirs:
                    worktree_dirs.append(wt_real)

cwd = payload.get("cwd")
if isinstance(cwd, str) and cwd.strip() and os.path.isdir(cwd):
    rc_cwd_com, cwd_com_out, _ = run_git(cwd, ["rev-parse", "--path-format=absolute", "--git-common-dir"])
    rc_cwd_top, cwd_top_out, _ = run_git(cwd, ["rev-parse", "--path-format=absolute", "--show-toplevel"])
    if rc_cwd_com == 0 and rc_cwd_top == 0 and isinstance(cwd_com_out, str) and isinstance(cwd_top_out, str):
        cwd_common_git = os.path.realpath(cwd_com_out.strip())
        cwd_toplevel = os.path.realpath(cwd_top_out.strip())
        if cwd_common_git == project_common_git and cwd_toplevel and cwd_toplevel not in worktree_dirs:
            worktree_dirs.insert(0, cwd_toplevel)

for wt in worktree_dirs:
    rc_st, st_out, st_err = run_git(
        wt,
        ["-c", "core.quotePath=false", "status", "--porcelain=v1", "--untracked-files=all", "--ignore-submodules=none"],
    )
    if rc_st != 0 or not isinstance(st_out, str):
        block_stop(
            f"Stop gate failed closed: `git status --porcelain` failed in {wt}: {st_err.strip()}"
        )
    if st_out.strip():
        lines = [ln for ln in st_out.splitlines() if ln.strip()]
        preview = ", ".join(lines[:5])
        if len(lines) > 5:
            preview += f" (+{len(lines) - 5} more)"
        block_stop(
            f"Uncommitted or untracked files detected inside {wt} ({preview}). "
            f"Stage and commit your intended edits on a scoped branch using `git -C {wt} add <file>` "
            f"and `<subsystem>: <lowercase summary>` commits (with a non-empty body). "
            f"NEVER run `git clean`, `git reset --hard`, `git checkout --`, or `git restore` to wipe files."
        )

allow_stop()
PY
