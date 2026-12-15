# herdr tab names, the tmux automatic-rename way (sourced by zsh, see default.nix):
#   at a prompt     -> basename of the directory (~ at home), like #{b:pane_current_path}
#   running a thing -> the program (aliases expanded, sudo/env skipped; ssh shows the host),
#                      only if it is still running after a moment, so `ls` does not flicker
# A tab renamed by hand keeps its name (tmux turns automatic-rename off the same way):
# only a tab whose label is its default number, or the last name set here, is renamed.
# `herdr-tab-auto` hands the current tab back to the automatic name.

[[ -n $HERDR_TAB_ID && -n $HERDR_BIN_PATH ]] || return 0

typeset -g _herdr_autoname_dir=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/herdr-autoname-$UID
typeset -g _herdr_autoname_pid=
mkdir -p -m 700 $_herdr_autoname_dir 2>/dev/null

# Rename the tab to $1 unless it was named by hand. Runs in the background.
_herdr_autoname_set() {
  local name=${1[1,24]} tab=$HERDR_TAB_ID
  local state=$_herdr_autoname_dir/${tab//[^A-Za-z0-9_-]/_}
  [[ -n $name ]] || return 0
  {
    local label last
    label=$("$HERDR_BIN_PATH" tab get "$tab" 2>/dev/null | @jq@ -r '.result.tab.label // empty') || return
    [[ $label == "$name" ]] && return
    [[ -r $state ]] && last=$(<$state)
    [[ $label == <-> || $label == "$last" ]] || return  # named by hand: leave it
    print -r -- "$name" >| $state
    "$HERDR_BIN_PATH" tab rename "$tab" "$name" >/dev/null 2>&1
  } &!
}

_herdr_autoname_dirname() {
  [[ $PWD == $HOME ]] && print -r -- "~" || print -r -- ${PWD:t}
}

# Program name of a command line: skip assignments and wrappers, keep ssh's host
_herdr_autoname_cmdname() {
  local -a words=(${(z)1})
  local w
  while (( $#words )); do
    w=${words[1]}
    case $w in
      *=*|sudo|doas|env|command|builtin|exec|nohup|time|noglob|nice) shift words ;;
      -*) shift words ;;  # options of the wrappers above (sudo -E, env -i)
      *) break ;;
    esac
  done
  (( $#words )) || return
  w=${words[1]:t}
  if [[ $w == (ssh|mosh|et) ]]; then
    shift words
    while (( $#words )); do
      case ${words[1]} in
        -[bcDEeFIiJLlmOoPpQRSWw]) shift 2 words 2>/dev/null || words=() ;;  # take a value
        -*) shift words ;;
        *) print -r -- "${w}:${${words[1]#*@}%%.*}"; return ;;
      esac
    done
  fi
  print -r -- $w
}

_herdr_autoname_cancel() {
  [[ -n $_herdr_autoname_pid ]] && kill $_herdr_autoname_pid 2>/dev/null
  _herdr_autoname_pid=
}

_herdr_autoname_preexec() {
  _herdr_autoname_cancel
  local name=$(_herdr_autoname_cmdname "$2")
  [[ -n $name ]] || return 0
  # tmux renames on its status interval, so short commands never show; same here
  { sleep 1; _herdr_autoname_set "$name" } &!
  _herdr_autoname_pid=$!
}

_herdr_autoname_precmd() {
  _herdr_autoname_cancel
  _herdr_autoname_set "$(_herdr_autoname_dirname)"
}

herdr-tab-auto() {
  local state=$_herdr_autoname_dir/${HERDR_TAB_ID//[^A-Za-z0-9_-]/_}
  local name=$(_herdr_autoname_dirname)
  print -r -- "$name" >| $state
  "$HERDR_BIN_PATH" tab rename "$HERDR_TAB_ID" "$name" >/dev/null
}

autoload -Uz add-zsh-hook
add-zsh-hook preexec _herdr_autoname_preexec
add-zsh-hook precmd _herdr_autoname_precmd
