#!/usr/bin/env bash
# Stop: hand off to `hk agent stop-hook`, which is what `hk agent hooks --target
# claude-code` prints. hk does the rest: it runs `hk run check --safe`, stands down
# on stop_hook_active, passes when there is no `check` hook, and always exits 0,
# printing {"decision":"block",...} when the check fails (per hk's docs for
# `agent stop-hook`). This script relays hk's output and exit status unchanged; it
# only decides whether hk is there to ask and whether this Stop is worth a check. 570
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

# 0 when the user turned this hook off with `git config claude.hkStopHook false`, in the
# repo at $1 or with --global. Read on every Stop, so it works mid-session. hk's own
# `hk.skipHook` would also turn a manual `hk check` into a silent pass.
switched_off() {
  [ "$(git -C "$1" config --type=bool claude.hkStopHook 2>/dev/null)" = false ]
}

payload=$(cat)
dir=$(hk_payload_dir "$payload")

switched_off "$dir" && exit 0

# Not yet: the tree may be half-edited, and a later Stop will check it.
work_in_flight "$payload" && exit 0

hk_ready "$dir" || exit 0

# Nothing to check: a session that only read this repo didn't cause what hk would find.
nothing_local "$dir" && exit 0

cd "$dir" || exit 0
printf '%s' "$payload" | exec hk agent stop-hook --target claude-code --timeout 570
