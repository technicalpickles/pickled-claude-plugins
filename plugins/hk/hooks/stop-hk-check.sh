#!/usr/bin/env bash
# Stop: hand off to `hk agent stop-hook`, which is what `hk agent hooks --target
# claude-code` prints. hk does the rest: it runs `hk run check --safe`, stands down
# on stop_hook_active, passes when there is no `check` hook, and always exits 0,
# printing {"decision":"block",...} when the check fails (per hk's docs for
# `agent stop-hook`). This script decides whether hk is there to ask and whether this
# Stop is worth a check, and adds how to mute to a block. Otherwise it relays hk. 570
# and the hook's 600 in hooks.json are the seconds `hk agent hooks` prints: hk stops the
# check at 570 and reports a block, which leaves Claude Code's own 600s hook timeout a
# 30s margin.

# shellcheck source=hk-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/hk-common.sh"

# 0 when the Stop payload on $1 says a subagent or workflow is still running. Claude Code
# fires Stop when the turn only pauses for one, and again once it finishes. Teammates and
# shells don't count: an idle teammate or a dev server stays "running" for good.
work_in_flight() {
  printf '%s' "$1" | jq -e '
    any(.background_tasks[]?; (.type == "subagent" or .type == "workflow") and .status == "running")
  ' >/dev/null 2>&1
}

# 0 when the repo at $1 holds no work that exists only here: a clean tree whose HEAD a
# remote already has. Outside git, or with no remote, there is no telling, so check.
# Claude Code's own nested worktrees and local settings don't count as changes: plenty
# of repos don't ignore them.
nothing_local() {
  local changes refs
  changes=$(git -C "$1" status --porcelain --untracked-files=normal -- \
    ':(top)' ':(top,exclude).claude/worktrees' ':(top,exclude).claude/settings.local.json' \
    2>/dev/null) || return 1
  [ -z "$changes" ] || return 1
  refs=$(git -C "$1" for-each-ref --count=1 --contains HEAD refs/remotes 2>/dev/null)
  [ -n "$refs" ]
}

payload=$(cat)
dir=$(hk_payload_dir "$payload")

# Muted in this session, by /hk:mute or by Claude through the hk:mute skill.
muted=$(hk_mute_file "$(printf '%s' "$payload" | jq -r '.session_id // empty' 2>/dev/null)")
[ -n "$muted" ] && [ -e "$muted" ] && exit 0

# Not yet: the tree may be half-edited, and a later Stop will check it.
work_in_flight "$payload" && exit 0

hk_ready "$dir" || exit 0

# Nothing to check: a session that only read this repo didn't cause what hk would find.
nothing_local "$dir" && exit 0

cd "$dir" || exit 0
result=$(printf '%s' "$payload" | hk agent stop-hook --target claude-code --timeout 570)
status=$?

# A block is the moment Claude needs to know it can mute, so say so on the end of it.
hint=$'\n\n''If your work did not cause this and the check does not apply here (broken tool setup, unrelated files), you may mute it for this session: call the Skill tool with skill "hk:mute" and args set to a one-line reason, which the user sees. Fix what your own changes broke instead.'
if [ -n "$muted" ] &&
  hinted=$(printf '%s' "$result" | jq -ce --arg hint "$hint" 'select(.decision == "block") | .reason += $hint' 2>/dev/null); then
  result=$hinted
fi
[ -n "$result" ] && printf '%s\n' "$result"
exit "$status"
