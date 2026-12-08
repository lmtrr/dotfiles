#!/usr/bin/env zsh
emulate -L zsh
setopt err_exit

script=${0:A:h:h}/wezterm/shell-integration.zsh
ESC=$'\e' BEL=$'\a'
prompt_end=$'%{\e]133;B\a%}'
tmp_root=$(mktemp -d)
trap 'rm -rf $tmp_root' EXIT

# Run the code in a subshell, in a new dir that is not a git repo.
# The hooks do not expect err_exit, so turn it off there.
in_shell() {
  (
    unsetopt err_exit
    cd "$(mktemp -d $tmp_root/XXXXXX)"
    export TERM_PROGRAM=WezTerm
    source $script
    eval "$1"
  )
}

fail() {
  print -u2 "FAIL: $1"
  exit 1
}

output=$(in_shell '__wezterm_preexec false; false || __wezterm_precmd')
[[ $output == *"${ESC}]133;C;${BEL}"* ]] || fail "preexec must print 133;C"
[[ $output == *"${ESC}]133;D;1;aid="*"${ESC}]133;A;cl=m;aid="* ]] || fail "precmd must print 133;D with the exit code, then 133;A"

output=$(in_shell '__wezterm_precmd')
[[ $output == *"${ESC}]133;A;cl=m;aid="* && $output != *"133;D"* ]] || fail "an empty command line must print 133;A and no 133;D"

output=$(in_shell 'mkdir "a b#c" && cd "a b#c" && __wezterm_precmd')
[[ $output == *"${ESC}]7;file://${HOST}"*"/a%20b%23c${ESC}\\"* ]] || fail "precmd must print OSC 7 with the percent-encoded cwd"

output=$(in_shell 'PS1="> "; __wezterm_prompt_end; __wezterm_prompt_end; print -rn -- $PS1')
[[ $output == "> ${prompt_end}" ]] || fail "the prompt must end with one 133;B mark"
