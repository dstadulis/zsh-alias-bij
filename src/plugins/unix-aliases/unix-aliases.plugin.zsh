# SPDX-License-Identifier: MIT
# unix-aliases.plugin.zsh — Formally verified A-Z Unix utility alias bijection
#
# Implements the 26-to-26 UpperLetter <-> CanonicalTool bijection specified in
# specs/UnixAliases/Bijection.lean and RFC-0001:
#   - 7 command-position starters in `aliases` (`B`, `D`, `F`, `O`, `Q`, `R`, `Z`)
#   - 19 global pipe filters/sinks in `galiases` (`A`, `C`, `E`, `G`, `H`, `I`,
#     `J`, `K`, `L`, `M`, `N`, `P`, `S`, `T`, `U`, `V`, `W`, `X`, `Y`)
#
# Aligned with the Zsh Plugin Standard:
#   https://wiki.zshell.dev/community/zsh_plugin_standard
#
# Guarantees:
#   - Zero bytes written to stdout/stderr during load (Powerlevel10k Instant Prompt safe)
#   - Zero subshell forks during initialization (pure `$commands` / `$functions` lookups)
#   - Safe under strict Zsh options (`nounset`, `ksh_arrays`, `sh_word_split`,
#     `err_exit`, `no_function_argzero`) and empty `PATH=""`
#   - Opt-out via `zstyle ':omz:plugins:unix-aliases' aliases no`
#   - Reversible teardown via `unix_aliases_plugin_unload`

() {
  emulate -L zsh
  zmodload zsh/parameter 2>/dev/null || true

  local plugin_file="${1:-}"
  if [[ -n "${plugin_file}" && "${plugin_file}" != /* ]]; then
    plugin_file="${PWD}/${plugin_file}"
  fi
  if [[ -n "${plugin_file}" ]]; then
    typeset -g _UNIX_ALIASES_PLUGIN_DIR="${plugin_file:A:h}"
  fi

  # Zsh Plugin Standard unload hook:
  # Removes only aliases defined by this plugin (matching tracked values) and
  # unfunctions fallback clipboard helpers only when their body still matches
  # the exact definition owned by this plugin.
  function unix_aliases_plugin_unload {
    emulate -L zsh
    zmodload zsh/parameter 2>/dev/null || true

    local key fn

    if [[ ${+_UNIX_ALIASES_CMD_KEYS} -eq 1 ]]; then
      for key in "${_UNIX_ALIASES_CMD_KEYS[@]}"; do
        if [[ -n "${aliases[$key]:-}" && "${aliases[$key]}" == "${_UNIX_ALIASES_CMD_MAP[$key]:-}" ]]; then
          unalias -- "${key}"
        fi
      done
    fi

    if [[ ${+_UNIX_ALIASES_GLOBAL_KEYS} -eq 1 ]]; then
      for key in "${_UNIX_ALIASES_GLOBAL_KEYS[@]}"; do
        if [[ -n "${galiases[$key]:-}" && "${galiases[$key]}" == "${_UNIX_ALIASES_GLOBAL_MAP[$key]:-}" ]]; then
          unalias -- "${key}"
        fi
      done
    fi

    if [[ ${+_UNIX_ALIASES_OWNED_FUNCS} -eq 1 ]]; then
      for fn in "${(@k)_UNIX_ALIASES_OWNED_FUNCS}"; do
        if [[ -n "${_UNIX_ALIASES_OWNED_FUNCS[$fn]:-}" && "${functions[$fn]:-}" == "${_UNIX_ALIASES_OWNED_FUNCS[$fn]}" ]]; then
          unfunction -- "${fn}"
        fi
      done
    fi

    unset \
      _UNIX_ALIASES_CMD_KEYS \
      _UNIX_ALIASES_GLOBAL_KEYS \
      _UNIX_ALIASES_CMD_MAP \
      _UNIX_ALIASES_GLOBAL_MAP \
      _UNIX_ALIASES_OWNED_FUNCS \
      _UNIX_ALIASES_PLUGIN_DIR

    if [[ -n "${functions[unix_aliases_plugin_unload]:-}" ]]; then
      unfunction -- unix_aliases_plugin_unload
    fi

    return 0
  }

  # Declarative Oh My Zsh style opt-out using exact plugin context.
  zstyle -T ':omz:plugins:unix-aliases' aliases || return 0

  # Initialize ownership tracking tables (preserve owned fallback function
  # signatures across idempotent re-sourcing).
  typeset -g -a _UNIX_ALIASES_CMD_KEYS
  typeset -g -a _UNIX_ALIASES_GLOBAL_KEYS
  typeset -g -A _UNIX_ALIASES_CMD_MAP
  typeset -g -A _UNIX_ALIASES_GLOBAL_MAP
  typeset -g -A _UNIX_ALIASES_OWNED_FUNCS

  _UNIX_ALIASES_CMD_KEYS=()
  _UNIX_ALIASES_GLOBAL_KEYS=()
  _UNIX_ALIASES_CMD_MAP=()
  _UNIX_ALIASES_GLOBAL_MAP=()

  # Minimal non-clobbering fallback clipboard helpers when sourced outside
  # Oh My Zsh (where lib/clipboard.zsh is not loaded). Never overrides an
  # existing function or executable on PATH.
  if [[ ${+functions[clipcopy]} -eq 0 && ${+commands[clipcopy]} -eq 0 ]]; then
    function clipcopy {
      emulate -L zsh
      : unix-aliases-fallback-clipcopy
      local -a cmd
      if [[ -n "${commands[pbcopy]:-}" ]]; then
        cmd=(pbcopy)
      elif [[ -n "${commands[wl-copy]:-}" ]]; then
        cmd=(wl-copy)
      elif [[ -n "${commands[xclip]:-}" ]]; then
        cmd=(xclip -selection clipboard)
      elif [[ -n "${commands[xsel]:-}" ]]; then
        cmd=(xsel --clipboard --input)
      else
        print -u2 -- "clipcopy: no supported clipboard utility found (pbcopy, wl-copy, xclip, xsel)"
        return 1
      fi
      if [[ $# -gt 0 ]]; then
        "${cmd[@]}" < "$1"
      else
        "${cmd[@]}"
      fi
    }
    _UNIX_ALIASES_OWNED_FUNCS[clipcopy]="${functions[clipcopy]}"
  fi

  if [[ ${+functions[clippaste]} -eq 0 && ${+commands[clippaste]} -eq 0 ]]; then
    function clippaste {
      emulate -L zsh
      : unix-aliases-fallback-clippaste
      if [[ -n "${commands[pbpaste]:-}" ]]; then
        pbpaste "$@"
      elif [[ -n "${commands[wl-paste]:-}" ]]; then
        wl-paste "$@"
      elif [[ -n "${commands[xclip]:-}" ]]; then
        xclip -selection clipboard -o "$@"
      elif [[ -n "${commands[xsel]:-}" ]]; then
        xsel --clipboard --output "$@"
      else
        print -u2 -- "clippaste: no supported clipboard utility found (pbpaste, wl-paste, xclip, xsel)"
        return 1
      fi
    }
    _UNIX_ALIASES_OWNED_FUNCS[clippaste]="${functions[clippaste]}"
  fi

  # Cross-platform binary resolution using pure hash-table lookups (zero forks).
  local bin_b bin_d bin_g bin_h bin_k bin_n bin_s bin_t bin_u bin_w

  if [[ -n "${commands[bat]:-}" ]]; then
    bin_b='bat'
  elif [[ -n "${commands[batcat]:-}" ]]; then
    bin_b='batcat'
  elif [[ -n "${commands[cat]:-}" ]]; then
    bin_b='cat'
  else
    bin_b='bat'
  fi

  if [[ -n "${commands[fd]:-}" ]]; then
    bin_d='fd'
  elif [[ -n "${commands[fdfind]:-}" ]]; then
    bin_d='fdfind'
  else
    bin_d='fd'
  fi

  if [[ -n "${commands[pcre2grep]:-}" ]]; then
    bin_g='pcre2grep'
  else
    bin_g='grep'
  fi

  if [[ -n "${commands[ghead]:-}" ]]; then
    bin_h='ghead'
  else
    bin_h='head'
  fi

  if [[ -n "${commands[gcut]:-}" ]]; then
    bin_k='gcut'
  else
    bin_k='cut'
  fi

  if [[ -n "${commands[gnl]:-}" ]]; then
    bin_n='gnl'
  else
    bin_n='nl'
  fi

  if [[ -n "${commands[gsort]:-}" ]]; then
    bin_s='gsort'
  else
    bin_s='sort'
  fi

  if [[ -n "${commands[gtail]:-}" ]]; then
    bin_t='gtail'
  else
    bin_t='tail'
  fi

  if [[ -n "${commands[guniq]:-}" ]]; then
    bin_u='guniq'
  else
    bin_u='uniq'
  fi

  if [[ -n "${commands[gwc]:-}" ]]; then
    bin_w='gwc'
  else
    bin_w='wc'
  fi

  # 7 command-position starters (`aliases` table)
  local -a cmd_pairs
  cmd_pairs=(
    'B' "${bin_b}"
    'D' "${bin_d}"
    'F' 'fzf'
    'O' 'clippaste'
    'Q' 'chronic'
    'R' 'rg'
    'Z' 'zi'
  )

  # 19 global pipe filters and sinks (`galiases` table)
  local -a global_pairs
  global_pairs=(
    'A' '| awk'
    'C' '| clipcopy'
    'E' '| sed -E'
    'G' "| ${bin_g} --color=auto"
    'H' "| ${bin_h}"
    'I' '| ifne'
    'J' '| jq'
    'K' "| ${bin_k}"
    'L' '| less -FRX'
    'M' '| mlr'
    'N' "| ${bin_n} -ba"
    'P' '| parallel'
    'S' "| ${bin_s}"
    'T' "| ${bin_t}"
    'U' "| ${bin_u}"
    'V' '| vipe'
    'W' "| ${bin_w} -l"
    'X' '| xargs'
    'Y' '| yq'
  )

  local key val
  for key val in "${cmd_pairs[@]}"; do
    alias -- "${key}=${val}"
    _UNIX_ALIASES_CMD_KEYS+=("${key}")
    _UNIX_ALIASES_CMD_MAP[${key}]="${val}"
  done

  for key val in "${global_pairs[@]}"; do
    alias -g -- "${key}=${val}"
    _UNIX_ALIASES_GLOBAL_KEYS+=("${key}")
    _UNIX_ALIASES_GLOBAL_MAP[${key}]="${val}"
  done

  return 0
} "${ZERO:-${(%):-%x}}"
