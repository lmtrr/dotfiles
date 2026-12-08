# WezTerm shell integration for the tab bar and status line in .wezterm.lua.
# It sends pane user vars after each command:
#   WEZTERM_CMD          last command line
#   WEZTERM_CMD_STATUS   "running" or the exit code
#   WEZTERM_CMD_DURATION seconds, for example "12.4"
#   WEZTERM_GIT          "branch|ahead|changed"
# It also sends OSC 133 marks (prompt, input, output, exit code) for semantic zones,
# and OSC 7 with the cwd on each prompt.
# Source it at the END of ~/.zshrc (after oh-my-posh), so the exit code is still correct:
#   [[ -f ~/dotfiles/wezterm/shell-integration.zsh ]] && source ~/dotfiles/wezterm/shell-integration.zsh

[[ "$TERM_PROGRAM" == "WezTerm" ]] || return 0
zmodload zsh/datetime

__wezterm_set_user_var() {
  local encoded
  encoded=$(printf '%s' "$2" | base64 | tr -d '\n')
  if [[ -n "$TMUX" ]]; then
    printf '\033Ptmux;\033\033]1337;SetUserVar=%s=%s\007\033\\' "$1" "$encoded"
  else
    printf '\033]1337;SetUserVar=%s=%s\007' "$1" "$encoded"
  fi
}

__wezterm_git_info() {
  local branch ahead changed info=""
  branch=$(git symbolic-ref --short -q HEAD 2>/dev/null || git rev-parse --short HEAD 2>/dev/null)
  if [[ -n "$branch" ]]; then
    ahead=$(git rev-list --count '@{upstream}..HEAD' 2>/dev/null)
    changed=$(git --no-optional-locks status --porcelain 2>/dev/null | wc -l | tr -d ' ')
    info="$branch|${ahead:-0}|${changed:-0}"
  fi
  [[ "$info" == "$__wezterm_last_git" ]] && return
  __wezterm_last_git=$info
  __wezterm_set_user_var WEZTERM_GIT "$info"
}

__wezterm_osc7() {
  local LC_ALL=C
  local dir=$PWD encoded="" char hex i
  for (( i = 1; i <= ${#dir}; i++ )); do
    char=${dir[i]}
    if [[ "$char" == [A-Za-z0-9/._~-] ]]; then
      encoded+=$char
    else
      printf -v hex '%%%02X' "'$char"
      encoded+=$hex
    fi
  done
  printf '\033]7;file://%s%s\033\\' "$HOST" "$encoded"
}

__wezterm_preexec() {
  __wezterm_cmd_start=$EPOCHREALTIME
  __wezterm_set_user_var WEZTERM_CMD "${1%%$'\n'*}"
  __wezterm_set_user_var WEZTERM_CMD_STATUS running
  printf '\033]133;C;\007'
}

__wezterm_precmd() {
  local exit_code=$?
  if [[ -n "$__wezterm_cmd_start" ]]; then
    local duration=$(( EPOCHREALTIME - __wezterm_cmd_start ))
    # Duration first: WezTerm reads it when the status changes.
    __wezterm_set_user_var WEZTERM_CMD_DURATION "$(printf '%.1f' "$duration")"
    __wezterm_set_user_var WEZTERM_CMD_STATUS "$exit_code"
    unset __wezterm_cmd_start
    printf '\033]133;D;%s;aid=%s\007' "$exit_code" "$$"
  fi
  __wezterm_git_info
  __wezterm_osc7
  printf '\033]133;A;cl=m;aid=%s\007' "$$"
}

__wezterm_prompt_end_mark=$'%{\e]133;B\a%}'

# oh-my-posh sets PS1 in its own precmd hook, so the end mark is added after that hook.
# A static PS1 does not change, so add the mark only once.
__wezterm_prompt_end() {
  [[ "$PS1" == *"$__wezterm_prompt_end_mark" ]] && return
  PS1+=$__wezterm_prompt_end_mark
}

# Run first, so $? is the exit code of the command and not of another hook.
precmd_functions=(__wezterm_precmd ${precmd_functions:#__wezterm_precmd})
# Run last, after the hook that sets PS1.
precmd_functions=(${precmd_functions:#__wezterm_prompt_end} __wezterm_prompt_end)
preexec_functions=(__wezterm_preexec ${preexec_functions:#__wezterm_preexec})
