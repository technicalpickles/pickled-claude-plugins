#!/usr/bin/env bats

HOOK="$BATS_TEST_DIRNAME/../hooks/unpark-title.sh"

setup() {
  DIR="$BATS_TEST_TMPDIR/vault"
  mkdir -p "$DIR"
  HANDOFF="$DIR/202612111112 herdr nvim comments.md"
  printf '# Parked: herdr nvim comments\n\n**Session:** x\n' > "$HANDOFF"
  TRANSCRIPT="$BATS_TEST_TMPDIR/session.jsonl"
}

hook() {
  jq -n --arg prompt "$1" --arg cwd "${2:-$BATS_TEST_TMPDIR}" --arg t "$TRANSCRIPT" \
    '{prompt: $prompt, cwd: $cwd, transcript_path: $t, hook_event_name: "UserPromptSubmit"}' |
    "$HOOK"
}

title_of() { printf '%s' "$output" | jq -r '.hookSpecificOutput.sessionTitle'; }

@test "plain 'unpark <path>' titles the session with the handoff topic" {
  run hook "unpark $HANDOFF"
  [ "$status" -eq 0 ]
  [ "$(title_of)" = "herdr nvim comments" ]
  [ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.hookEventName')" = "UserPromptSubmit" ]
}

@test "slash and namespaced forms match" {
  run hook "/unpark $HANDOFF"
  [ "$(title_of)" = "herdr nvim comments" ]
  run hook "/agent-meta:unpark $HANDOFF"
  [ "$(title_of)" = "herdr nvim comments" ]
}

@test "a quoted path and a path with spaces are read whole" {
  run hook "unpark \"$HANDOFF\""
  [ "$(title_of)" = "herdr nvim comments" ]
  run hook "unpark '$HANDOFF'"
  [ "$(title_of)" = "herdr nvim comments" ]
}

@test "a relative path resolves against the hook's cwd" {
  run hook "unpark ./202612111112 herdr nvim comments.md" "$DIR"
  [ "$(title_of)" = "herdr nvim comments" ]
}

@test "a Checkpoint handoff is titled too" {
  printf '# Checkpoint: idle thing\n' > "$HANDOFF"
  run hook "unpark $HANDOFF"
  [ "$(title_of)" = "idle thing" ]
}

@test "a Wrapped record is left alone" {
  printf '# Wrapped: done thing\n' > "$HANDOFF"
  run hook "unpark $HANDOFF"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a title longer than 60 characters is cut" {
  printf '# Parked: %s\n' "$(printf 'a%.0s' $(seq 1 90))" > "$HANDOFF"
  run hook "unpark $HANDOFF"
  [ "$(title_of | tr -d '\n' | wc -c | tr -d ' ')" = "60" ]
}

@test "a session that already has a title is left alone" {
  printf '{"type":"custom-title","customTitle":"mine","sessionId":"s"}\n' > "$TRANSCRIPT"
  run hook "unpark $HANDOFF"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a missing transcript still titles the session" {
  rm -f "$TRANSCRIPT"
  run hook "unpark $HANDOFF"
  [ "$(title_of)" = "herdr nvim comments" ]
}

@test "a name instead of a path, a missing file, and other prompts print nothing" {
  run hook "unpark herdr nvim"
  [ -z "$output" ]
  run hook "unpark $DIR/nope.md"
  [ -z "$output" ]
  run hook "unpark"
  [ -z "$output" ]
  run hook "please unpark $HANDOFF"
  [ -z "$output" ]
  run hook "say OK"
  [ -z "$output" ]
}

@test "only the first line of a multi-line prompt is read" {
  run hook "$(printf 'unpark %s\nand also do things' "$HANDOFF")"
  [ "$(title_of)" = "herdr nvim comments" ]
}

@test "runs on bash 3.2" {
  [ -x /bin/bash ] || skip "no /bin/bash"
  run /bin/bash -c "jq -n --arg p 'unpark $HANDOFF' '{prompt:\$p,cwd:\"/\"}' | /bin/bash '$HOOK'"
  [ "$(title_of)" = "herdr nvim comments" ]
}
