#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Idempotent Oh My Zsh installer for the zsh-alias-bij plugin.
# - Links src/plugins/zsh-alias-bij into ${ZSH_CUSTOM}/plugins/zsh-alias-bij
# - Never chmods pre-existing user directories
# - Updates .zshrc atomically via race-free mktemp (0600), preserving one backup

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/install.sh [OPTIONS]

Install the zsh-alias-bij Oh My Zsh plugin idempotently.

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
  printf '%s\n' "${target}"
}

ZSH_CUSTOM_DIR="${ZSH_CUSTOM:-${ZSH:-${HOME}/.oh-my-zsh}/custom}"
ZSHRC_FILE="${ZDOTDIR:-${HOME}}/.zshrc"
NO_ZSHRC=0
DRY_RUN=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --zsh-custom)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        printf '[install] ERROR: --zsh-custom requires a non-empty directory argument\n' >&2
        exit 1
      fi
      ZSH_CUSTOM_DIR="$2"
      shift 2
      ;;
    --zsh-custom=*)
      ZSH_CUSTOM_DIR="${1#*=}"
      if [ -z "${ZSH_CUSTOM_DIR}" ]; then
        printf '[install] ERROR: --zsh-custom requires a non-empty directory argument\n' >&2
        exit 1
      fi
      shift
      ;;
    --zshrc)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        printf '[install] ERROR: --zshrc requires a non-empty file argument\n' >&2
        exit 1
      fi
      ZSHRC_FILE="$2"
      shift 2
      ;;
    --zshrc=*)
      ZSHRC_FILE="${1#*=}"
      if [ -z "${ZSHRC_FILE}" ]; then
        printf '[install] ERROR: --zshrc requires a non-empty file argument\n' >&2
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
      printf '[install] ERROR: Unknown option: %s\n' "$1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

SCRIPT_CANON="$(resolve_canonical "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname -- "${SCRIPT_CANON}")"
REPO_DIR="$(resolve_canonical "${SCRIPT_DIR}/..")"
PLUGIN_SRC="$(resolve_canonical "${REPO_DIR}/src/plugins/zsh-alias-bij")"
PLUGIN_ENTRY="${PLUGIN_SRC}/zsh-alias-bij.plugin.zsh"

if [ ! -f "${PLUGIN_ENTRY}" ] || [ -L "${PLUGIN_ENTRY}" ]; then
  printf '[install] ERROR: Missing or symlinked plugin entry file: %s\n' "${PLUGIN_ENTRY}" >&2
  exit 1
fi

PLUGINS_DIR="${ZSH_CUSTOM_DIR}/plugins"
TARGET_LINK="${PLUGINS_DIR}/zsh-alias-bij"

# Step 1: Link plugin directory into ${ZSH_CUSTOM}/plugins/zsh-alias-bij
if [ -L "${TARGET_LINK}" ]; then
  EXISTING_TARGET="$(resolve_canonical "${TARGET_LINK}")"
  if [ "${EXISTING_TARGET}" = "${PLUGIN_SRC}" ]; then
    printf '[install] Plugin symlink already configured: %s -> %s\n' "${TARGET_LINK}" "${PLUGIN_SRC}"
  else
    printf '[install] ERROR: Existing symlink %s points to %s (expected %s); refusing to overwrite.\n' \
      "${TARGET_LINK}" "${EXISTING_TARGET}" "${PLUGIN_SRC}" >&2
    exit 1
  fi
elif [ -e "${TARGET_LINK}" ]; then
  printf '[install] ERROR: Target path %s already exists and is not a symlink; refusing to overwrite.\n' \
    "${TARGET_LINK}" >&2
  exit 1
else
  if [ "${DRY_RUN}" -eq 1 ]; then
    if [ ! -d "${PLUGINS_DIR}" ]; then
      printf '[install][dry-run] Would create directory: %s\n' "${PLUGINS_DIR}"
    fi
    printf '[install][dry-run] Would symlink: %s -> %s\n' "${TARGET_LINK}" "${PLUGIN_SRC}"
  else
    # Only create missing directories; never chmod pre-existing user directories.
    if [ ! -d "${PLUGINS_DIR}" ]; then
      mkdir -p -- "${PLUGINS_DIR}"
    fi
    ln -s -- "${PLUGIN_SRC}" "${TARGET_LINK}"
    printf '[install] Linked plugin: %s -> %s\n' "${TARGET_LINK}" "${PLUGIN_SRC}"
  fi
fi

# Step 2: Atomically register zsh-alias-bij in .zshrc plugins=(...)
if [ "${NO_ZSHRC}" -eq 1 ]; then
  printf '[install] Skipping .zshrc update (--no-zshrc).\n'
  exit 0
fi

TMP_ZSHRC=""
TMP_BAK=""
cleanup_tmp() {
  if [ -n "${TMP_ZSHRC}" ] && [ -e "${TMP_ZSHRC}" ]; then
    rm -f -- "${TMP_ZSHRC}"
  fi
  if [ -n "${TMP_BAK}" ] && [ -e "${TMP_BAK}" ]; then
    rm -f -- "${TMP_BAK}"
  fi
}
trap cleanup_tmp EXIT

ZSHRC_DIR="$(dirname -- "${ZSHRC_FILE}")"
BACKUP_FILE="${ZSHRC_FILE}.zsh-alias-bij.bak"

update_zshrc_content() {
  local src_file="$1"
  local dst_file="$2"
  python3 - "${src_file}" "${dst_file}" <<'PY'
import os
import re
import sys

src_path = sys.argv[1]
dst_path = sys.argv[2]

if os.path.exists(src_path):
    with open(src_path, "r", encoding="utf-8") as f:
        text = f.read()
else:
    text = ""

lines = text.splitlines(keepends=True)
plugin_name = "zsh-alias-bij"
token_re = re.compile(r"[^\s()]+")
start_re = re.compile(r"^([ \t]*plugins\+?=)\((.*)$")


def strip_comment(segment: str) -> str:
    idx = segment.find("#")
    return segment if idx == -1 else segment[:idx]


# Check if zsh-alias-bij is already registered in any active plugins=(...) block.
in_block = False
found_block_idx = None
found_block_end = None
found_single_line = False
already_present = False

i = 0
while i < len(lines):
    line = lines[i]
    m = start_re.match(line)
    if m and not in_block:
        prefix = m.group(1)
        rest = m.group(2)
        code_part = strip_comment(rest)
        close_pos = code_part.find(")")
        if close_pos != -1:
            inner = code_part[:close_pos]
            tokens = token_re.findall(inner)
            if plugin_name in tokens:
                already_present = True
                break
            if found_block_idx is None:
                found_block_idx = i
                found_block_end = i
                found_single_line = True
        else:
            in_block = True
            block_start = i
            tokens = token_re.findall(code_part)
            if plugin_name in tokens:
                already_present = True
                break
            j = i + 1
            while j < len(lines):
                j_code = strip_comment(lines[j])
                cpos = j_code.find(")")
                if cpos != -1:
                    tokens = token_re.findall(j_code[:cpos])
                    if plugin_name in tokens:
                        already_present = True
                    if found_block_idx is None:
                        found_block_idx = block_start
                        found_block_end = j
                        found_single_line = False
                    in_block = False
                    i = j
                    break
                else:
                    if plugin_name in token_re.findall(j_code):
                        already_present = True
                j += 1
            if already_present:
                break
    i += 1

if already_present:
    sys.exit(10)

if found_block_idx is not None:
    if found_single_line:
        orig = lines[found_block_idx]
        nl = "\n" if orig.endswith("\n") else ""
        body = orig[:-1] if nl else orig
        m = start_re.match(body)
        prefix = m.group(1)
        rest = m.group(2)
        code_part = strip_comment(rest)
        cpos = code_part.find(")")
        inner = rest[:cpos]
        after = rest[cpos:]
        stripped = inner.rstrip()
        if stripped:
            new_inner = stripped + " " + plugin_name
        else:
            new_inner = plugin_name
        lines[found_block_idx] = f"{prefix}({new_inner}{after}{nl}"
    else:
        # Infer indentation from existing entries in the multi-line block.
        indent = "  "
        for k in range(found_block_idx + 1, found_block_end):
            stripped_l = lines[k].strip()
            if stripped_l and not stripped_l.startswith("#"):
                indent = lines[k][: len(lines[k]) - len(lines[k].lstrip(" \t"))]
                if not indent:
                    indent = "  "
                break
        lines.insert(found_block_end, f"{indent}{plugin_name}\n")
    new_text = "".join(lines)
else:
    prefix_sep = ""
    if text and not text.endswith("\n"):
        prefix_sep = "\n"
    if text:
        prefix_sep += "\n"
    new_text = f"{text}{prefix_sep}# Added by zsh-alias-bij installer\nplugins=({plugin_name})\n"

if dst_path:
    with open(dst_path, "w", encoding="utf-8") as f:
        f.write(new_text)
sys.exit(0)
PY
}

if [ "${DRY_RUN}" -eq 1 ]; then
  rc=0
  update_zshrc_content "${ZSHRC_FILE}" "" || rc=$?
  if [ "${rc}" -eq 10 ]; then
    printf '[install][dry-run] zsh-alias-bij already present in %s (no change).\n' "${ZSHRC_FILE}"
  elif [ "${rc}" -eq 0 ]; then
    if [ -f "${ZSHRC_FILE}" ] && [ ! -e "${BACKUP_FILE}" ] && [ ! -L "${BACKUP_FILE}" ]; then
      printf '[install][dry-run] Would back up %s to %s\n' "${ZSHRC_FILE}" "${BACKUP_FILE}"
    fi
    printf '[install][dry-run] Would add zsh-alias-bij to plugins=(...) in %s\n' "${ZSHRC_FILE}"
  else
    printf '[install] ERROR: Failed inspecting %s\n' "${ZSHRC_FILE}" >&2
    exit "${rc}"
  fi
  exit 0
fi

if [ ! -d "${ZSHRC_DIR}" ]; then
  mkdir -p -- "${ZSHRC_DIR}"
fi

TMP_ZSHRC="$(umask 077 && mktemp "${ZSHRC_DIR}/.zshrc.zsh-alias-bij.XXXXXX")"
rc=0
update_zshrc_content "${ZSHRC_FILE}" "${TMP_ZSHRC}" || rc=$?

if [ "${rc}" -eq 10 ]; then
  rm -f -- "${TMP_ZSHRC}"
  TMP_ZSHRC=""
  printf '[install] zsh-alias-bij already present in %s (no change).\n' "${ZSHRC_FILE}"
  exit 0
elif [ "${rc}" -ne 0 ]; then
  printf '[install] ERROR: Failed updating %s\n' "${ZSHRC_FILE}" >&2
  exit "${rc}"
fi

# Preserve an original backup once before first mutation.
if [ -f "${ZSHRC_FILE}" ] && [ ! -e "${BACKUP_FILE}" ] && [ ! -L "${BACKUP_FILE}" ]; then
  TMP_BAK="$(umask 077 && mktemp "${ZSHRC_DIR}/.zshrc.zsh-alias-bij-bak.XXXXXX")"
  cat -- "${ZSHRC_FILE}" > "${TMP_BAK}"
  mv -f -- "${TMP_BAK}" "${BACKUP_FILE}"
  TMP_BAK=""
  printf '[install] Created one-time backup: %s\n' "${BACKUP_FILE}"
fi

mv -f -- "${TMP_ZSHRC}" "${ZSHRC_FILE}"
TMP_ZSHRC=""
printf '[install] Added zsh-alias-bij to plugins=(...) in %s\n' "${ZSHRC_FILE}"
exit 0
