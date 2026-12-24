#!/usr/bin/env bash
# UserPromptSubmit: handle /hk:mute and /hk:unmute. The hook does the work and blocks the
# prompt, so no model turn runs, and since only a person submits prompts, Claude can't
# mute its own check.

payload=$(cat)
# Every prompt comes through here; leave the ordinary ones before starting jq.
case "$payload" in *hk:mute*|*hk:unmute*) ;; *) exit 0 ;; esac

prompt=$(printf '%s' "$payload" | jq -r '.prompt // empty' 2>/dev/null)
[[ $prompt =~ ^/hk:(mute|unmute)($|[[:space:]]) ]] || exit 0
action=${BASH_REMATCH[1]}

# shellcheck source=hk-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/hk-common.sh"

say() { jq -nc --arg reason "$1" '{decision: "block", reason: $reason}'; exit 0; }

muted=$(hk_mute_file "$(printf '%s' "$payload" | jq -r '.session_id // empty' 2>/dev/null)")
[ -n "$muted" ] || say "hk: nothing changed. Claude Code gave the hook no session id or data directory."

if [ "$action" = mute ]; then
  mkdir -p "${muted%/*}" && : > "$muted" || say "hk: couldn't write $muted, so the Stop check is still on."
  say "hk: Stop check muted for this session. /hk:unmute turns it back on. hk check and git hooks run as before."
fi

[ -e "$muted" ] || say "hk: the Stop check wasn't muted in this session."
rm -f "$muted" || say "hk: couldn't remove $muted, so the Stop check is still muted."
say "hk: Stop check back on for this session."
