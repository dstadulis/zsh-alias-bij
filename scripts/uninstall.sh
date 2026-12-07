#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Safe, idempotent Oh My Zsh uninstaller for the zsh-alias-bij plugin.
# - Verifies [ -L "$target" ] AND canonical target matches exact
#   $REPO_DIR/src/plugins/zsh-alias-bij before unlinking with `rm --`
# - Never removes non-symlink directories or foreign symlinks
# - Atomically removes zsh-alias-bij from .zshrc plugins=(...) via mktemp (0600)

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/uninstall.sh [OPTIONS]

Safely uninstall the zsh-alias-bij Oh My Zsh plugin.

Options:
  --zsh-custom <dir>  Override Oh My Zsh custom directory
                      (default: ${ZSH_CUSTOM:-${ZSH:-$HOME/.oh-my-zsh}/custom})
  --zshrc <file>      Override Zsh startup file
                      (default: ${ZDOTDIR:-$HOME}/.zshrc)
  --no-zshrc          Skip updating .zshrc plugins=(...)
  --dry-run           Print planned actions without modifying files
  -h, --help          Show this help message and exit
EOF
}

resolve_canonical() {
  local target="$1"
  if command -v realpath >/dev/null 2>&1; then
    local rp=""
    if rp="$(realpath "${target}" 2>/dev/null)" && [ -n "${rp}" ]; then
      printf '%s\n' "${rp}"
      return 0
    fi
  fi
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "${target}"
    return 0
  fi
  if command -v readlink >/dev/null 2>&1; then
    readlink "${target}" 2>/dev/null || printf '%s\n' "${target}"
    return 0
  fi
  return 1
}

ZSH_CUSTOM_DIR="${ZSH_CUSTOM:-${ZSH:-${HOME}/.oh-my-zsh}/custom}"
ZSHRC_FILE="${ZDOTDIR:-${HOME}}/.zshrc"
NO_ZSHRC=0
DRY_RUN=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --zsh-custom)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        printf '[uninstall] ERROR: --zsh-custom requires a non-empty directory argument\n' >&2
        exit 1
      fi
      ZSH_CUSTOM_DIR="$2"
      shift 2
      ;;
    --zsh-custom=*)
      ZSH_CUSTOM_DIR="${1#*=}"
      if [ -z "${ZSH_CUSTOM_DIR}" ]; then
        printf '[uninstall] ERROR: --zsh-custom requires a non-empty directory argument\n' >&2
        exit 1
      fi
      shift
      ;;
    --zshrc)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        printf '[uninstall] ERROR: --zshrc requires a non-empty file argument\n' >&2
        exit 1
      fi
      ZSHRC_FILE="$2"
      shift 2
      ;;
    --zshrc=*)
      ZSHRC_FILE="${1#*=}"
      if [ -z "${ZSHRC_FILE}" ]; then
        printf '[uninstall] ERROR: --zshrc requires a non-empty file argument\n' >&2
        exit 1
      fi
      shift
      ;;
    --no-zshrc)
      NO_ZSHRC=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf '[uninstall] ERROR: Unknown option: %s\n' "$1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

SCRIPT_CANON="$(resolve_canonical "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname -- "${SCRIPT_CANON}")"
REPO_DIR="$(resolve_canonical "${SCRIPT_DIR}/..")"
EXPECTED_SRC="$(resolve_canonical "${REPO_DIR}/src/plugins/zsh-alias-bij")"

TARGET_LINK="${ZSH_CUSTOM_DIR}/plugins/zsh-alias-bij"

# Step 1: Verify symlink identity strictly before unlinking
if [ -L "${TARGET_LINK}" ]; then
  ACTUAL_TARGET="$(resolve_canonical "${TARGET_LINK}" || true)"
  if [ -z "${ACTUAL_TARGET}" ] || [ "${ACTUAL_TARGET}" != "${EXPECTED_SRC}" ]; then
    printf '[uninstall] ERROR: Refusing to remove symlink %s -> %s (expected exact %s).\n' \
      "${TARGET_LINK}" "${ACTUAL_TARGET:-<unresolved>}" "${EXPECTED_SRC}" >&2
    exit 1
  fi
  if [ "${DRY_RUN}" -eq 1 ]; then
    printf '[uninstall][dry-run] Would remove verified symlink: %s -> %s\n' "${TARGET_LINK}" "${EXPECTED_SRC}"
  else
    rm -- "${TARGET_LINK}"
    printf '[uninstall] Removed symlink: %s\n' "${TARGET_LINK}"
  fi
elif [ -e "${TARGET_LINK}" ]; then
  printf '[uninstall] ERROR: Refusing to remove non-symlink path: %s\n' "${TARGET_LINK}" >&2
  exit 1
else
  printf '[uninstall] Plugin symlink not present (nothing to remove): %s\n' "${TARGET_LINK}"
fi

# Step 2: Atomically remove zsh-alias-bij from .zshrc plugins=(...)
if [ "${NO_ZSHRC}" -eq 1 ]; then
  printf '[uninstall] Skipping .zshrc update (--no-zshrc).\n'
  exit 0
fi

if [ ! -f "${ZSHRC_FILE}" ]; then
  printf '[uninstall] No .zshrc found at %s (skipping).\n' "${ZSHRC_FILE}"
  exit 0
fi

TMP_ZSHRC=""
cleanup_tmp() {
  if [ -n "${TMP_ZSHRC}" ] && [ -e "${TMP_ZSHRC}" ]; then
    rm -- "${TMP_ZSHRC}"
  fi
}
trap cleanup_tmp EXIT

remove_from_zshrc() {
  local src_file="$1"
  local dst_file="$2"
  python3 - "${src_file}" "${dst_file}" <<'PY'
import re
import sys

src_path = sys.argv[1]
dst_path = sys.argv[2]

with open(src_path, "r", encoding="utf-8") as f:
    text = f.read()

lines = text.splitlines(keepends=True)
plugin_name = "zsh-alias-bij"
token_re = re.compile(r"[^\s()]+")
start_re = re.compile(r"^([ \t]*plugins\+?=)\((.*)$")


def strip_comment(segment: str) -> str:
    idx = segment.find("#")
    return segment if idx == -1 else segment[:idx]


changed = False
out_lines: list[str] = []
in_block = False

for line in lines:
    nl = "\n" if line.endswith("\n") else ""
    line_no_nl = line[:-1] if nl else line
    if not in_block:
        m = start_re.match(line_no_nl)
        if m:
            prefix = m.group(1)
            rest_no_nl = m.group(2)
            code_part = strip_comment(rest_no_nl)
            cpos = code_part.find(")")
            if cpos != -1:
                inner = rest_no_nl[:cpos]
                after = rest_no_nl[cpos:]
                tokens = token_re.findall(inner)
                if plugin_name in tokens:
                    remaining = [t for t in tokens if t != plugin_name]
                    new_inner = " ".join(remaining)
                    out_lines.append(f"{prefix}({new_inner}{after}{nl}")
                    changed = True
                else:
                    out_lines.append(line)
            else:
                in_block = True
                # Handle tokens on the opening line before newline (rare but valid)
                comment_idx = rest_no_nl.find("#")
                code_seg = rest_no_nl if comment_idx == -1 else rest_no_nl[:comment_idx]
                comment_seg = "" if comment_idx == -1 else rest_no_nl[comment_idx:]
                tokens = token_re.findall(code_seg)
                if plugin_name in tokens:
                    remaining = [t for t in tokens if t != plugin_name]
                    new_code = " ".join(remaining)
                    if new_code and comment_seg:
                        new_rest = f"{new_code} {comment_seg}"
                    else:
                        new_rest = f"{new_code}{comment_seg}"
                    out_lines.append(f"{prefix}({new_rest}{nl}")
                    changed = True
                else:
                    out_lines.append(line)
            continue
        out_lines.append(line)
    else:
        code_part = strip_comment(line_no_nl)
        cpos = code_part.find(")")
        if cpos != -1:
            in_block = False
            before_close = line_no_nl[:cpos]
            after_close = line_no_nl[cpos:]
            tokens = token_re.findall(before_close)
            if plugin_name in tokens:
                remaining = [t for t in tokens if t != plugin_name]
                indent = before_close[: len(before_close) - len(before_close.lstrip(" \t"))]
                new_before = (indent + " ".join(remaining)) if remaining else indent
                out_lines.append(f"{new_before}{after_close}{nl}")
                changed = True
            else:
                out_lines.append(line)
        else:
            comment_idx = line_no_nl.find("#")
            code_seg = line_no_nl if comment_idx == -1 else line_no_nl[:comment_idx]
            comment_seg = "" if comment_idx == -1 else line_no_nl[comment_idx:]
            tokens = token_re.findall(code_seg)
            if plugin_name in tokens:
                remaining = [t for t in tokens if t != plugin_name]
                changed = True
                if not remaining and not comment_seg.strip():
                    # Drop the dedicated zsh-alias-bij line cleanly.
                    continue
                indent = code_seg[: len(code_seg) - len(code_seg.lstrip(" \t"))]
                if remaining and comment_seg:
                    out_lines.append(f"{indent}{' '.join(remaining)} {comment_seg}{nl}")
                elif remaining:
                    out_lines.append(f"{indent}{' '.join(remaining)}{nl}")
                else:
                    out_lines.append(f"{indent}{comment_seg}{nl}")
            else:
                out_lines.append(line)

if not changed:
    sys.exit(10)

if dst_path:
    with open(dst_path, "w", encoding="utf-8") as f:
        f.write("".join(out_lines))
sys.exit(0)
PY
}

if [ "${DRY_RUN}" -eq 1 ]; then
  rc=0
  remove_from_zshrc "${ZSHRC_FILE}" "" || rc=$?
  if [ "${rc}" -eq 10 ]; then
    printf '[uninstall][dry-run] zsh-alias-bij not present in %s (no change).\n' "${ZSHRC_FILE}"
  elif [ "${rc}" -eq 0 ]; then
    printf '[uninstall][dry-run] Would remove zsh-alias-bij from plugins=(...) in %s\n' "${ZSHRC_FILE}"
  else
    printf '[uninstall] ERROR: Failed inspecting %s\n' "${ZSHRC_FILE}" >&2
    exit "${rc}"
  fi
  exit 0
fi

ZSHRC_DIR="$(dirname -- "${ZSHRC_FILE}")"
TMP_ZSHRC="$(umask 077 && mktemp "${ZSHRC_DIR}/.zshrc.zsh-alias-bij.XXXXXX")"
rc=0
remove_from_zshrc "${ZSHRC_FILE}" "${TMP_ZSHRC}" || rc=$?

if [ "${rc}" -eq 10 ]; then
  rm -- "${TMP_ZSHRC}"
  TMP_ZSHRC=""
  printf '[uninstall] zsh-alias-bij not present in %s (no change).\n' "${ZSHRC_FILE}"
  exit 0
elif [ "${rc}" -ne 0 ]; then
  printf '[uninstall] ERROR: Failed updating %s\n' "${ZSHRC_FILE}" >&2
  exit "${rc}"
fi

mv -f -- "${TMP_ZSHRC}" "${ZSHRC_FILE}"
TMP_ZSHRC=""
printf '[uninstall] Removed zsh-alias-bij from plugins=(...) in %s\n' "${ZSHRC_FILE}"
exit 0
