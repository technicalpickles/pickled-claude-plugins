#!/usr/bin/env bats
# Tests for the Stop hook that blocks once on unresolved caveats.

HOOK="$BATS_TEST_DIRNAME/../hooks/block-unresolved-caveats.sh"
FIXTURE="$BATS_TEST_DIRNAME/fixtures/open-problems-reply.txt"

payload() {
  # payload <message> [stop_hook_active]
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
