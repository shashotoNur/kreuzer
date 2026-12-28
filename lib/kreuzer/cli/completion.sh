# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/completion.sh - kreuzer completion bash|zsh|fish
#
# Depends on : cli/args.sh (cli_usage_err)
# Provides   : cli_completion
#
# The scripts only forward the words typed so far to `kreuzer __complete`, so
# the grammar exists in one place (cli/complete.sh) and cannot drift between
# shells. Heredocs are quoted: nothing in them is expanded here.

cli_completion() {
    case $1 in
        bash) completion_bash ;;
        zsh) completion_zsh ;;
        fish) completion_fish ;;
        *) cli_usage_err "usage: $APP completion bash|zsh|fish" ;;
    esac
}

# COMP_WORDS keeps the user's quoting, so backslashes and a leading quote are
# stripped from the current word before it is matched. Replies are escaped with
# %q, which is what makes "Eating out" complete as Eating\ out.
completion_bash() {
    cat <<'EOF'
# bash completion for kreuzer
_kreuzer() {
  local line cur
  local -a words
  words=("${COMP_WORDS[@]:1:COMP_CWORD}")
  cur=${words[-1]}
  cur=${cur//\\/}; cur=${cur#[\'\"]}
  words[${#words[@]}-1]=$cur
  COMPREPLY=()
  while IFS= read -r line; do
    [[ -n $line ]] && COMPREPLY+=("$(printf '%q' "$line")")
  done < <(command kreuzer __complete "${words[@]}" 2>/dev/null)
  return 0
}
complete -F _kreuzer kreuzer
EOF
}

completion_zsh() {
    cat <<'EOF'
#compdef kreuzer
_kreuzer() {
  local -a c
  c=("${(@f)$(command kreuzer __complete "${(@)words[2,CURRENT]}" 2>/dev/null)}")
  (( ${#c} )) && [[ -n ${c[1]} ]] && compadd -- "${c[@]}"
}
_kreuzer "$@"
EOF
}

completion_fish() {
    cat <<'EOF'
# fish completion for kreuzer
function __kreuzer_complete
    set -l words (commandline -opc)
    set -e words[1]
    command kreuzer __complete $words (commandline -ct) 2>/dev/null
end
complete -c kreuzer -f -a '(__kreuzer_complete)'
EOF
}
