#!/usr/bin/env bats
# `task export` returns completed and deleted tasks too. A recipe in SKILL.md
# that exports without a status presents closed work as open.

SKILL="$BATS_TEST_DIRNAME/../../skills/taskwarrior/SKILL.md"

# Recipe lines: a command starting with `task `, or a table row with `task `.
# Explicit UUID arguments and `entry.after` already bound the result.
unscoped_exports() {
  grep -n -E '^(task |\|.*`task )[^|]*export' "$1" |
    grep -v -E 'status:|task (UUID1|[0-9a-f]{8} |A B|<uuid>)|entry\.after' || true
}

@test "every export recipe in SKILL.md names a status" {
  run unscoped_exports "$SKILL"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "the check catches a bare export in a command and in a table row" {
  fixture="$BATS_TEST_TMPDIR/skill.md"
  printf '%s\n' \
    'task export | jq .' \
    '| "Find tasks" | `task export \| jq .` |' \
    'task status:pending export | jq .' \
    'task UUID1 UUID2 export | jq .' > "$fixture"

  run unscoped_exports "$fixture"

  [ "${#lines[@]}" -eq 2 ]
}
