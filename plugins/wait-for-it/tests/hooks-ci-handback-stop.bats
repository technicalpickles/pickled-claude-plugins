#!/usr/bin/env bats
# The blocked replies are wording from real sessions (names changed) where an
# agent ended its turn by asking the user to watch CI. The allowed ones are
# real replies from the same history that must keep going through.

setup() {
  HOOK="$BATS_TEST_DIRNAME/../hooks/ci-handback-stop.sh"
  export CLAUDE_PLUGIN_ROOT="/plugin"
}

# hook_on <message> [stop_hook_active] [background_tasks json]
hook_on() {
  jq -n --arg m "$1" --argjson a "${2:-false}" --argjson b "${3:-[]}" \
    '{hook_event_name: "Stop", stop_hook_active: $a, last_assistant_message: $m, background_tasks: $b}' |
    "$HOOK"
}

blocks() {
  run hook_on "$1"
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | jq -r .decision)" = "block" ] || { echo "not blocked: $1"; false; }
}

allows() {
  run hook_on "$1"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "blocked: $1"; false; }
}

@test "blocks: cannot watch CI, ping me" {
  blocks "I can't watch CI from here or wake myself when it finishes, so ping me in a few minutes and I'll merge it if it passed, then remove the worktree."
}

@test "blocks: nudge me after a time, CI named a sentence earlier" {
  blocks 'The `check` job was still running at 7:49pm. Should I check and merge it when you nudge me after about 7:56?'
}

@test "blocks: nothing wakes me" {
  blocks "The last check run took about six minutes. Nothing wakes me when it finishes. Should I check again and merge it after you nudge me then?"
}

@test "blocks: give it a few minutes and nudge me" {
  blocks "I can't watch CI from here, so give it a few minutes and nudge me."
}

@test "blocks: ping me once both show green" {
  blocks "CI on this repo can take around 20 minutes. Ping me once both show green and I'll merge."
}

@test "blocks: tell me once CI is green" {
  blocks "**To get it merged.** Tell me once CI is green and I'll squash-merge it."
}

@test "blocks: if you ping me once CI has finished" {
  blocks "Or should it wait? If you ping me once CI has finished, I'll merge it and clean up."
}

@test "blocks: I can't wait on it from here" {
  blocks "CI still shows one pending check. I can't wait on it from here."
}

@test "blocks: not ready because CI is pending" {
  blocks "**Not ready to merge yet, because CI hasn't reported any checks.** There are no conflicts with main."
  blocks "Not ready to merge yet, because no CI checks have reported. Here is what's known:"
  blocks "**Not ready to merge yet, because I haven't checked CI on the PR.** I also haven't merged anything."
  blocks "It's **not ready to merge yet**, because CI only just started on head \`8a8e5db\`."
  blocks "**Not ready to merge until the \`test\` check finishes.** \`images\` passed."
}

@test "blocks: not ready, with CI named in the next sentence" {
  blocks "**Not ready to merge yet.** CI is still running and an independent review is in progress."
}

@test "allows: not ready for a reason a watch can't settle" {
  allows "**Not ready to merge:** the auth key has to exist before it merges. CI is green."
  allows "Not ready, because \`lint\` failed on the last push. The other checks passed."
  allows "Not ready to merge, because the branch conflicts with main."
}

@test "allows: not ready while a watch is running" {
  run hook_on "Not ready to merge yet, because CI is still running." false \
    '[{"id":"a","type":"shell","status":"running","command":"/plugin/skills/wait-for-it/ci-wait.sh o/r 1"}]'
  [ -z "$output" ]
}

@test "the reason names the command to run" {
  run hook_on "Ping me once CI is green and I'll merge."
  [[ "$(printf '%s' "$output" | jq -r .reason)" == *"/plugin/skills/wait-for-it/ci-wait.sh <owner>/<repo> <pr-number>"* ]]
}

@test "allows: waiting on the user's own action" {
  allows "All checks passed. Tell me when it's saved, and I'll run the label check before touching the repo."
  allows "CI is green. Ping me when you've got the new token entered and I'll verify the pairing."
  allows "Tell me when the deploy is done and I'll run the smoke test and check the gateway."
  allows "Ping me if anything reads wrong. The checks all pass."
}

@test "allows: the app is watching for failures and nothing is owed on green" {
  allows "The app will wake me on CI failures, merge conflicts or review comments, so I'm not polling."
}

@test "allows: a watch that will report back" {
  allows "A background watch will tell me when the pipeline finishes. If it passes, I'll merge."
}

@test "allows: quoting the phrase while talking about it" {
  allows 'The old replies said "ping me once CI is green", which is the bug.'
  allows "> nudge me when CI is green
That was the old wording."
}

@test "allows: a finished result" {
  allows "All checks passed and it is merged."
}

@test "passes through on the second stop" {
  run hook_on "Ping me once CI is green and I'll merge." true
  [ -z "$output" ]
}

@test "passes through while a watch is running" {
  run hook_on "Ping me once CI is green and I'll merge." false \
    '[{"id":"a","type":"shell","status":"running","command":"/plugin/skills/wait-for-it/ci-wait.sh o/r 1"}]'
  [ -z "$output" ]
}

@test "an unrelated background task does not count as a watch" {
  run hook_on "Ping me once CI is green and I'll merge." false \
    '[{"id":"a","type":"shell","status":"running","command":"npm run dev"}]'
  [ "$(printf '%s' "$output" | jq -r .decision)" = "block" ]
}
