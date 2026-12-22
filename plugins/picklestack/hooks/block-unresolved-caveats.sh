#!/usr/bin/env bash
# Stop hook: block once when the final reply lists unresolved caveats or asks permission for reversible work.

set -u

command -v jq >/dev/null 2>&1 || exit 0
[ "${PICKLESTACK_STOP_GUARD:-on}" = "off" ] && exit 0

input="$(cat 2>/dev/null)" || exit 0
[ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false' 2>/dev/null)" = "true" ] && exit 0
msg="$(printf '%s' "$input" | jq -r '.last_assistant_message // empty' 2>/dev/null)"
[ -n "$msg" ] || exit 0

caveat='open problems?|still open|not (yet )?(verified|tested|checked|investigated|run)|unverified|untested|(did not|didn.t|have not|haven.t|never|could not|couldn.t) (run|verify|test|check|investigate)'
ask="want me to|should i |shall i |would you like me to|do you want me to|let me know if you.d like me to"
irreversible='push|merge|deploy|delete|publish|force|drop |release|send |post |comment|e-?mail|ticket|pull request|open (a |an |the )?(pr|issue)|(create|file) (a |an |the )?(pr|issue)'
explained='because|blocked|denied|sandbox|needs your decision|needs your call'

hits=""
first=""
count=0
while IFS= read -r line; do
  lower="$(printf '%s' "$line" | tr '[:upper:]' '[:lower:]' | sed -E 's/`[^`]*`//g; s/"[^"]*"//g')"
  printf '%s' "$lower" | grep -Eq "$explained" && continue
  hit=0
  printf '%s' "$lower" | grep -Eq "$caveat" && hit=1
  if printf '%s' "$lower" | grep -Eq "$ask" && ! printf '%s' "$lower" | grep -Eq "$irreversible"; then
    hit=1
  fi
  if [ "$hit" -eq 1 ]; then
    count=$((count + 1))
    [ "$count" -eq 1 ] && first="$line"
    [ "$count" -le 3 ] && hits="$hits
- $(printf '%s' "$line" | cut -c1-160)"
  fi
done <<EOF
$msg
EOF

[ "$count" -gt 0 ] || exit 0

log_line="$(date -u +%Y-%m-%dT%H:%M:%SZ)	$(printf '%s' "$first" | cut -c1-160)"
append_log() {
  mkdir -p "$(dirname "$1")" && printf '%s\n' "$log_line" >>"$1"
}
log_file="${PICKLESTACK_STOP_GUARD_LOG:-$HOME/.cache/picklestack/stop-guard.log}"
{ append_log "$log_file" || append_log "${TMPDIR:-/tmp}/picklestack-stop-guard.log"; } 2>/dev/null || true

reason="Your reply lists unresolved caveats or asks permission for follow-up work. For each item: if it is reversible and in scope, run it or fix it now. Keep an item only if something blocks it or it needs the user's decision, and say what blocks it. Then reply again. Flagged lines:$hits"

jq -n --arg reason "$reason" '{decision: "block", reason: $reason}' 2>/dev/null || true
