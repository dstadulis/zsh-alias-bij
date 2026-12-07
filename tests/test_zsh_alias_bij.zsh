#!/usr/bin/env zsh
# SPDX-License-Identifier: MIT
# Conformance vector, cross-platform resolution, Powerlevel10k Instant Prompt,
# strict Zsh options matrix, zstyle opt-out, unload ownership, and live
# pipeline smoke test suite for src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh.

emulate -L zsh
setopt err_exit no_unset pipe_fail

# Resolve executable zsh safely without hardcoding /bin/zsh or invoking $ZSH
# (Oh My Zsh exports ZSH as a directory path).
typeset ZSH_EXEC=""
if [[ -n "${ZSH_BIN:-}" && -f "${ZSH_BIN}" && -x "${ZSH_BIN}" ]]; then
  ZSH_EXEC="${ZSH_BIN}"
elif command -v zsh >/dev/null 2>&1; then
  ZSH_EXEC="$(command -v zsh)"
else
  print -u2 -- "[test_zsh_alias_bij] ERROR: executable zsh not found on PATH or ZSH_BIN"
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  print -u2 -- "[test_zsh_alias_bij] ERROR: jq is required to replay conformance vectors"
  exit 1
fi

typeset SCRIPT_PATH="${(%):-%x}"
if [[ "${SCRIPT_PATH}" != /* ]]; then
  SCRIPT_PATH="${PWD}/${SCRIPT_PATH}"
fi
typeset REPO_ROOT="${SCRIPT_PATH:A:h:h}"
typeset PLUGIN_FILE="${REPO_ROOT}/src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh"
typeset VECTORS_FILE="${REPO_ROOT}/tests/vectors/unix_az_vectors.json"

if [[ ! -f "${PLUGIN_FILE}" || -L "${PLUGIN_FILE}" ]]; then
  print -u2 -- "[test_zsh_alias_bij] ERROR: Missing or symlinked plugin file: ${PLUGIN_FILE}"
  exit 1
fi
if [[ ! -f "${VECTORS_FILE}" || -L "${VECTORS_FILE}" ]]; then
  print -u2 -- "[test_zsh_alias_bij] ERROR: Missing or symlinked vector file: ${VECTORS_FILE}"
  exit 1
fi

typeset TEST_TMPDIR=""
TEST_TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/zsh-alias-bij-test.XXXXXX")"
trap 'if [[ -n "${TEST_TMPDIR}" && -d "${TEST_TMPDIR}" ]]; then rm -rf -- "${TEST_TMPDIR}"; fi' EXIT

typeset -i PASS_COUNT=0
typeset -i FAIL_COUNT=0
typeset -i SKIP_COUNT=0

pass() {
  PASS_COUNT=$(( PASS_COUNT + 1 ))
  print -r -- "  [PASS] $1"
}

fail() {
  FAIL_COUNT=$(( FAIL_COUNT + 1 ))
  print -u2 -- "  [FAIL] $1"
}

skip() {
  SKIP_COUNT=$(( SKIP_COUNT + 1 ))
  print -r -- "  [SKIP] $1"
}

assert_eq() {
  local label="$1"
  local actual="$2"
  local expected="$3"
  if [[ "${actual}" == "${expected}" ]]; then
    pass "${label}"
  else
    fail "${label} (expected '${expected}', got '${actual}')"
  fi
}

# Create an executable no-op stub binary in a synthetic PATH fixture directory.
make_stub() {
  local dir="$1"
  local name="$2"
  cat > "${dir}/${name}" <<'EOF'
#!/bin/sh
exit 0
EOF
  chmod 0755 "${dir}/${name}"
}

# Load vectors and reserved identifiers from tests/vectors/unix_az_vectors.json.
typeset -i VECTOR_COUNT=0
VECTOR_COUNT="$(jq -er '.vectors | length' "${VECTORS_FILE}")"
assert_eq "conformance vector count equals 26" "${VECTOR_COUNT}" "26"

typeset -a VEC_LETTERS=()
typeset -A VEC_KIND=()
typeset -A VEC_CANON_BIN=()
typeset -A VEC_CANON_EXP=()
typeset -A VEC_PORT_EXP=()

typeset -i idx=0
typeset v_letter="" v_kind="" v_cbin="" v_cexp="" v_pexp=""
while [[ ${idx} -lt ${VECTOR_COUNT} ]]; do
  v_letter="$(jq -er --argjson i "${idx}" '.vectors[$i].letter' "${VECTORS_FILE}")"
  v_kind="$(jq -er --argjson i "${idx}" '.vectors[$i].kind' "${VECTORS_FILE}")"
  v_cbin="$(jq -er --argjson i "${idx}" '.vectors[$i].canonical_binary' "${VECTORS_FILE}")"
  v_cexp="$(jq -er --argjson i "${idx}" '.vectors[$i].canonical_expansion' "${VECTORS_FILE}")"
  v_pexp="$(jq -er --argjson i "${idx}" '.vectors[$i].portable_expansion' "${VECTORS_FILE}")"
  VEC_LETTERS+=("${v_letter}")
  VEC_KIND[${v_letter}]="${v_kind}"
  VEC_CANON_BIN[${v_letter}]="${v_cbin}"
  VEC_CANON_EXP[${v_letter}]="${v_cexp}"
  VEC_PORT_EXP[${v_letter}]="${v_pexp}"
  idx=$(( idx + 1 ))
done

typeset -a RESERVED_IDS=()
while IFS= read -r rid; do
  [[ -n "${rid}" ]] && RESERVED_IDS+=("${rid}")
done < <(jq -er '.reserved_identifiers[]' "${VECTORS_FILE}")
assert_eq "reserved identifier count equals 38" "${#RESERVED_IDS[@]}" "38"

# Helper: dump alias tables and fallback function states from a clean zsh -f
# with Zsh's default run-help/which-command cleared so counts reflect the plugin.
typeset DUMP_SCRIPT="${TEST_TMPDIR}/dump_state.zsh"
cat > "${DUMP_SCRIPT}" <<'EOF'
emulate -L zsh
zmodload zsh/parameter 2>/dev/null || true
unalias -a
source "$1"
if [[ "${2:-}" == "twice" ]]; then
  source "$1"
fi
local k
print -r -- "META	CMD_COUNT	${#aliases}"
print -r -- "META	GLOB_COUNT	${#galiases}"
print -r -- "META	FN_CLIPCOPY	${+functions[clipcopy]}"
print -r -- "META	FN_CLIPPASTE	${+functions[clippaste]}"
print -r -- "META	FN_UNLOAD	${+functions[zsh_alias_bij_plugin_unload]}"
for k in "${(@ko)aliases}"; do
  print -r -- "CMD	${k}	${aliases[$k]}"
done
for k in "${(@ko)galiases}"; do
  print -r -- "GLOB	${k}	${galiases[$k]}"
done
EOF

# Verify a dumped state against expectations for a given PATH mode:
#   mode=host       -> resolves according to live host PATH
#   mode=canonical  -> every letter must equal canonical_expansion
#   mode=linux      -> unprefixed Linux/Debian stub expectations
verify_alias_dump() {
  local label="$1"
  local mode="$2"
  local run_path="$3"
  local twice_flag="${4:-once}"

  local dump_out=""
  if [[ "${run_path}" == "__HOST__" ]]; then
    dump_out="$("${ZSH_EXEC}" -f "${DUMP_SCRIPT}" "${PLUGIN_FILE}" "${twice_flag}")"
  else
    dump_out="$(PATH="${run_path}" "${ZSH_EXEC}" -f "${DUMP_SCRIPT}" "${PLUGIN_FILE}" "${twice_flag}")"
  fi

  local -A got_cmd=()
  local -A got_glob=()
  local cmd_count="" glob_count="" fn_cc="" fn_cp="" fn_unload=""
  local rec_type rec_k rec_v

  while IFS=$'\t' read -r rec_type rec_k rec_v; do
    case "${rec_type}" in
      META)
        case "${rec_k}" in
          CMD_COUNT) cmd_count="${rec_v}" ;;
          GLOB_COUNT) glob_count="${rec_v}" ;;
          FN_CLIPCOPY) fn_cc="${rec_v}" ;;
          FN_CLIPPASTE) fn_cp="${rec_v}" ;;
          FN_UNLOAD) fn_unload="${rec_v}" ;;
        esac
        ;;
      CMD) got_cmd[${rec_k}]="${rec_v}" ;;
      GLOB) got_glob[${rec_k}]="${rec_v}" ;;
    esac
  done <<< "${dump_out}"

  assert_eq "${label}: exactly 7 command aliases" "${cmd_count}" "7"
  assert_eq "${label}: exactly 19 global pipe aliases" "${glob_count}" "19"
  assert_eq "${label}: zsh_alias_bij_plugin_unload defined" "${fn_unload}" "1"

  # Disjointness check: aliases ∩ galiases = ∅
  local -i overlap=0
  local k
  for k in "${(@k)got_cmd}"; do
    if [[ -n "${got_glob[$k]:-}" ]]; then
      overlap=$(( overlap + 1 ))
    fi
  done
  assert_eq "${label}: aliases and galiases are disjoint" "${overlap}" "0"

  # Zero overlap with all 38 reserved identifiers
  local -i reserved_hits=0
  local r
  for r in "${RESERVED_IDS[@]}"; do
    if [[ -n "${got_cmd[$r]:-}" || -n "${got_glob[$r]:-}" ]]; then
      reserved_hits=$(( reserved_hits + 1 ))
    fi
  done
  assert_eq "${label}: zero overlap with 38 reserved identifiers" "${reserved_hits}" "0"

  # Check every one of the 26 letters
  local -i mismatches=0
  local letter expected actual
  for letter in "${VEC_LETTERS[@]}"; do
    if [[ "${VEC_KIND[$letter]}" == "command" ]]; then
      if [[ -z "${got_cmd[$letter]:-}" || -n "${got_glob[$letter]:-}" ]]; then
        fail "${label}: letter '${letter}' missing from aliases or leaked into galiases"
        mismatches=$(( mismatches + 1 ))
        continue
      fi
      actual="${got_cmd[$letter]}"
    else
      if [[ -z "${got_glob[$letter]:-}" || -n "${got_cmd[$letter]:-}" ]]; then
        fail "${label}: letter '${letter}' missing from galiases or leaked into aliases"
        mismatches=$(( mismatches + 1 ))
        continue
      fi
      actual="${got_glob[$letter]}"
    fi

    if [[ "${mode}" == "canonical" ]]; then
      expected="${VEC_CANON_EXP[$letter]}"
    elif [[ "${mode}" == "linux" ]]; then
      case "${letter}" in
        B) expected="batcat" ;;
        D) expected="fdfind" ;;
        *) expected="${VEC_PORT_EXP[$letter]}" ;;
      esac
    else
      # mode == host: mirror exact cross-platform resolution rules against live host PATH
      case "${letter}" in
        B)
          if command -v bat >/dev/null 2>&1; then
            expected="bat"
          elif command -v batcat >/dev/null 2>&1; then
            expected="batcat"
          elif command -v cat >/dev/null 2>&1; then
            expected="cat"
          else
            expected="bat"
          fi
          ;;
        D)
          if command -v fd >/dev/null 2>&1; then
            expected="fd"
          elif command -v fdfind >/dev/null 2>&1; then
            expected="fdfind"
          else
            expected="fd"
          fi
          ;;
        G|H|K|N|S|T|U|W)
          if command -v "${VEC_CANON_BIN[$letter]}" >/dev/null 2>&1; then
            expected="${VEC_CANON_EXP[$letter]}"
          else
            expected="${VEC_PORT_EXP[$letter]}"
          fi
          ;;
        *)
          expected="${VEC_CANON_EXP[$letter]}"
          ;;
      esac
    fi

    if [[ "${actual}" != "${expected}" ]]; then
      fail "${label}: letter '${letter}' expected '${expected}', got '${actual}'"
      mismatches=$(( mismatches + 1 ))
    fi
  done

  assert_eq "${label}: all 26 A-Z expansions conform to vectors" "${mismatches}" "0"

  if [[ "${mode}" == "canonical" ]]; then
    assert_eq "${label}: clipcopy fallback skipped when command exists" "${fn_cc}" "0"
    assert_eq "${label}: clippaste fallback skipped when command exists" "${fn_cp}" "0"
  elif [[ "${mode}" == "linux" ]]; then
    assert_eq "${label}: clipcopy fallback defined when absent" "${fn_cc}" "1"
    assert_eq "${label}: clippaste fallback defined when absent" "${fn_cp}" "1"
  fi
}

print -r -- "[test_zsh_alias_bij] Suite (a): Full host PATH conformance & idempotence"
verify_alias_dump "host-load" "host" "__HOST__" "once"
verify_alias_dump "host-re-source" "host" "__HOST__" "twice"

print -r -- "[test_zsh_alias_bij] Suite (b): Synthetic GNU-prefixed macOS PATH stub fixture"
typeset STUB_MACOS="${TEST_TMPDIR}/stub-macos"
mkdir -p "${STUB_MACOS}"
typeset cbin
for cbin in "${(@v)VEC_CANON_BIN}"; do
  make_stub "${STUB_MACOS}" "${cbin}"
done
verify_alias_dump "synthetic-macos-gnu" "canonical" "${STUB_MACOS}" "once"

print -r -- "[test_zsh_alias_bij] Suite (c): Synthetic unprefixed Linux/Debian PATH stub fixture"
typeset STUB_LINUX="${TEST_TMPDIR}/stub-linux"
mkdir -p "${STUB_LINUX}"
typeset lbin
for lbin in awk batcat fdfind sed fzf grep head ifne jq cut less mlr nl parallel chronic rg sort tail uniq vipe wc xargs yq zoxide; do
  make_stub "${STUB_LINUX}" "${lbin}"
done
# Mock Wayland clipboard utilities to verify fallback clipcopy/clippaste end-to-end
typeset CAT_BIN=""
CAT_BIN="$(command -v cat)"
typeset MOCK_CLIP_FILE="${TEST_TMPDIR}/mock-clipboard.txt"
cat > "${STUB_LINUX}/wl-copy" <<EOF
#!/bin/sh
exec "${CAT_BIN}" > "${MOCK_CLIP_FILE}"
EOF
cat > "${STUB_LINUX}/wl-paste" <<EOF
#!/bin/sh
exec "${CAT_BIN}" "${MOCK_CLIP_FILE}"
EOF
chmod 0755 "${STUB_LINUX}/wl-copy" "${STUB_LINUX}/wl-paste"
verify_alias_dump "synthetic-linux-portable" "linux" "${STUB_LINUX}" "once"

# Exercise fallback clipcopy / clippaste end-to-end against mock wl-copy / wl-paste
typeset CLIP_TEST_SCRIPT="${TEST_TMPDIR}/test_clip.zsh"
cat > "${CLIP_TEST_SCRIPT}" <<'EOF'
emulate -L zsh
setopt err_exit
source "$1"
printf '%s' "wayland-clip-payload" | clipcopy
clippaste
EOF
typeset clip_roundtrip=""
clip_roundtrip="$(PATH="${STUB_LINUX}" "${ZSH_EXEC}" -f "${CLIP_TEST_SCRIPT}" "${PLUGIN_FILE}")"
assert_eq "synthetic-linux: fallback clipcopy/clippaste roundtrip via wl-copy/wl-paste" "${clip_roundtrip}" "wayland-clip-payload"

# Verify bat -> batcat -> cat fallback when only cat is present
typeset STUB_MIN_CAT="${TEST_TMPDIR}/stub-min-cat"
mkdir -p "${STUB_MIN_CAT}"
make_stub "${STUB_MIN_CAT}" "cat"
typeset B_CAT_SCRIPT="${TEST_TMPDIR}/test_b_cat.zsh"
cat > "${B_CAT_SCRIPT}" <<'EOF'
emulate -L zsh
zmodload zsh/parameter 2>/dev/null || true
source "$1"
print -r -- "${aliases[B]:-}"
EOF
typeset b_cat_val=""
b_cat_val="$(PATH="${STUB_MIN_CAT}" "${ZSH_EXEC}" -f "${B_CAT_SCRIPT}" "${PLUGIN_FILE}")"
assert_eq "synthetic-minimal: B falls back to cat when bat and batcat absent" "${b_cat_val}" "cat"

# Verify xclip and xsel fallback priority branches
typeset STUB_XCLIP="${TEST_TMPDIR}/stub-xclip"
mkdir -p "${STUB_XCLIP}"
cat > "${STUB_XCLIP}/xclip" <<'EOF'
#!/bin/sh
printf 'xclip:%s' "$*"
EOF
chmod 0755 "${STUB_XCLIP}/xclip"
typeset XCLIP_TEST_SCRIPT="${TEST_TMPDIR}/test_xclip.zsh"
cat > "${XCLIP_TEST_SCRIPT}" <<'EOF'
emulate -L zsh
source "$1"
clippaste
EOF
typeset xclip_out=""
xclip_out="$(PATH="${STUB_XCLIP}" "${ZSH_EXEC}" -f "${XCLIP_TEST_SCRIPT}" "${PLUGIN_FILE}")"
assert_eq "synthetic-x11: clippaste falls back to xclip -selection clipboard -o" "${xclip_out}" "xclip:-selection clipboard -o"

typeset STUB_XSEL="${TEST_TMPDIR}/stub-xsel"
mkdir -p "${STUB_XSEL}"
cat > "${STUB_XSEL}/xsel" <<'EOF'
#!/bin/sh
printf 'xsel:%s' "$*"
EOF
chmod 0755 "${STUB_XSEL}/xsel"
typeset xsel_out=""
xsel_out="$(PATH="${STUB_XSEL}" "${ZSH_EXEC}" -f "${XCLIP_TEST_SCRIPT}" "${PLUGIN_FILE}")"
assert_eq "synthetic-x11: clippaste falls back to xsel --clipboard --output" "${xsel_out}" "xsel:--clipboard --output"

print -r -- "[test_zsh_alias_bij] Suite (d): Powerlevel10k Instant Prompt zero-byte stdout/stderr"
check_zero_io() {
  local label="$1"
  local use_empty_path="$2"
  local snippet_file="$3"
  local out_file="${TEST_TMPDIR}/io.out"
  local err_file="${TEST_TMPDIR}/io.err"
  local rc=0

  if [[ "${use_empty_path}" == "empty" ]]; then
    PATH="" "${ZSH_EXEC}" -f "${snippet_file}" "${PLUGIN_FILE}" >"${out_file}" 2>"${err_file}" || rc=$?
  else
    "${ZSH_EXEC}" -f "${snippet_file}" "${PLUGIN_FILE}" >"${out_file}" 2>"${err_file}" || rc=$?
  fi

  local out_bytes err_bytes
  out_bytes="$(wc -c < "${out_file}")"
  err_bytes="$(wc -c < "${err_file}")"
  out_bytes="${out_bytes//[[:space:]]/}"
  err_bytes="${err_bytes//[[:space:]]/}"

  assert_eq "${label}: exit code 0" "${rc}" "0"
  assert_eq "${label}: 0 bytes stdout" "${out_bytes}" "0"
  assert_eq "${label}: 0 bytes stderr" "${err_bytes}" "0"
}

typeset IO_LOAD_SCRIPT="${TEST_TMPDIR}/io_load.zsh"
cat > "${IO_LOAD_SCRIPT}" <<'EOF'
source "$1"
source "$1"
EOF

typeset IO_OPTOUT_SCRIPT="${TEST_TMPDIR}/io_optout.zsh"
cat > "${IO_OPTOUT_SCRIPT}" <<'EOF'
zstyle ':omz:plugins:zsh-alias-bij' aliases no
source "$1"
zsh_alias_bij_plugin_unload
EOF

typeset IO_UNLOAD_SCRIPT="${TEST_TMPDIR}/io_unload.zsh"
cat > "${IO_UNLOAD_SCRIPT}" <<'EOF'
source "$1"
zsh_alias_bij_plugin_unload
EOF

check_zero_io "p10k normal PATH load+re-source" "normal" "${IO_LOAD_SCRIPT}"
check_zero_io "p10k empty PATH=\"\" load+re-source" "empty" "${IO_LOAD_SCRIPT}"
check_zero_io "p10k zstyle opt-out + unload" "normal" "${IO_OPTOUT_SCRIPT}"
check_zero_io "p10k normal load + unload" "normal" "${IO_UNLOAD_SCRIPT}"
check_zero_io "p10k empty PATH=\"\" load + unload" "empty" "${IO_UNLOAD_SCRIPT}"

# Verify empty PATH="" still registers all 26 aliases cleanly
typeset EMPTY_PATH_CHECK="${TEST_TMPDIR}/empty_path_check.zsh"
cat > "${EMPTY_PATH_CHECK}" <<'EOF'
emulate -L zsh
zmodload zsh/parameter 2>/dev/null || true
unalias -a
source "$1"
print -r -- "${#aliases}:${#galiases}:${aliases[B]:-}:${aliases[D]:-}:${galiases[G]:-}:${galiases[W]:-}"
EOF
typeset empty_path_res=""
empty_path_res="$(PATH="" "${ZSH_EXEC}" -f "${EMPTY_PATH_CHECK}" "${PLUGIN_FILE}")"
assert_eq "empty PATH=\"\" registers 7+19 canonical/portable aliases" "${empty_path_res}" "7:19:bat:fd:| grep --color=auto:| wc -l"

print -r -- "[test_zsh_alias_bij] Suite (e): Strict Zsh options matrix"
typeset STRICT_OPT_SCRIPT="${TEST_TMPDIR}/strict_opts.zsh"
cat > "${STRICT_OPT_SCRIPT}" <<'EOF'
unalias -a
setopt nounset ksh_arrays sh_word_split err_exit no_function_argzero
zmodload zsh/parameter 2>/dev/null || true
source "$1"
source "$1"
# Confirm caller options were NOT mutated by sourcing the plugin
if [[ ! -o nounset || ! -o ksh_arrays || ! -o sh_word_split || ! -o err_exit || -o function_argzero ]]; then
  print -u2 -- "caller options mutated"
  exit 11
fi
# Confirm all 26 aliases exist (use [@] because ksh_arrays is active in caller!)
if [[ "${#aliases[@]}" -ne 7 || "${#galiases[@]}" -ne 19 ]]; then
  print -u2 -- "unexpected counts: ${#aliases[@]} ${#galiases[@]}"
  exit 12
fi
zsh_alias_bij_plugin_unload
if [[ "${#aliases[@]}" -ne 0 || "${#galiases[@]}" -ne 0 ]]; then
  print -u2 -- "aliases remained after unload: ${#aliases[@]} ${#galiases[@]}"
  exit 13
fi
EOF

check_zero_io "strict options (all 5 combined) normal PATH" "normal" "${STRICT_OPT_SCRIPT}"
check_zero_io "strict options (all 5 combined) empty PATH=\"\"" "empty" "${STRICT_OPT_SCRIPT}"

typeset single_opt=""
typeset single_script=""
for single_opt in nounset ksh_arrays sh_word_split err_exit no_function_argzero; do
  single_script="${TEST_TMPDIR}/strict_${single_opt}.zsh"
  cat > "${single_script}" <<EOF
setopt ${single_opt}
source "\$1"
zsh_alias_bij_plugin_unload
EOF
  check_zero_io "strict option '${single_opt}' solo" "normal" "${single_script}"
done

print -r -- "[test_zsh_alias_bij] Suite (f): zstyle opt-out and zsh_alias_bij_plugin_unload ownership"
typeset OPTOUT_VERIFY_SCRIPT="${TEST_TMPDIR}/optout_verify.zsh"
cat > "${OPTOUT_VERIFY_SCRIPT}" <<'EOF'
emulate -L zsh
zmodload zsh/parameter 2>/dev/null || true
unalias -a
zstyle ':omz:plugins:zsh-alias-bij' aliases no
source "$1"
print -r -- "${#aliases}:${#galiases}:${+functions[clipcopy]}:${+functions[clippaste]}:${+functions[zsh_alias_bij_plugin_unload]}"
zsh_alias_bij_plugin_unload
print -r -- "post:${+functions[zsh_alias_bij_plugin_unload]}"
EOF
typeset optout_out=""
optout_out="$("${ZSH_EXEC}" -f "${OPTOUT_VERIFY_SCRIPT}" "${PLUGIN_FILE}")"
assert_eq "zstyle opt-out registers 0 aliases, 0 fallbacks, and exposes clean unload" "${optout_out}" $'0:0:0:0:1\npost:0'

typeset OPTIN_VERIFY_SCRIPT="${TEST_TMPDIR}/optin_verify.zsh"
cat > "${OPTIN_VERIFY_SCRIPT}" <<'EOF'
emulate -L zsh
zmodload zsh/parameter 2>/dev/null || true
unalias -a
zstyle ':omz:plugins:zsh-alias-bij' aliases yes
source "$1"
print -r -- "${#aliases}:${#galiases}"
EOF
typeset optin_out=""
optin_out="$("${ZSH_EXEC}" -f "${OPTIN_VERIFY_SCRIPT}" "${PLUGIN_FILE}")"
assert_eq "zstyle aliases yes registers full 7+19 bijection" "${optin_out}" "7:19"

# Teardown preserves pre-existing user aliases, Zsh default aliases, and OMZ clipcopy/clippaste
typeset UNLOAD_OMZ_SCRIPT="${TEST_TMPDIR}/unload_omz.zsh"
cat > "${UNLOAD_OMZ_SCRIPT}" <<'EOF'
emulate -L zsh
zmodload zsh/parameter 2>/dev/null || true
unalias -a
alias ll='ls -la'
alias -g MYPIPE='| cat'
function clipcopy { print -r -- "omz-clipcopy"; }
function clippaste { print -r -- "omz-clippaste"; }
source "$1"
# Verify OMZ clipboard helpers were not clobbered
local pre_cc pre_cp
pre_cc="$(clipcopy)"
pre_cp="$(clippaste)"
zsh_alias_bij_plugin_unload
local post_cc post_cp
post_cc="$(clipcopy)"
post_cp="$(clippaste)"
print -r -- "pre=${pre_cc}/${pre_cp}|post=${post_cc}/${post_cp}|cmd=${#aliases}|glob=${#galiases}|ll=${aliases[ll]:-}|mp=${galiases[MYPIPE]:-}|unload=${+functions[zsh_alias_bij_plugin_unload]}|state=${+_ZSH_ALIAS_BIJ_CMD_KEYS}${+_ZSH_ALIAS_BIJ_GLOBAL_KEYS}${+_ZSH_ALIAS_BIJ_OWNED_FUNCS}${+_ZSH_ALIAS_BIJ_PLUGIN_DIR}"
# Re-source after unload restores full bijection cleanly
source "$1"
print -r -- "resourced=${#aliases}:${#galiases}"
EOF
typeset unload_omz_out=""
unload_omz_out="$("${ZSH_EXEC}" -f "${UNLOAD_OMZ_SCRIPT}" "${PLUGIN_FILE}")"
assert_eq "unload preserves user aliases + OMZ clipcopy/clippaste and cleans state" "${unload_omz_out}" $'pre=omz-clipcopy/omz-clippaste|post=omz-clipcopy/omz-clippaste|cmd=1|glob=1|ll=ls -la|mp=| cat|unload=0|state=0000\nresourced=8:20'

# Verify Zsh built-in default aliases (run-help, which-command) are untouched across load/unload
typeset DEFAULT_ALIASES_SCRIPT="${TEST_TMPDIR}/default_aliases.zsh"
cat > "${DEFAULT_ALIASES_SCRIPT}" <<'EOF'
emulate -L zsh
zmodload zsh/parameter 2>/dev/null || true
local rh_before="${aliases[run-help]:-}"
local wc_before="${aliases[which-command]:-}"
source "$1"
zsh_alias_bij_plugin_unload
print -r -- "${aliases[run-help]:-}:${aliases[which-command]:-}|${rh_before}:${wc_before}"
EOF
typeset def_out=""
def_out="$("${ZSH_EXEC}" -f "${DEFAULT_ALIASES_SCRIPT}" "${PLUGIN_FILE}")"
typeset def_after="${def_out%%|*}"
typeset def_before="${def_out#*|}"
assert_eq "load and unload preserve Zsh default aliases (run-help, which-command)" "${def_after}" "${def_before}"

# Body-ownership check: if user overrides fallback clipcopy or a plugin alias
# after load, unload must preserve user-owned definitions while removing untouched ones.
typeset UNLOAD_OWNERSHIP_SCRIPT="${TEST_TMPDIR}/unload_ownership.zsh"
cat > "${UNLOAD_OWNERSHIP_SCRIPT}" <<'EOF'
emulate -L zsh
zmodload zsh/parameter 2>/dev/null || true
unalias -a
source "$1"
# Re-source once to confirm fallback ownership survives re-sourcing
source "$1"
# User overrides clipcopy and aliases B and A
function clipcopy { print -r -- "user-clipcopy"; }
alias B='user-bat'
alias -g A='| user-awk'
zsh_alias_bij_plugin_unload
print -r -- "cmd=${#aliases}|glob=${#galiases}|B=${aliases[B]:-}|A=${galiases[A]:-}|cc_fn=${+functions[clipcopy]}|cp_fn=${+functions[clippaste]}|cc_out=$(clipcopy)"
EOF
typeset unload_own_out=""
unload_own_out="$(PATH="" "${ZSH_EXEC}" -f "${UNLOAD_OWNERSHIP_SCRIPT}" "${PLUGIN_FILE}")"
assert_eq "unload checks body/value ownership before removing aliases or fallback helpers" "${unload_own_out}" "cmd=1|glob=1|B=user-bat|A=| user-awk|cc_fn=1|cp_fn=0|cc_out=user-clipcopy"

print -r -- "[test_zsh_alias_bij] Suite (g): Live replay of pipeline_smoke_tests from unix_az_vectors.json"
typeset -i SMOKE_COUNT=0
SMOKE_COUNT="$(jq -er '.pipeline_smoke_tests | length' "${VECTORS_FILE}")"
assert_eq "pipeline_smoke_tests count equals 12" "${SMOKE_COUNT}" "12"

typeset -i executed_smoke=0
typeset -i s_idx=0
typeset s_id="" s_cmd="" s_exp_out="" s_exp_rc=""
typeset missing_tool="" smoke_dir="" smoke_runner="" actual_out=""
typeset -i actual_rc=0
while [[ ${s_idx} -lt ${SMOKE_COUNT} ]]; do
  s_id="$(jq -er --argjson i "${s_idx}" '.pipeline_smoke_tests[$i].id' "${VECTORS_FILE}")"
  s_cmd="$(jq -er --argjson i "${s_idx}" '.pipeline_smoke_tests[$i].command' "${VECTORS_FILE}")"
  s_exp_out="$(jq -r --argjson i "${s_idx}" '.pipeline_smoke_tests[$i].expected_stdout' "${VECTORS_FILE}")"
  s_exp_rc="$(jq -er --argjson i "${s_idx}" '.pipeline_smoke_tests[$i].expected_exit_code' "${VECTORS_FILE}")"

  missing_tool=""
  while IFS= read -r req_tool; do
    [[ -z "${req_tool}" ]] && continue
    if ! command -v "${req_tool}" >/dev/null 2>&1; then
      missing_tool="${req_tool}"
      break
    fi
    # GNU parallel is required for --will-cite; skip if moreutils parallel shadows it.
    if [[ "${req_tool}" == "parallel" ]]; then
      if ! parallel --version 2>/dev/null | grep -q 'GNU parallel'; then
        missing_tool="gnu-parallel"
        break
      fi
    fi
  done < <(jq -r --argjson i "${s_idx}" '.pipeline_smoke_tests[$i].requires_tools[]' "${VECTORS_FILE}")

  if [[ -n "${missing_tool}" ]]; then
    skip "${s_id}: optional tool '${missing_tool}' not installed on host PATH"
    s_idx=$(( s_idx + 1 ))
    continue
  fi

  smoke_dir="${TEST_TMPDIR}/smoke-${s_idx}"
  mkdir -p "${smoke_dir}"
  smoke_runner="${smoke_dir}/run.zsh"
  {
    print -r -- "setopt aliases"
    print -r -- "source '${PLUGIN_FILE}'"
    print -r -- "${s_cmd}"
  } > "${smoke_runner}"

  actual_out=""
  actual_rc=0
  actual_out="$(cd "${smoke_dir}" && LC_ALL=C "${ZSH_EXEC}" -f "${smoke_runner}")" || actual_rc=$?

  if [[ ${actual_rc} -eq ${s_exp_rc} && "${actual_out}" == "${s_exp_out}" ]]; then
    pass "${s_id} (live execution)"
  else
    fail "${s_id} (rc=${actual_rc} expected ${s_exp_rc}; stdout='${actual_out}' expected '${s_exp_out}')"
  fi

  executed_smoke=$(( executed_smoke + 1 ))
  s_idx=$(( s_idx + 1 ))
done

# Ensure core POSIX + jq smoke tests always executed (at least smoke-01..06)
if [[ ${executed_smoke} -ge 6 ]]; then
  pass "core pipeline smoke coverage (${executed_smoke}/${SMOKE_COUNT} executed)"
else
  fail "too few pipeline smoke tests executed (${executed_smoke}/${SMOKE_COUNT}, expected >= 6)"
fi

# Live command-starter smoke test for B (bat / batcat / cat) in isolated temp dir
typeset B_SMOKE_DIR="${TEST_TMPDIR}/smoke-b"
mkdir -p "${B_SMOKE_DIR}"
print -r -- "bijection-line-1" > "${B_SMOKE_DIR}/sample.txt"
cat > "${B_SMOKE_DIR}/run.zsh" <<EOF
setopt aliases
source '${PLUGIN_FILE}'
B '${B_SMOKE_DIR}/sample.txt' | cat
EOF
typeset b_smoke_out=""
b_smoke_out="$("${ZSH_EXEC}" -f "${B_SMOKE_DIR}/run.zsh")"
assert_eq "live command-starter B outputs sample file content" "${b_smoke_out}" "bijection-line-1"

print -r -- "[test_zsh_alias_bij] Suite (h): Hermetic installer and uninstaller tests"
typeset INSTALL_SH="${REPO_ROOT}/scripts/install.sh"
typeset UNINSTALL_SH="${REPO_ROOT}/scripts/uninstall.sh"
typeset PLUGIN_DIR_CANON="${REPO_ROOT}/src/plugins/zsh-alias-bij"
PLUGIN_DIR_CANON="${PLUGIN_DIR_CANON:A}"

assert_eq "scripts/install.sh exists and is executable" "$( [[ -f "${INSTALL_SH}" && -x "${INSTALL_SH}" && ! -L "${INSTALL_SH}" ]] && print -r 1 || print -r 0 )" "1"
assert_eq "scripts/uninstall.sh exists and is executable" "$( [[ -f "${UNINSTALL_SH}" && -x "${UNINSTALL_SH}" && ! -L "${UNINSTALL_SH}" ]] && print -r 1 || print -r 0 )" "1"

# Static check: uninstall.sh must NEVER contain rm -rf
if grep -Fq 'rm -rf' "${UNINSTALL_SH}"; then
  fail "scripts/uninstall.sh must never contain 'rm -rf'"
else
  pass "scripts/uninstall.sh contains zero 'rm -rf' calls"
fi

# --help checks
typeset -i help_rc=0
"${INSTALL_SH}" --help >/dev/null 2>&1 || help_rc=$?
assert_eq "install.sh --help exits 0" "${help_rc}" "0"
help_rc=0
"${UNINSTALL_SH}" --help >/dev/null 2>&1 || help_rc=$?
assert_eq "uninstall.sh --help exits 0" "${help_rc}" "0"

# 1) --dry-run must not mutate filesystem or .zshrc
typeset DRY_HOME="${TEST_TMPDIR}/inst-dry"
mkdir -p "${DRY_HOME}"
cat > "${DRY_HOME}/.zshrc" <<'EOF'
export ZSH="$HOME/.oh-my-zsh"
plugins=(git docker)
EOF
typeset dry_before=""
dry_before="$(cat "${DRY_HOME}/.zshrc")"
"${INSTALL_SH}" --zsh-custom "${DRY_HOME}/custom" --zshrc "${DRY_HOME}/.zshrc" --dry-run >/dev/null
assert_eq "install --dry-run does not create custom/plugins/zsh-alias-bij" "$( [[ ! -e "${DRY_HOME}/custom/plugins/zsh-alias-bij" && ! -L "${DRY_HOME}/custom/plugins/zsh-alias-bij" ]] && print -r 1 || print -r 0 )" "1"
assert_eq "install --dry-run does not create backup" "$( [[ ! -e "${DRY_HOME}/.zshrc.zsh-alias-bij.bak" ]] && print -r 1 || print -r 0 )" "1"
assert_eq "install --dry-run leaves .zshrc unchanged" "$(cat "${DRY_HOME}/.zshrc")" "${dry_before}"

# 2) --no-zshrc links plugin without touching .zshrc and preserves user directory permissions
typeset NOZ_HOME="${TEST_TMPDIR}/inst-nozshrc"
mkdir -p "${NOZ_HOME}/custom"
chmod 0700 "${NOZ_HOME}/custom"
cat > "${NOZ_HOME}/.zshrc" <<'EOF'
plugins=(git)
EOF
"${INSTALL_SH}" --zsh-custom "${NOZ_HOME}/custom" --zshrc "${NOZ_HOME}/.zshrc" --no-zshrc >/dev/null
assert_eq "install --no-zshrc creates symlink" "$( [[ -L "${NOZ_HOME}/custom/plugins/zsh-alias-bij" ]] && print -r 1 || print -r 0 )" "1"
typeset noz_target="${NOZ_HOME}/custom/plugins/zsh-alias-bij"
assert_eq "install --no-zshrc symlink points to canonical plugin dir" "${noz_target:A}" "${PLUGIN_DIR_CANON}"
assert_eq "install --no-zshrc leaves .zshrc unmodified" "$(cat "${NOZ_HOME}/.zshrc")" "plugins=(git)"
typeset custom_mode=""
custom_mode="$(python3 -c 'import os,stat,sys; print(oct(stat.S_IMODE(os.stat(sys.argv[1]).st_mode)))' "${NOZ_HOME}/custom")"
assert_eq "install preserves pre-existing user directory mode (0o700, never chmod 755)" "${custom_mode}" "0o700"

# 3) Fresh install, backup-once, 0600 atomic write, idempotent re-install, clean uninstall
typeset S1_HOME="${TEST_TMPDIR}/inst-single"
mkdir -p "${S1_HOME}"
cat > "${S1_HOME}/.zshrc" <<'EOF'
# User zshrc
# plugins=(commented-out)
plugins=(git docker) # keep comment
EOF
typeset s1_orig=""
s1_orig="$(cat "${S1_HOME}/.zshrc")"
"${INSTALL_SH}" --zsh-custom "${S1_HOME}/custom" --zshrc "${S1_HOME}/.zshrc" >/dev/null
assert_eq "fresh install creates symlink" "$( [[ -L "${S1_HOME}/custom/plugins/zsh-alias-bij" ]] && print -r 1 || print -r 0 )" "1"
assert_eq "fresh install creates one-time backup matching original" "$(cat "${S1_HOME}/.zshrc.zsh-alias-bij.bak")" "${s1_orig}"
assert_eq "fresh install updates single-line plugins=(...) preserving comment" "$(grep '^plugins=' "${S1_HOME}/.zshrc")" "plugins=(git docker zsh-alias-bij) # keep comment"
typeset zshrc_mode=""
zshrc_mode="$(python3 -c 'import os,stat,sys; print(oct(stat.S_IMODE(os.stat(sys.argv[1]).st_mode)))' "${S1_HOME}/.zshrc")"
assert_eq "atomic mktemp .zshrc update uses 0o600 permissions" "${zshrc_mode}" "0o600"

# Idempotent re-install must not duplicate token or clobber original backup
typeset s1_after_first=""
s1_after_first="$(cat "${S1_HOME}/.zshrc")"
"${INSTALL_SH}" --zsh-custom "${S1_HOME}/custom" --zshrc "${S1_HOME}/.zshrc" >/dev/null
assert_eq "idempotent re-install leaves .zshrc identical" "$(cat "${S1_HOME}/.zshrc")" "${s1_after_first}"
assert_eq "idempotent re-install preserves original backup untouched" "$(cat "${S1_HOME}/.zshrc.zsh-alias-bij.bak")" "${s1_orig}"

# Uninstall --dry-run must not mutate anything
"${UNINSTALL_SH}" --zsh-custom "${S1_HOME}/custom" --zshrc "${S1_HOME}/.zshrc" --dry-run >/dev/null
assert_eq "uninstall --dry-run keeps symlink intact" "$( [[ -L "${S1_HOME}/custom/plugins/zsh-alias-bij" ]] && print -r 1 || print -r 0 )" "1"
assert_eq "uninstall --dry-run keeps .zshrc intact" "$(cat "${S1_HOME}/.zshrc")" "${s1_after_first}"

# Real uninstall removes symlink and plugin token cleanly
"${UNINSTALL_SH}" --zsh-custom "${S1_HOME}/custom" --zshrc "${S1_HOME}/.zshrc" >/dev/null
assert_eq "uninstall removes verified symlink" "$( [[ ! -L "${S1_HOME}/custom/plugins/zsh-alias-bij" && ! -e "${S1_HOME}/custom/plugins/zsh-alias-bij" ]] && print -r 1 || print -r 0 )" "1"
assert_eq "uninstall removes zsh-alias-bij from single-line plugins=(...)" "$(grep '^plugins=' "${S1_HOME}/.zshrc")" "plugins=(git docker) # keep comment"

# Idempotent re-uninstall succeeds cleanly
"${UNINSTALL_SH}" --zsh-custom "${S1_HOME}/custom" --zshrc "${S1_HOME}/.zshrc" >/dev/null
assert_eq "idempotent re-uninstall leaves .zshrc unchanged" "$(grep '^plugins=' "${S1_HOME}/.zshrc")" "plugins=(git docker) # keep comment"

# 4) Multi-line plugins=(...) install, idempotence, and clean uninstall
typeset ML_HOME="${TEST_TMPDIR}/inst-multiline"
mkdir -p "${ML_HOME}"
cat > "${ML_HOME}/.zshrc" <<'EOF'
plugins=(
  git
  # zsh-alias-bij in comment should not fool parser
  docker
)
EOF
typeset ml_orig=""
ml_orig="$(cat "${ML_HOME}/.zshrc")"
"${INSTALL_SH}" --zsh-custom "${ML_HOME}/custom" --zshrc "${ML_HOME}/.zshrc" >/dev/null
typeset ml_after=""
ml_after="$(cat "${ML_HOME}/.zshrc")"
assert_eq "multi-line install inserts zsh-alias-bij line" "$(grep -c '^  zsh-alias-bij$' "${ML_HOME}/.zshrc")" "1"
"${INSTALL_SH}" --zsh-custom "${ML_HOME}/custom" --zshrc "${ML_HOME}/.zshrc" >/dev/null
assert_eq "multi-line re-install is idempotent" "$(cat "${ML_HOME}/.zshrc")" "${ml_after}"
"${UNINSTALL_SH}" --zsh-custom "${ML_HOME}/custom" --zshrc "${ML_HOME}/.zshrc" >/dev/null
assert_eq "multi-line uninstall restores exact original .zshrc" "$(cat "${ML_HOME}/.zshrc")" "${ml_orig}"

# 5) Security tests: uninstall.sh MUST refuse foreign directories and foreign/dangling symlinks
typeset SEC_HOME="${TEST_TMPDIR}/inst-sec"
mkdir -p "${SEC_HOME}/custom/plugins/zsh-alias-bij" "${SEC_HOME}/foreign-target"
print -r -- "precious-user-data" > "${SEC_HOME}/custom/plugins/zsh-alias-bij/keep.txt"
print -r -- "external-canary" > "${SEC_HOME}/foreign-target/canary.txt"

typeset -i sec_rc=0
"${UNINSTALL_SH}" --zsh-custom "${SEC_HOME}/custom" --no-zshrc >/dev/null 2>&1 || sec_rc=$?
assert_eq "security: uninstall refuses to remove non-symlink directory (non-zero rc)" "$( [[ ${sec_rc} -ne 0 ]] && print -r 1 || print -r 0 )" "1"
assert_eq "security: non-symlink directory contents remain intact" "$(cat "${SEC_HOME}/custom/plugins/zsh-alias-bij/keep.txt")" "precious-user-data"

sec_rc=0
"${INSTALL_SH}" --zsh-custom "${SEC_HOME}/custom" --no-zshrc >/dev/null 2>&1 || sec_rc=$?
assert_eq "security: install refuses to overwrite existing non-symlink directory" "$( [[ ${sec_rc} -ne 0 ]] && print -r 1 || print -r 0 )" "1"

# Foreign symlink pointing outside $REPO_DIR/src/plugins/zsh-alias-bij
typeset SEC_LINK_HOME="${TEST_TMPDIR}/inst-sec-link"
mkdir -p "${SEC_LINK_HOME}/custom/plugins"
ln -s -- "${SEC_HOME}/foreign-target" "${SEC_LINK_HOME}/custom/plugins/zsh-alias-bij"

sec_rc=0
"${UNINSTALL_SH}" --zsh-custom "${SEC_LINK_HOME}/custom" --no-zshrc >/dev/null 2>&1 || sec_rc=$?
assert_eq "security: uninstall refuses foreign symlink pointing outside repo plugin dir" "$( [[ ${sec_rc} -ne 0 ]] && print -r 1 || print -r 0 )" "1"
assert_eq "security: foreign symlink was NOT removed" "$( [[ -L "${SEC_LINK_HOME}/custom/plugins/zsh-alias-bij" ]] && print -r 1 || print -r 0 )" "1"
assert_eq "security: foreign target contents remain intact" "$(cat "${SEC_HOME}/foreign-target/canary.txt")" "external-canary"

sec_rc=0
"${INSTALL_SH}" --zsh-custom "${SEC_LINK_HOME}/custom" --no-zshrc >/dev/null 2>&1 || sec_rc=$?
assert_eq "security: install refuses to overwrite foreign symlink" "$( [[ ${sec_rc} -ne 0 ]] && print -r 1 || print -r 0 )" "1"

# Dangling symlink pointing to nonexistent external path
typeset SEC_DANGLE_HOME="${TEST_TMPDIR}/inst-sec-dangle"
mkdir -p "${SEC_DANGLE_HOME}/custom/plugins"
ln -s -- "${TEST_TMPDIR}/does-not-exist-foreign" "${SEC_DANGLE_HOME}/custom/plugins/zsh-alias-bij"
sec_rc=0
"${UNINSTALL_SH}" --zsh-custom "${SEC_DANGLE_HOME}/custom" --no-zshrc >/dev/null 2>&1 || sec_rc=$?
assert_eq "security: uninstall refuses dangling foreign symlink" "$( [[ ${sec_rc} -ne 0 ]] && print -r 1 || print -r 0 )" "1"
assert_eq "security: dangling foreign symlink was NOT removed" "$( [[ -L "${SEC_DANGLE_HOME}/custom/plugins/zsh-alias-bij" ]] && print -r 1 || print -r 0 )" "1"

print -r -- ""
print -r -- "[test_zsh_alias_bij] Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed, ${SKIP_COUNT} skipped."
if [[ ${FAIL_COUNT} -ne 0 ]]; then
  exit 1
fi
exit 0
