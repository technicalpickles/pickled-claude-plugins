#!/usr/bin/env bats

HOOKS="$BATS_TEST_DIRNAME/../hooks"
HOOK="$HOOKS/compact-handoff.sh"
SID="2bad4808-cf6b-4c4a-93ae-972c890284a2"

setup() {
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  export GIT_CEILING_DIRECTORIES="$BATS_TEST_TMPDIR"
  ROOT=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  REPO="$ROOT/repo"
  git init -q -b topic "$REPO"
  LOT="$REPO/.parkinglot"
  VAULT="$ROOT/my vault"
  PARKS="$VAULT/10-19 System/12 Parked sessions"
  mkdir -p "$LOT" "$PARKS"
  printf '# Vault\n\n## Other\n\nLocation: nope\n\n## Parking\n\nText.\n\nLocation: 10-19 System/12 Parked sessions\n\n## Integrations\n' > "$VAULT/CLAUDE.md"
  TRANSCRIPT="$ROOT/session.jsonl"
  : > "$TRANSCRIPT"
}

# handoff <dir> <name> [heading] [session line]
handoff() {
  printf '# %s: thing\n\n%s\n\nBODY-TEXT\n' \
    "${3:-Parked}" "${4:-**Session:** $SID}" > "$1/$2"
}

# entry <type> <isMeta> <isSidechain> <text>
entry() {
  jq -cn --arg type "$1" --argjson meta "$2" --argjson side "$3" --arg text "$4" \
    '{type: $type, isMeta: $meta, isSidechain: $side, message: {content: [{type: "text", text: $text}]}}' \
    >> "$TRANSCRIPT"
}

skill_prompt() { entry user true false "$(printf '# Park\n\nWrite one file.\n\nPark vault: %s' "$1")"; }

# hook [cwd] [source] [agent_id] [session_id]
hook() {
  jq -n --arg cwd "${1:-$REPO}" --arg source "${2:-compact}" --arg agent "${3:-}" \
    --arg sid "${4-$SID}" --arg t "$TRANSCRIPT" \
    '{session_id: $sid, transcript_path: $t, cwd: $cwd, source: $source, hook_event_name: "SessionStart"}
     + (if $agent == "" then {} else {agent_id: $agent} end)
     | if .session_id == "" then del(.session_id) else . end' |
    "$HOOK"
}

handoff_line() { printf '%s\n' "$output" | sed -n 's/^Handoff: \(.*\) (read it .*)$/\1/p'; }

@test "a handoff this session wrote is reported with session, branch and worktree" {
  handoff "$LOT" "202612010900 thing.md"
  run hook
  [ "$status" -eq 0 ]
  [ "$output" = "After compaction (agent-meta):
Session: $SID
Branch: topic
Worktree: $REPO
Handoff: $LOT/202612010900 thing.md (read it for detail this summary dropped)" ]
}

@test "a handoff this session resumed is reported" {
  handoff "$LOT" "202612010900 thing.md" Parked \
    "$(printf '**Session:** other\n**Resumed:** 2026-12-02 10:00, session %s' "$SID")"
  run hook
  [ "$(handoff_line)" = "$LOT/202612010900 thing.md" ]
}

@test "a Checkpoint is live" {
  handoff "$LOT" "202612010900 thing-checkpoint.md" Checkpoint
  run hook
  [ "$(handoff_line)" = "$LOT/202612010900 thing-checkpoint.md" ]
}

@test "handoff content is never printed" {
  handoff "$LOT" "202612010900 thing.md"
  run hook
  [[ "$output" != *BODY-TEXT* ]]
}

@test "the vault named by the transcript is searched, spaces and all" {
  skill_prompt "$VAULT"
  handoff "$PARKS" "202612010900 thing.md"
  run hook
  [ "$(handoff_line)" = "$PARKS/202612010900 thing.md" ]
}

@test "the last vault line wins" {
  skill_prompt "$ROOT/old vault"
  skill_prompt "$VAULT"
  handoff "$PARKS" "202612010900 thing.md"
  run hook
  [ "$(handoff_line)" = "$PARKS/202612010900 thing.md" ]
}

@test "a vault mentioned outside a main-session skill prompt is ignored" {
  handoff "$PARKS" "202612010900 thing.md"
  line=$(printf 'see\nPark vault: %s' "$VAULT")
  entry assistant false false "$line"
  entry user false false "$line"
  entry user true true "$line"
  entry user true false "$(printf 'Park vault: %s\nis the line second-brain adds' "$VAULT")"
  jq -cn --arg text "$line" \
    '{type: "user", isSidechain: false, message: {content: [{type: "tool_result", content: $text}]}}' \
    >> "$TRANSCRIPT"
  run hook
  [ "$status" -eq 0 ]
  [ -z "$(handoff_line)" ]
}

@test "a linked worktree searches its own and the main checkout's .parkinglot" {
  git -C "$REPO" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m init
  git -C "$REPO" worktree add -q -b side "$ROOT/wt"
  handoff "$LOT" "202612010900 main.md"
  run hook "$ROOT/wt"
  [ "$(handoff_line)" = "$LOT/202612010900 main.md" ]
  [[ "$output" == *"Branch: side"* ]]
  [[ "$output" == *"Worktree: $ROOT/wt"* ]]
  mkdir "$ROOT/wt/.parkinglot"
  handoff "$ROOT/wt/.parkinglot" "202612020900 side.md"
  run hook "$ROOT/wt"
  [ "$(handoff_line)" = "$ROOT/wt/.parkinglot/202612020900 side.md" ]
}

@test "a subdirectory of the repo finds the toplevel .parkinglot" {
  mkdir -p "$REPO/a/b"
  handoff "$LOT" "202612010900 thing.md"
  run hook "$REPO/a/b"
  [ "$(handoff_line)" = "$LOT/202612010900 thing.md" ]
}

@test "with no handoff the block has no Handoff line" {
  handoff "$LOT" "202612010900 other.md" Parked "**Session:** someone-else"
  run hook
  [ "$status" -eq 0 ]
  [ "$output" = "After compaction (agent-meta):
Session: $SID
Branch: topic
Worktree: $REPO" ]
}

@test "retired and wrapped records are not reported" {
  handoff "$LOT" "202612010900 a.md" Retired
  handoff "$LOT" "202612020900 b-wrapped.md" Wrapped
  run hook
  [ "$status" -eq 0 ]
  [ -z "$(handoff_line)" ]
}

@test "naming the session elsewhere in a handoff does not match" {
  handoff "$LOT" "202612010900 a.md" Parked \
    "$(printf '**Session:** other\n**Retired:** closed out by session %s\nSee **Session:** %s' "$SID" "$SID")"
  run hook
  [ -z "$(handoff_line)" ]
}

@test "the newest basename wins across folders" {
  skill_prompt "$VAULT"
  handoff "$PARKS" "202612030900 newest.md"
  handoff "$LOT" "202612010900 older.md"
  handoff "$PARKS" "202612020900 middle.md"
  run hook
  [ "$(handoff_line)" = "$PARKS/202612030900 newest.md" ]
  handoff "$LOT" "202612040900 newer still.md"
  run hook
  [ "$(handoff_line)" = "$LOT/202612040900 newer still.md" ]
}

@test "outside a git repo there is no Branch or Worktree, and cwd/.parkinglot is searched" {
  mkdir -p "$ROOT/plain/.parkinglot"
  handoff "$ROOT/plain/.parkinglot" "202612010900 thing.md"
  run hook "$ROOT/plain"
  [ "$status" -eq 0 ]
  [ "$output" = "After compaction (agent-meta):
Session: $SID
Handoff: $ROOT/plain/.parkinglot/202612010900 thing.md (read it for detail this summary dropped)" ]
}

@test "a detached HEAD omits Branch" {
  git -C "$REPO" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m init
  git -C "$REPO" checkout -q --detach
  run hook
  [[ "$output" != *"Branch:"* ]]
  [[ "$output" == *"Worktree: $REPO"* ]]
}

@test "silent unless the source is compact" {
  handoff "$LOT" "202612010900 thing.md"
  for source in startup resume clear; do
    run hook "$REPO" "$source"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
  done
}

@test "silent for a subagent's compaction and without a session id" {
  handoff "$LOT" "202612010900 thing.md"
  run hook "$REPO" compact agent-123
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run hook "$REPO" compact "" ""
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# precompact [transcript] [agent_id]
precompact() {
  jq -n --arg t "${1-$TRANSCRIPT}" --arg agent "${2:-}" \
    '{trigger: "auto", hook_event_name: "PreCompact", transcript_path: $t}
     + (if $agent == "" then {} else {agent_id: $agent} end)' |
    "$HOOKS/compact-instructions.sh"
}

boundary() {
  jq -cn '{type: "system", subtype: "compact_boundary"}' >> "$TRANSCRIPT"
}

@test "PreCompact asks for the Carried notes section" {
  run precompact
  [ "$status" -eq 0 ]
  [[ "$output" == *"## Carried notes (compaction 1)
### Standing instructions
- [c1] \"the user's exact words\"
### Open"* ]]
  [[ "$output" == *"### Done"* ]]
  [[ "$output" == *"### References"* ]]
  [[ "$output" != *"{N}"* ]]
}

@test "the compaction number is the earlier boundaries plus one" {
  boundary
  entry user false false 'a mention of "subtype":"compact_boundary" in a message'
  boundary
  run precompact
  [ "$status" -eq 0 ]
  [[ "$output" == *"## Carried notes (compaction 3)"* ]]
  [[ "$output" == *"add new ones as [c3]"* ]]
}

@test "a missing or unnamed transcript counts as compaction 1" {
  for transcript in "$ROOT/nope.jsonl" ""; do
    run precompact "$transcript"
    [ "$status" -eq 0 ]
    [[ "$output" == *"## Carried notes (compaction 1)"* ]]
  done
}

@test "PreCompact is silent for a subagent's compaction" {
  run precompact "$TRANSCRIPT" agent-123
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "hooks.json wires PreCompact for all triggers and SessionStart for compact" {
  run jq -r '
    (.hooks.PreCompact[] | "PreCompact \(.matcher // "*") \(.hooks[].command)"),
    (.hooks.SessionStart[] | "SessionStart \(.matcher // "*") \(.hooks[].command)")
  ' "$HOOKS/hooks.json"
  [ "$output" = 'PreCompact * ${CLAUDE_PLUGIN_ROOT}/hooks/compact-instructions.sh
SessionStart compact ${CLAUDE_PLUGIN_ROOT}/hooks/compact-handoff.sh' ]
}

@test "runs on bash 3.2" {
  [ -x /bin/bash ] || skip "no /bin/bash"
  skill_prompt "$VAULT"
  handoff "$PARKS" "202612010900 thing.md"
  hook32() {
    jq -n --arg cwd "$REPO" --arg sid "$SID" --arg t "$TRANSCRIPT" \
      '{session_id: $sid, transcript_path: $t, cwd: $cwd, source: "compact"}' |
      /bin/bash "$HOOKS/compact-handoff.sh"
  }
  run hook32
  [ "$status" -eq 0 ]
  [ "$(handoff_line)" = "$PARKS/202612010900 thing.md" ]
  boundary
  run /bin/bash "$HOOKS/compact-instructions.sh" <<< "{\"transcript_path\":\"$TRANSCRIPT\"}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"(compaction 2)"* ]]
}
