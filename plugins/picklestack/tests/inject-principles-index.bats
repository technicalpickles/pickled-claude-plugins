#!/usr/bin/env bats
# Tests for the UserPromptSubmit index hook.

HOOK="$BATS_TEST_DIRNAME/../hooks/inject-principles-index.sh"
PAYLOAD='{"hook_event_name":"UserPromptSubmit","prompt":"fix this bug"}'

setup() {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/config"
  mkdir -p "$CLAUDE_CONFIG_DIR"
}

@test "emits valid hookSpecificOutput with the index" {
  run bash -c "printf '%s' '$PAYLOAD' | '$HOOK'"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.hookSpecificOutput.hookEventName == "UserPromptSubmit"'
  echo "$output" | jq -e '.hookSpecificOutput.additionalContext | contains("Additional principles (picklestack)")'
  echo "$output" | jq -e '.hookSpecificOutput.additionalContext | contains("principle-build-or-adopt")'
}

@test "picks up INDEX.md from another installed plugin" {
  d="$CLAUDE_CONFIG_DIR/plugins/cache/mkt/other/1.0.0/principles"
  mkdir -p "$d"
  echo '- **Extra** (principle-extra). Apply when testing.' > "$d/INDEX.md"
  run bash -c "printf '%s' '$PAYLOAD' | '$HOOK'"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.hookSpecificOutput.additionalContext | contains("principle-extra")'
}

@test "prints nothing and exits 0 when no INDEX.md exists" {
  empty="$BATS_TEST_TMPDIR/empty-plugin"
  mkdir -p "$empty"
  run bash -c "printf '%s' '$PAYLOAD' | CLAUDE_PLUGIN_ROOT='$empty' '$HOOK'"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
