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

@test "checks bare sb calls and passes --bare to the diagnostic" {
  cat > "$FAKE_ROOT/scripts/diagnose-sb.sh" <<'SCRIPT_EOF'
#!/usr/bin/env bash
echo "args: $*"
exit 1
SCRIPT_EOF
  chmod +x "$FAKE_ROOT/scripts/diagnose-sb.sh"

  run bash -c "echo '{\"tool_input\": {\"command\": \"sb vault info\"}}' | CLAUDE_PLUGIN_ROOT='$FAKE_ROOT' python3 '$HOOK'"

  [ "$status" -eq 0 ]
  [[ "$output" == *"args: --bare"* ]]
}

@test "doesn't treat prose containing sb as an sb call" {
  write_fake_diagnose 1 "should never run"

  run bash -c "echo '{\"tool_input\": {\"command\": \"echo fix the sb thing\"}}' | CLAUDE_PLUGIN_ROOT='$FAKE_ROOT' python3 '$HOOK'"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
