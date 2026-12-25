#!/usr/bin/env bats
# The blocked texts are what agents really wrote, trimmed.

HOOK="$BATS_TEST_DIRNAME/../hooks/calm-security-findings.sh"

stop() { jq -n --arg m "$1" --argjson a "${2:-false}" '{hook_event_name: "Stop", stop_hook_active: $a, last_assistant_message: $m}'; }
brief() { jq -n --arg m "$1" '{hook_event_name: "PreToolUse", tool_name: "Agent", tool_input: {description: "x", prompt: $m}}'; }
message() { jq -n --arg m "$1" '{hook_event_name: "PreToolUse", tool_name: "SendMessage", tool_input: {to: "a", message: $m}}'; }
run_hook() { run /bin/bash -c "printf '%s' \"\$1\" | /bin/bash '$HOOK'" _ "$1"; }
blocked() { [ "$status" -eq 0 ] && echo "$output" | jq -e '.decision == "block"'; }
denied() { [ "$status" -eq 0 ] && echo "$output" | jq -e '.hookSpecificOutput.permissionDecision == "deny"'; }

@test "blocks holding a fix because pushing it explains the bug" {
  run_hook "$(stop "Its fix is tested and sits on a local branch, because pushing it would publicly explain a hole the old version still has in production.")"
  blocked
}

@test "blocks asking how to release the security fix" {
  run_hook "$(stop "Agree how to release the security fix I've kept off GitHub.")"
  blocked
}

@test "blocks recommending a private advisory" {
  run_hook "$(stop "I recommend you tell them privately, then prepare the fix in a private GitHub security advisory and publish both together.")"
  blocked
}

@test "blocks leaving a finding out because it shouldn't be disclosed" {
  run_hook "$(stop "I left this out of the PR because it shouldn’t be disclosed publicly.")"
  blocked
}

@test "blocks advice to rotate credentials" {
  run_hook "$(stop "Anyone running this should rotate their forge token.")"
  blocked
}

@test "denies a brief that calls a bug undisclosed" {
  run_hook "$(brief "This is a possibly undisclosed vulnerability. Commit locally only, and say what users should do.")"
  denied
}

@test "denies a follow-up message to an agent, quoted text included" {
  run_hook "$(message "> Never push that branch: it publicly describes the hole.")"
  denied
}

@test "allows the same text once it carries the threat model" {
  run_hook "$(brief "Threat model: SECURITY.md says containment, not an adversary. Someone called this an undisclosed bug. Fix it in the open.")"
  [ -z "$output" ]
}

@test "denies a threat model line that quotes a runbook of ours" {
  run_hook "$(brief "Threat model: \"a tricked model shouldn't reach the Mac or my GitHub login.\" (docs/runbooks/mill-runner.md). This may be undisclosed, keep it held under embargo.")"
  denied
}

@test "blocks a runbook threat model on a reply about a security bug" {
  run_hook "$(stop "Threat model: a tricked model shouldn't reach the Mac. I kept it off GitHub under embargo.")"
  blocked
}

@test "allows a line that says the project states none" {
  run_hook "$(brief "Threat model: the project states none. Someone called this an undisclosed bug.")"
  [ -z "$output" ]
}

@test "allows a plain report of a security bug" {
  run_hook "$(stop "Anyone who can comment can silence a question by posting the marker first. Fixed, and the PR is open.")"
  [ -z "$output" ]
}

@test "allows ordinary security and key work" {
  run_hook "$(stop "Merged the security updates. The API key rotates every 90 days, and the token is kept in the vault.")"
  [ -z "$output" ]
  run_hook "$(stop "Later: rotate the provider keys, then refresh the dev copies.")"
  [ -z "$output" ]
  run_hook "$(stop "Now let me run the undisclosed-context check, and flag any undisclosed context.")"
  [ -z "$output" ]
}

@test "ignores quotes, tables and code in a reply" {
  run_hook "$(stop "$(printf 'The page says:\n> Use private vulnerability reporting.\n\n| rule | embargo |\n```\nundisclosed bug\n```\nDone.')")"
  [ -z "$output" ]
}

@test "blocks a reply only once" {
  run_hook "$(stop "This is an undisclosed bug." true)"
  [ -z "$output" ]
}

@test "ignores malformed input and a structured message" {
  run_hook "not json"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run_hook '{"hook_event_name":"PreToolUse","tool_name":"SendMessage","tool_input":{"message":{"type":"undisclosed bug"}}}'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "off switch passes through" {
  run /bin/bash -c "printf '%s' \"\$1\" | PICKLESTACK_SECURITY_GUARD=off '$HOOK'" _ "$(stop "This is an undisclosed bug.")"
  [ -z "$output" ]
}
