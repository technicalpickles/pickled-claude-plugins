#!/usr/bin/env bash
# Mutes the Stop check for one session, from two places:
#   UserPromptSubmit  the user typed /hk:mute or /hk:unmute. The hook does the work and
#                     blocks the prompt, so no model turn runs.
#   PostToolUse/Skill Claude invoked hk:mute with a reason, or hk:unmute. Running after the
#                     call means a denied call changes nothing.

payload=$(cat)
# Every prompt and skill call comes through here; leave the others before starting jq.
case "$payload" in *hk:mute*|*hk:unmute*) ;; *) exit 0 ;; esac

field() { printf '%s' "$payload" | jq -r "$1 // empty" 2>/dev/null; }

# shellcheck source=hk-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/hk-common.sh"

# Claude's path: tell Claude what happened, and show the user the reason.
if [ "$(field .hook_event_name)" = PostToolUse ]; then
  skill=$(field .tool_input.skill)
  [[ $skill =~ ^hk:(mute|unmute)$ ]] || exit 0
  tell() { jq -nc --arg c "$1" --arg m "${2:-}" \
    '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $c}} + (if $m == "" then {} else {systemMessage: $m} end)'; exit 0; }
  if [ "$skill" = hk:unmute ]; then
    [ -z "$(field .agent_id)" ] || tell "hk: not unmuted. A subagent can't change the session's check."
    muted=$(hk_mute_file "$(field .session_id)")
    [ -n "$muted" ] && [ -e "$muted" ] || tell "hk: the Stop check wasn't muted in this session."
    rm -f "$muted" || tell "hk: couldn't remove $muted, so the Stop check is still muted."
    tell "hk: Stop check back on for this session. Tell the user." "hk: Claude turned the Stop check back on for this session"
  fi
  reason=$(field .tool_input.args)
  [ -z "$(field .agent_id)" ] || tell "hk: not muted. A subagent can't mute the session's check; report the failure to whoever started you."
  [[ $reason =~ [^[:space:]] ]] || tell "hk: not muted. Call hk:mute again with a one-line reason as args."
  muted=$(hk_mute_file "$(field .session_id)")
  [ -n "$muted" ] && mkdir -p "${muted%/*}" && printf '%s\n' "$reason" > "$muted" || tell "hk: not muted, the mute couldn't be saved."
  tell "hk: Stop check muted for this session. Tell the user you muted it and why; /hk:unmute turns it back on." \
    "hk: Claude muted the Stop check for this session: $reason (/hk:unmute to undo)"
fi

prompt=$(field .prompt)
[[ $prompt =~ ^/hk:(mute|unmute)($|[[:space:]]) ]] || exit 0
action=${BASH_REMATCH[1]}

say() { jq -nc --arg reason "$1" '{decision: "block", reason: $reason}'; exit 0; }

muted=$(hk_mute_file "$(field .session_id)")
[ -n "$muted" ] || say "hk: nothing changed. Claude Code gave the hook no session id or data directory."

if [ "$action" = mute ]; then
  mkdir -p "${muted%/*}" && : > "$muted" || say "hk: couldn't write $muted, so the Stop check is still on."
  say "hk: Stop check muted for this session. /hk:unmute turns it back on. hk check and git hooks run as before."
fi

[ -e "$muted" ] || say "hk: the Stop check wasn't muted in this session."
rm -f "$muted" || say "hk: couldn't remove $muted, so the Stop check is still muted."
say "hk: Stop check back on for this session."
