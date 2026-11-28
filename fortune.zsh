# terminal-fortune runtime, sourced from ~/.zshrc.
# Builtins only: no forks, no external commands, no command substitutions.
typeset -g _TF_DIR=${${(%):-%x}:A:h}

# Pick one fortune. Sets REPLY (text) and _TF_TONE (comfort|roast).
_terminal_fortune_pick() {
  emulate -L zsh
  local data=$_TF_DIR/fortune-data.zsh
  [[ -r $data ]] || return 1

  if (( ! ${+_TF_COMFORT_TEXT} )); then
    source "$data" || return 1
  fi

  local -i pct=${TERMINAL_FORTUNE_COMFORT:-70}
  (( pct < 0 )) && pct=0
  (( pct > 100 )) && pct=100

  local -i total i target
  if (( (RANDOM * 32768 + RANDOM) % 100 < pct )); then
    _TF_TONE=comfort
    total=$_TF_COMFORT_TOTAL
  else
    _TF_TONE=roast
    total=$_TF_ROAST_TOTAL
  fi
  target=$(( (RANDOM * 32768 + RANDOM) % total + 1 ))

  if [[ $_TF_TONE == comfort ]]; then
    for (( i = 1; i <= ${#_TF_COMFORT_TEXT}; i++ )); do
      if (( target <= _TF_COMFORT_CUM[i] )); then
        REPLY=$_TF_COMFORT_TEXT[i]
        return 0
      fi
    done
  else
    for (( i = 1; i <= ${#_TF_ROAST_TEXT}; i++ )); do
      if (( target <= _TF_ROAST_CUM[i] )); then
        REPLY=$_TF_ROAST_TEXT[i]
        return 0
      fi
    done
  fi
  return 1
}

# Print one line: comfort in cyan/green, roast in yellow/magenta.
_terminal_fortune_print() {
  emulate -L zsh
  _terminal_fortune_pick || return 0

  local prefix='' code=0
  if [[ -t 1 && -z ${NO_COLOR+x} && ! -e $_TF_DIR/nocolor ]]; then
    if [[ $_TF_TONE == comfort ]]; then
      (( RANDOM % 2 )) && code=36 || code=32
    else
      (( RANDOM % 2 )) && code=33 || code=35
    fi
    prefix=$'\e['$code'm'
  fi

  if [[ -n $prefix ]]; then
    print -r -- "${prefix}${REPLY}"$'\e[0m'
  else
    print -r -- "$REPLY"
  fi
}

# Autostart: interactive shells only, unless muted.
if [[ -o interactive ]] \
  && [[ ${TERMINAL_FORTUNE:-on} != off ]] \
  && [[ ! -e $_TF_DIR/muted ]]; then
  _terminal_fortune_print
fi
