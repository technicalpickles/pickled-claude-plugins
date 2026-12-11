#!/usr/bin/env bash
# Drive an interactive claude session in tmux against plugin source in this checkout.
#   tmux.sh start <label> [--work DIR] [--model M] <plugin[,plugin...]> [claude args...]
#     --work DIR  use this existing directory as the cwd (default: a fresh git repo under $TMPDIR, outside this checkout)
#   tmux.sh send  <label> <text>          type text, then Enter
#   tmux.sh wait  <label> <regex> [secs]  poll the pane (default 90s); exit 1 on timeout
#   tmux.sh snap  <label>                 print the pane, soft wraps joined
#   tmux.sh title <label>                 print the pane title
#   tmux.sh stop  <label>                 kill that one session
# Sessions are named verify-<label>. Nothing here ever kills the tmux server or other sessions.
# Needs the sandbox off. Panes strip markdown backticks, so match text, not code fences.
set -u

cmd=${1:-}; label=${2:-}
[ -n "$cmd" ] && [ -n "$label" ] || { sed -n 2,11p "$0" >&2; exit 2; }
shift 2
S="verify-$label"

case "$cmd" in
  start)
    ROOT=$(git rev-parse --show-toplevel)
    WORK=""; MODEL=haiku
    while [ $# -gt 0 ]; do
      case "$1" in
        --work) WORK=$2; shift 2 ;;
        --model) MODEL=$2; shift 2 ;;
        *) break ;;
      esac
    done
    plugins=${1:?plugin list required}; shift
    if [ -z "$WORK" ]; then
      WORK=$(mktemp -d "${TMPDIR:-/tmp}/verify-work-$label.XXXXXX")
      (cd "$WORK" && git init -q . && printf '.parkinglot/\n' > .gitignore)
    fi
    args="--model $MODEL --permission-mode acceptEdits --allowedTools 'Skill Read Write Edit Bash'"
    old_ifs=$IFS; IFS=,
    for p in $plugins; do args="$args --plugin-dir $ROOT/plugins/$p"; done
    IFS=$old_ifs
    for a in "$@"; do args="$args $a"; done
    tmux new-session -d -s "$S" -x 200 -y 50 -c "$WORK" "claude $args" || exit 1
    # The trust dialog defaults to "No, exit". Only ever accept it for the scratch dir above.
    i=0
    while [ $i -lt 30 ]; do
      sleep 1; i=$((i + 1))
      pane=$(tmux capture-pane -p -J -t "$S" 2>/dev/null) || { echo "session died at startup" >&2; exit 1; }
      case "$pane" in
        *"trust this folder"*) tmux send-keys -t "$S" Down; sleep 1; tmux send-keys -t "$S" Enter; sleep 8; break ;;
        *"❯"*) break ;;
      esac
    done
    sleep 20
    echo "WORK=$WORK"
    ;;
  send)
    tmux send-keys -t "$S" "${1:?text required}"; sleep 1; tmux send-keys -t "$S" Enter
    ;;
  wait)
    re=${1:?regex required}; secs=${2:-90}; i=0
    while [ $i -lt "$secs" ]; do
      tmux capture-pane -p -J -t "$S" -S -300 2>/dev/null | grep -Eq "$re" && exit 0
      sleep 2; i=$((i + 2))
    done
    exit 1
    ;;
  snap)  tmux capture-pane -p -J -t "$S" -S -300 ;;
  title) tmux display-message -p -t "$S" '#{pane_title}' ;;
  stop)  tmux kill-session -t "$S" 2>/dev/null; exit 0 ;;
  *) sed -n 2,11p "$0" >&2; exit 2 ;;
esac
