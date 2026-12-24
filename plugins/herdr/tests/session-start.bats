#!/usr/bin/env bats
# Tests for the SessionStart note about Herdr's CLIs.

HOOK="$BATS_TEST_DIRNAME/../hooks/session-start.sh"

@test "prints nothing outside a Herdr terminal" {
  run env -u HC_TERMINAL_ID "$HOOK"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "prints nothing when the terminal id is empty" {
  run env HC_TERMINAL_ID= "$HOOK"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "inside Herdr, names the manuals and the terminal address" {
  run env HC_TERMINAL_ID=t42 "$HOOK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"t42"* ]]
  [[ "$output" == *"hc --skill"* ]]
  [[ "$output" == *"herdr-app --skill"* ]]
  [[ "$output" == *"herdr-side skill"* ]]
}

@test "inside Herdr, keeps hc opt-in" {
  run env HC_TERMINAL_ID=t42 "$HOOK"
  [[ "$output" == *"when the user asks"* ]]
  [[ "$output" == *"Otherwise use your usual tools"* ]]
}
