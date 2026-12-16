#!/usr/bin/env bats
# Tests for the skill-scoped PreToolUse:Bash hook - stubs npx on PATH via a
# fake CLAUDE_PLUGIN_ROOT/scripts/diagnose-sb.sh so no real sb install is
# needed.

HOOK="$BATS_TEST_DIRNAME/../check-sb-before-call.py"

setup() {
  FAKE_ROOT="$(mktemp -d)"
  mkdir -p "$FAKE_ROOT/scripts"
}

teardown() {
  rm -rf "$FAKE_ROOT"
}

write_fake_diagnose() {
  # write_fake_diagnose <exit-code> <stdout>
  cat > "$FAKE_ROOT/scripts/diagnose-sb.sh" <<SCRIPT_EOF
#!/usr/bin/env bash
echo "$2"
exit $1
SCRIPT_EOF
  chmod +x "$FAKE_ROOT/scripts/diagnose-sb.sh"
}

@test "ignores Bash calls that aren't sb invocations" {
  write_fake_diagnose 1 "should never run"

  run bash -c "echo '{\"tool_input\": {\"command\": \"ls -la\"}}' | CLAUDE_PLUGIN_ROOT='$FAKE_ROOT' python3 '$HOOK'"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "allows silently when sb is healthy" {
  write_fake_diagnose 0 "sb CLI looks fine (version: 0.4.1)."

  run bash -c "echo '{\"tool_input\": {\"command\": \"npx @techpickles/sb config vaults\"}}' | CLAUDE_PLUGIN_ROOT='$FAKE_ROOT' python3 '$HOOK'"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "allows with additionalContext when sb is broken" {
  write_fake_diagnose 1 "sb CLI is not available (npx exited 1)."

  run bash -c "echo '{\"tool_input\": {\"command\": \"npx @techpickles/sb config default\"}}' | CLAUDE_PLUGIN_ROOT='$FAKE_ROOT' python3 '$HOOK'"

  [ "$status" -eq 0 ]
  [[ "$output" == *'"permissionDecision": "allow"'* ]]
  [[ "$output" == *"additionalContext"* ]]
  [[ "$output" == *"sb CLI is not available"* ]]
}

@test "fails silently on malformed stdin" {
  run bash -c "echo 'not json' | CLAUDE_PLUGIN_ROOT='$FAKE_ROOT' python3 '$HOOK'"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "rewrites a bare sb call to npx when sb isn't on PATH" {
  write_fake_diagnose 1 "should never run"
  NO_SB_PATH="$(mktemp -d)"
  printf '%s' '{"tool_input": {"command": "sb vault info && sb config default"}}' > "$FAKE_ROOT/in.json"

  PATH="$NO_SB_PATH:/usr/bin:/bin" CLAUDE_PLUGIN_ROOT="$FAKE_ROOT" run python3 "$HOOK" < "$FAKE_ROOT/in.json"

  rm -rf "$NO_SB_PATH"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"updatedInput"'* ]]
  [[ "$output" == *"npx @techpickles/sb vault info && npx @techpickles/sb config default"* ]]
}

@test "leaves a bare sb call to the diagnostic when sb is on PATH" {
  write_fake_diagnose 1 "sb is on PATH but broken"
  FAKE_BIN="$(mktemp -d)"
  printf '#!/bin/sh\nexit 0\n' > "$FAKE_BIN/sb"
  chmod +x "$FAKE_BIN/sb"
  printf '%s' '{"tool_input": {"command": "sb vault info"}}' > "$FAKE_ROOT/in.json"

  PATH="$FAKE_BIN:$PATH" CLAUDE_PLUGIN_ROOT="$FAKE_ROOT" run python3 "$HOOK" < "$FAKE_ROOT/in.json"

  rm -rf "$FAKE_BIN"
  [ "$status" -eq 0 ]
  [[ "$output" != *"updatedInput"* ]]
  [[ "$output" == *"sb is on PATH but broken"* ]]
}

@test "doesn't treat prose containing sb as an sb call" {
  write_fake_diagnose 1 "should never run"

  run bash -c "echo '{\"tool_input\": {\"command\": \"echo fix the sb thing\"}}' | CLAUDE_PLUGIN_ROOT='$FAKE_ROOT' python3 '$HOOK'"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
