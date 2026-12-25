#!/usr/bin/env bash
# Stop hook: block once when the final reply lists unresolved caveats or asks permission for reversible work.

set -u

command -v jq >/dev/null 2>&1 || exit 0
[ "${PICKLESTACK_STOP_GUARD:-on}" = "off" ] && exit 0

input="$(cat 2>/dev/null)" || exit 0
[ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false' 2>/dev/null)" = "true" ] && exit 0
msg="$(printf '%s' "$input" | jq -r '.last_assistant_message // empty' 2>/dev/null)"
[ -n "$msg" ] || exit 0

caveat='open problems?|not (yet )?(verified|tested|checked|investigated|run)|unverified|untested|(did not|didn.t|have not|haven.t|never|could not|couldn.t) (run|verify|test|check|investigate)'
ask="want me to|(^|[^a-z ] *)should i |shall i |would you like me to|do you want me to|let me know if you.d like me to"
irreversible='push|merge|deploy|delete|publish|force|drop |release|send |post |comment|e-?mail|ticket|pull request|open (it|(a |an |the )?([a-z.-]+ )?(pr|issue))|(create|file) (a |an |the )?(pr|issue)|ruleset|protections?|(^|[^a-z])locks([^a-z]|$)|security setting|(apply|turn on|change) ([a-z0-9]+ )*settings'
explained='because|, since |blocked|denied|sandbox|needs your decision|needs your call|out of scope|on purpose|by choice'

# Tables, blockquotes and fenced blocks hold drafts and reference material, not the reply's own caveats.
prose="$(printf '%s\n' "$msg" | LC_ALL=C awk '/^[[:space:]]*(```|~~~)/ {fence = !fence; next} !fence && !/^[[:space:]]*[|>]/')"

hits=""
first=""
count=0
while IFS= read -r line; do
  # LC_ALL=C: GNU tr can split an accented letter, and BSD sed then errors and drops the line.
  lower="$(printf '%s' "$line" | LC_ALL=C tr '[:upper:]' '[:lower:]' | LC_ALL=C sed -E -e "s/’/'/g" -e 's/`[^`]*`//g; s/"[^"]*"//g')"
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
$prose
EOF

[ "$count" -gt 0 ] || exit 0

log_line="$(date -u +%Y-%m-%dT%H:%M:%SZ)	$(printf '%s' "$first" | cut -c1-160)"
append_log() {
  mkdir -p "$(dirname "$1")" && printf '%s\n' "$log_line" >>"$1"
}
log_file="${PICKLESTACK_STOP_GUARD_LOG:-$HOME/.cache/picklestack/stop-guard.log}"
{ append_log "$log_file" || append_log "${TMPDIR:-/tmp}/picklestack-stop-guard.log"; } 2>/dev/null || true

reason="Your reply lists unresolved caveats or asks permission for follow-up work. For each item: if it is reversible and in scope, run it or fix it now. Keep an item only if something blocks it or it needs the user's decision, and say what blocks it. An offer to do reversible work you were asked about is not a decision for the user: do the work. Then reply again, in one of two shapes. If you ran or fixed something: start with one line that opens with exactly 🥒 Found more I could check: (or 🥒 Found more I could do: when you changed or made something), followed by what you did or found and what it changes, for example: 🥒 Found more I could check: I ran the import on a real file, and it drops the last row. If that line covers it, stop there. Otherwise add a blank line and only the details that are new since your reply above, plus anything still waiting on the user. If the reply above got something wrong, correct it in that first line. Do not retell the reply above or list checks that only confirmed it. If there is nothing to run or fix (every flagged item is already blocked, needs the user's decision, or is not a caveat of yours), do not repeat, summarize or re-ask anything: the user can still see your reply above. Answer with exactly one line and nothing else: 🥒 I double-checked, and there's nothing more I can do right now. If something is waiting, add one short sentence naming it and who or what it is waiting on, for example: Waiting on you to pick a name. In both shapes, the user has not seen this message, so write for someone who has not: never mention a hook, flags, caveats or closing items. Flagged lines:$hits"

jq -n --arg reason "$reason" '{decision: "block", reason: $reason}' 2>/dev/null || true
