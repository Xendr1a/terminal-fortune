# terminal-fortune runtime, sourced from ~/.zshrc.
# Builtins only: no forks, no external commands, no command substitutions.
typeset -g _TF_DIR=${${(%):-%x}:A:h}

# mood picks colour and the within-tone sampling weight; tone keeps 70/30.
typeset -gA _TF_MOOD_WEIGHT=(得意 2 摆烂 2 冲锋 1 冷静 2 诗词 2 悲 2)
typeset -gA _TF_MOOD_COLOR=(得意 198 摆烂 109 冲锋 202 冷静 44 诗词 179 悲 110)
typeset -ga _TF_MOOD_ORDER=(得意 摆烂 冲锋 冷静 诗词 悲)

# Pick one poem. Empty or 诗词 = all poems; 悲 = only 悲-tagged lines.
# Sets REPLY, _TF_SOURCE, _TF_TONE=poem and _TF_MOOD_RESULT (诗词|悲).
_terminal_fortune_pick_poem() {
  emulate -L zsh
  local mood_filter=$1
  local data=$_TF_DIR/fortune-data.zsh
  [[ -r $data ]] || return 1
  (( ${+_TF_POEM_TEXT} )) || source "$data" || return 1

  local -i n=${#_TF_POEM_TEXT} i total=0 target=0 acc=0
  (( n > 0 )) || return 1
  for (( i = 1; i <= n; i++ )); do
    [[ -n $mood_filter && $mood_filter != 诗词 && ${_TF_POEM_MOOD[i]} != $mood_filter ]] && continue
    (( total++ ))
  done
  (( total > 0 )) || return 1

  target=$(( (RANDOM * 32768 + RANDOM) % total + 1 ))
  for (( i = 1; i <= n; i++ )); do
    [[ -n $mood_filter && $mood_filter != 诗词 && ${_TF_POEM_MOOD[i]} != $mood_filter ]] && continue
    (( acc++ ))
    if (( target <= acc )); then
      REPLY=${_TF_POEM_TEXT[i]}
      _TF_SOURCE=${_TF_POEM_SOURCE[i]}
      _TF_TONE=poem
      _TF_MOOD_RESULT=${_TF_POEM_MOOD[i]}
      return 0
    fi
  done
  return 1
}

# Pick one fortune. Sets REPLY, _TF_TONE, _TF_MOOD_RESULT and _TF_SOURCE.
_terminal_fortune_pick() {
  emulate -L zsh
  local data=$_TF_DIR/fortune-data.zsh
  [[ -r $data ]] || return 1

  if (( ! ${+_TF_TEXT} )); then
    source "$data" || return 1
  fi

  _TF_SOURCE=''

  # Filters: environment wins, then install-time markers.
  local tone_filter=${TERMINAL_FORTUNE_TONE:-} mood_filter=${TERMINAL_FORTUNE_MOOD:-} mood tone
  if [[ -z $tone_filter ]]; then
    if [[ -e $_TF_DIR/tone-comfort ]]; then
      tone_filter=comfort
    elif [[ -e $_TF_DIR/tone-roast ]]; then
      tone_filter=roast
    fi
  fi
  case $tone_filter in
    comfort|roast) ;;
    *) tone_filter='' ;;
  esac
  if [[ -z $mood_filter ]]; then
    for mood in "${_TF_MOOD_ORDER[@]}"; do
      if [[ -e $_TF_DIR/mood-$mood ]]; then
        mood_filter=$mood
        break
      fi
    done
  fi
  case $mood_filter in
    得意|摆烂|冲锋|冷静|诗词|悲) ;;
    *) mood_filter='' ;;
  esac

  local -i pct=${TERMINAL_FORTUNE_COMFORT:-70}
  (( pct < 0 )) && pct=0
  (( pct > 100 )) && pct=100

  # Poems: an explicit poem mood wins; otherwise mix one into 1 in 5 default draws.
  # An explicit tone filter keeps the old comfort/roast pool only.
  local -i poem=0
  if [[ $mood_filter == 诗词 || $mood_filter == 悲 ]]; then
    [[ -z $tone_filter ]] || return 1
    poem=1
  elif [[ -z $mood_filter && -z $tone_filter ]]; then
    (( (RANDOM * 32768 + RANDOM) % 5 == 0 )) && poem=1
  fi
  if (( poem )); then
    _terminal_fortune_pick_poem "$mood_filter"
    return
  fi

  # Choose tone. A mood filter restricts which tones are eligible.
  local -a eligible=()
  if [[ -n $mood_filter ]]; then
    for mood in "${_TF_COMFORT_MOODS[@]}"; do
      [[ $mood == $mood_filter ]] && { eligible+=(comfort); break; }
    done
    for mood in "${_TF_ROAST_MOODS[@]}"; do
      [[ $mood == $mood_filter ]] && { eligible+=(roast); break; }
    done
    if [[ -n $tone_filter ]]; then
      local -i has_tone=0
      for mood in "${eligible[@]}"; do
        [[ $mood == $tone_filter ]] && has_tone=1
      done
      (( has_tone )) || return 1
      tone=$tone_filter
    elif (( ${#eligible} == 1 )); then
      tone=$eligible[1]
    elif (( ${#eligible} == 2 )); then
      if (( (RANDOM * 32768 + RANDOM) % 100 < pct )); then
        tone=comfort
      else
        tone=roast
      fi
    else
      return 1
    fi
  elif [[ -n $tone_filter ]]; then
    tone=$tone_filter
  elif (( (RANDOM * 32768 + RANDOM) % 100 < pct )); then
    tone=comfort
  else
    tone=roast
  fi

  local -a tone_moods tone_mood_counts
  if [[ $tone == comfort ]]; then
    tone_moods=( "${_TF_COMFORT_MOODS[@]}" )
    tone_mood_counts=( "${_TF_COMFORT_MOOD_COUNTS[@]}" )
  else
    tone_moods=( "${_TF_ROAST_MOODS[@]}" )
    tone_mood_counts=( "${_TF_ROAST_MOOD_COUNTS[@]}" )
  fi

  # 1) Pick a mood: entry count in this tone × mood weight.
  local -i total_mood=0 target=0 acc=0 i
  for (( i = 1; i <= ${#tone_moods}; i++ )); do
    mood=${tone_moods[i]}
    [[ -n $mood_filter && $mood != $mood_filter ]] && continue
    (( total_mood += _TF_MOOD_WEIGHT[$mood] * tone_mood_counts[i] ))
  done
  (( total_mood > 0 )) || return 1
  target=$(( (RANDOM * 32768 + RANDOM) % total_mood + 1 ))

  local picked_mood=''
  for (( i = 1; i <= ${#tone_moods}; i++ )); do
    mood=${tone_moods[i]}
    [[ -n $mood_filter && $mood != $mood_filter ]] && continue
    (( acc += _TF_MOOD_WEIGHT[$mood] * tone_mood_counts[i] ))
    if (( target <= acc )); then
      picked_mood=$mood
      break
    fi
  done
  [[ -n $picked_mood ]] || return 1

  # 2) Pick a sentence inside tone+mood by the existing per-line weight.
  local -i total=0 n=${#_TF_TEXT}
  for (( i = 1; i <= n; i++ )); do
    [[ $_TF_TONE_TAG[i] == $tone && $_TF_MOOD[i] == $picked_mood ]] || continue
    (( total += _TF_WEIGHT[i] ))
  done
  (( total > 0 )) || return 1
  target=$(( (RANDOM * 32768 + RANDOM) % total + 1 ))

  acc=0
  for (( i = 1; i <= n; i++ )); do
    [[ $_TF_TONE_TAG[i] == $tone && $_TF_MOOD[i] == $picked_mood ]] || continue
    (( acc += _TF_WEIGHT[i] ))
    if (( target <= acc )); then
      REPLY=$_TF_TEXT[i]
      _TF_TONE=$tone
      _TF_MOOD_RESULT=$picked_mood
      return 0
    fi
  done
  return 1
}

# Print one line, coloured by mood.
_terminal_fortune_print() {
  emulate -L zsh
  _terminal_fortune_pick || return 0

  local prefix=''
  if [[ -t 1 && -z ${NO_COLOR+x} && ! -e $_TF_DIR/nocolor ]]; then
    local code=${_TF_MOOD_COLOR[$_TF_MOOD_RESULT]:-}
    [[ -n $code ]] && prefix=$'\e[38;5;'${code}'m'
  fi

  if [[ -n $prefix ]]; then
    print -r -- "${prefix}${REPLY}"$'\e[0m'
  else
    print -r -- "$REPLY"
  fi
  if [[ -n ${_TF_SOURCE:-} ]]; then
    print -r -- "——${_TF_SOURCE}"
  fi
  return 0
}

# Autostart: interactive shells only, unless muted.
if [[ -o interactive ]] \
  && [[ ${TERMINAL_FORTUNE:-on} != off ]] \
  && [[ ! -e $_TF_DIR/muted ]]; then
  _terminal_fortune_print
fi
