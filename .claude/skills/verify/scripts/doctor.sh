#!/usr/bin/env bash
# Read-only check: is this machine and checkout worth driving? Run it first whenever a drive looks off.
#   doctor.sh [plugin]
set -u

ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "FAIL not in a git checkout"; exit 1; }
plugin=${1:-}
fails=0
ok()   { echo "ok    $*"; }
bad()  { echo "FAIL  $*"; fails=$((fails + 1)); }

command -v claude  >/dev/null && ok "claude $(claude --version 2>/dev/null | head -1)" || bad "claude not on PATH"
for t in tmux jq python3 timeout; do command -v "$t" >/dev/null && ok "$t present" || bad "$t missing"; done

[ -f "$ROOT/.claude-plugin/marketplace.json" ] && ok "checkout is the plugins monorepo: $ROOT" || bad "no .claude-plugin/marketplace.json at $ROOT"

if [ -n "$plugin" ]; then
  dir="$ROOT/plugins/$plugin"
  if [ -d "$dir" ]; then
    ok "plugin source: plugins/$plugin"
    src=$(jq -r --arg n "$plugin" '.plugins[] | select(.name==$n) | .version' "$ROOT/.claude-plugin/marketplace.json")
    ok "checkout version: ${src:-unlisted}"
    inst=$(ls "$HOME/.claude/plugins/cache/pickled-claude-plugins/$plugin" 2>/dev/null | sort -V | tail -1)
    [ -n "$inst" ] && ok "installed copy also loads: $inst (a proof must contain text only the checkout has)" || ok "no installed copy"
    claude plugin validate "$dir" > /dev/null 2>&1 && ok "claude plugin validate passes" || bad "claude plugin validate fails: run it by hand"
  else
    bad "no plugins/$plugin"
  fi
fi

stray=$(tmux ls 2>/dev/null | grep '^verify-' || true)
[ -z "$stray" ] && ok "no leftover verify-* tmux sessions" || bad "leftover tmux sessions (stop them with tmux.sh stop <label>):
$stray"

[ "$fails" -eq 0 ] && echo "doctor: ready" || { echo "doctor: $fails problem(s)"; exit 1; }
