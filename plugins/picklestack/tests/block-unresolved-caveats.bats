#!/usr/bin/env bats

HOOK="$BATS_TEST_DIRNAME/../hooks/block-unresolved-caveats.sh"
FIXTURE="$BATS_TEST_DIRNAME/fixtures/open-problems-reply.txt"

setup() {
  export PICKLESTACK_STOP_GUARD_LOG="$BATS_TEST_TMPDIR/logs/stop-guard.log"
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMPDIR"
}

payload() {
  jq -n --arg m "$1" --argjson a "${2:-false}" \
    '{hook_event_name: "Stop", stop_hook_active: $a, last_assistant_message: $m}'
}

run_hook() {
  run bash -c "printf '%s' \"\$1\" | '$HOOK'" _ "$1"
}

@test "blocks the real past reply that listed open problems and asked permission" {
  run_hook "$(payload "$(cat "$FIXTURE")")"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.decision == "block"'
  echo "$output" | jq -e '.reason | contains("Flagged lines")'
}

@test "blocks a bare permission question for reversible work" {
  run_hook "$(payload "Done. Want me to run the tests now?")"
  echo "$output" | jq -e '.decision == "block"'
}

@test "blocks an unverified-items line" {
  run_hook "$(payload "Shipped. I did not run the integration suite.")"
  echo "$output" | jq -e '.decision == "block"'
}

@test "allows a clean reply" {
  run_hook "$(payload "Fixed the link, reran the tests, all 12 pass.")"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# Each of these was flagged on 2026-12-24, and asked before changing a repo's security settings.
@test "allows asking before changing security settings" {
  for reply in \
    'Want me to apply those three GitHub settings to `technicalpickles/sb`?' \
    'Want me to apply settings 1 to 3 to `technicalpickles/sb`?' \
    'Want me to apply the `main`, `v*` tag and `release` environment locks to `technicalpickles/sb`?' \
    'Want me to turn on the three locks on `technicalpickles/sb`?'; do
    run_hook "$(payload "$reply")"
    [ -z "$output" ] || { echo "flagged: $reply"; return 1; }
  done
}

@test "allows a gap left out on purpose" {
  run_hook "$(payload "The old workflow route is untested, and out of scope for this project.")"
  [ -z "$output" ]
}

@test "allows asking before an irreversible action" {
  run_hook "$(payload "Everything is committed locally. Want me to push it?")"
  [ -z "$output" ]
}

@test "allows an item that explains what blocked it" {
  run_hook "$(payload "I did not run the suite because the sandbox denied the network.")"
  [ -z "$output" ]
}

@test "blocks only once: stop_hook_active passes through" {
  run_hook "$(payload "Want me to run the tests now?" true)"
  [ -z "$output" ]
}

@test "off switch passes through" {
  run bash -c "printf '%s' \"\$1\" | PICKLESTACK_STOP_GUARD=off '$HOOK'" _ "$(payload "Want me to run the tests now?")"
  [ -z "$output" ]
}

@test "malformed input exits 0 silently" {
  run_hook "not json"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "allows asking before opening a PR" {
  run_hook "$(payload "Committed locally. Want me to open a PR?")"
  [ -z "$output" ]
}

@test "allows asking before commenting" {
  run_hook "$(payload "Drafted the reply. Want me to comment on the thread?")"
  [ -z "$output" ]
}

@test "allows asking before sending an email" {
  run_hook "$(payload "Summary is ready. Should I email it to the team?")"
  [ -z "$output" ]
}

@test "allows asking before creating an issue" {
  run_hook "$(payload "That is a separate bug. Want me to create an issue for it?")"
  [ -z "$output" ]
}

@test "a block appends one line with a timestamp and the matched line" {
  run_hook "$(payload "Done. Want me to run the tests now?")"
  echo "$output" | jq -e '.decision == "block"'
  [ "$(wc -l < "$PICKLESTACK_STOP_GUARD_LOG" | tr -d ' ')" -eq 1 ]
  grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z	Done\. Want me to run the tests now\?$' "$PICKLESTACK_STOP_GUARD_LOG"
}

@test "each block appends its own line" {
  run_hook "$(payload "Want me to run the tests now?")"
  run_hook "$(payload "I did not run the integration suite.")"
  [ "$(wc -l < "$PICKLESTACK_STOP_GUARD_LOG" | tr -d ' ')" -eq 2 ]
}

@test "a pass-through writes no log line" {
  run_hook "$(payload "Fixed it, all tests pass.")"
  run_hook "$(payload "Want me to run the tests now?" true)"
  [ ! -e "$PICKLESTACK_STOP_GUARD_LOG" ]
}

@test "an unwritable log path still blocks and exits 0" {
  export PICKLESTACK_STOP_GUARD_LOG="/dev/null/nope/stop-guard.log"
  run_hook "$(payload "Want me to run the tests now?")"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.decision == "block"'
}

@test "falls back to TMPDIR when the log path is unwritable" {
  export PICKLESTACK_STOP_GUARD_LOG="/dev/null/nope/stop-guard.log"
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMPDIR"
  run_hook "$(payload "Want me to run the tests now?")"
  [ "$(wc -l < "$TMPDIR/picklestack-stop-guard.log" | tr -d ' ')" -eq 1 ]
}

@test "ignores caveat phrases quoted in backticks or double quotes" {
  run_hook "$(payload 'The principle fires on "open problems" and `want me to X?` style endings. Nothing here is open.')"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "still blocks an unquoted caveat on a line that also quotes something" {
  run_hook "$(payload 'I quoted "foo" but the migration is untested.')"
  echo "$output" | jq -e '.decision == "block"'
}

# False alarms seen in real sessions.

@test "allows still open as a status" {
  run_hook "$(payload "The PR has every check passing. It is still open and unreleased.")"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "ignores caveat phrases in a table row" {
  run_hook "$(payload $'Results:\n\n| Case | State |\n|---|---|\n| Upload | untested |\n\nThat is their table.')"
  [ -z "$output" ]
}

@test "ignores caveat phrases in a quoted draft" {
  run_hook "$(payload $'PR text:\n\n> The release tag is untested.\n\nPush is on hold.')"
  [ -z "$output" ]
}

@test "ignores caveat phrases in a fenced prompt" {
  run_hook "$(payload $'Paste this:\n\n```text\nSay what is unverified.\n```\n\nThen send it.')"
  [ -z "$output" ]
}

@test "still blocks a caveat after a table, quote and fence" {
  run_hook "$(payload $'| a | b |\n> quote\n```\ncode\n```\nI did not run the suite.')"
  echo "$output" | jq -e '.decision == "block"'
}

@test "allows a how-should-I question" {
  run_hook "$(payload "The files are too big to attach. How should I get these to the printer?")"
  [ -z "$output" ]
}

@test "still blocks should I after other text" {
  run_hook "$(payload "The fix is small. **Next:** should I write the test?")"
  echo "$output" | jq -e '.decision == "block"'
}

@test "allows asking before opening a named PR or the PR just drafted" {
  run_hook "$(payload "Want me to open a homelab PR for the upgrade?")"
  [ -z "$output" ]
  run_hook "$(payload "Should I open it with that, or change something first?")"
  [ -z "$output" ]
}

@test "allows an item explained with since" {
  run_hook "$(payload "The app token is untested, since the app does not exist yet.")"
  [ -z "$output" ]
}

@test "blocks a caveat on a line with accented or non-ASCII characters" {
  for text in "The café importer is untested." "É: I did not run the suite." "I didn’t run the suite."; do
    run_hook "$(payload "$text")"
    echo "$output" | jq -e '.decision == "block"'
  done
}

@test "the reason asks for a one-line reply when there is nothing left to do" {
  run_hook "$(payload "I did not run the suite.")"
  echo "$output" | jq -e '.reason | contains("🥒 I double-checked, and there'"'"'s nothing more I can do right now.")'
}

@test "the reason asks for a result line first when something was run or fixed" {
  run_hook "$(payload "I did not run the suite.")"
  echo "$output" | jq -e '.reason | contains("opens with exactly 🥒 Found more I could check: (or 🥒 Found more I could do:")'
}
