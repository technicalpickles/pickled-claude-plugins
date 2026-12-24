#!/usr/bin/env bats
# End to end: the Stop hook against a real hk, a real git clone of a real remote, and
# `background_tasks` entries as Claude Code 2.1.357 sent them. Each case is one that
# blocked, or could have blocked, a real session. hk-agent-hooks.bats covers the gating
# with a stubbed hk.

STOP="$BATS_TEST_DIRNAME/../stop-hk-check.sh"

SUBAGENT='{"id":"ab940d8a995baf465","type":"subagent","status":"running","description":"Run delayed marker touch","agent_type":"general-purpose"}'
WORKFLOW='{"id":"wl29x9jht","type":"workflow","status":"running","description":"sleep then mark","name":"w"}'
TEAMMATE='{"id":"t2xe1zr1n","type":"teammate","status":"running","description":"Run sleep marker command"}'
SHELL_TASK='{"id":"bq8rgq34y","type":"shell","status":"running","description":"Sleep then touch marker","command":"sleep 30; touch installed.marker"}'

# A check that fails the way a half-installed project does, and passes once installed.
MISSING_IMPORT='check = new CommandSpec { command = "test -e .venv/ok || { echo Cannot find module sqlalchemy; exit 1; }" effect = "read" }'
# No effect declared, so `hk run check --safe` refuses it whatever the tree holds.
NO_EFFECT='check = "true"'

setup_file() {
  local hk
  hk=$(cd "$BATS_TEST_DIRNAME" && { mise which hk 2>/dev/null || command -v hk; }) || hk=""
  if [ -z "$hk" ]; then
    [ -z "${CI:-}" ] || { echo "CI has no hk to run the end-to-end tests with" >&2; return 1; }
    skip "no hk installed"
  fi
  export HK_DIR="${hk%/*}"
}

setup() {
  export PATH="$HK_DIR:$PATH"
  # Keep the developer's git config (signing, global excludes) out of the fixtures.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com
  export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
  ORIGIN="$BATS_TEST_TMPDIR/origin.git"
  REPO="$BATS_TEST_TMPDIR/repo"
}

clone_of() { # clone_of <hk step body>: push a project to a remote and clone it
  local seed="$BATS_TEST_TMPDIR/seed"
  local version
  version=$(hk --version | sed -n '1s/^hk \([0-9.]*\).*/\1/p')
  git init -q -b main "$seed"
  cat > "$seed/hk.pkl" <<PKL
amends "package://github.com/jdx/hk/releases/download/v$version/hk@$version#/Config.pkl"
hooks {
  ["check"] {
    steps {
      ["probe"] = new Step { $1 }
    }
  }
}
PKL
  echo '.venv/' > "$seed/.gitignore"
  echo 'x = 1' > "$seed/app.py"
  git -C "$seed" add -A
  git -C "$seed" commit -qm init
  git clone -q --bare "$seed" "$ORIGIN"
  git clone -q "$ORIGIN" "$REPO"
}

stop_with() { # stop_with [background_tasks entry] [stop_hook_active]
  jq -nc --arg cwd "$REPO" --argjson tasks "[${1:-}]" --argjson active "${2:-false}" \
    '{session_id: "e2e", cwd: $cwd, hook_event_name: "Stop", stop_hook_active: $active, background_tasks: $tasks}' |
    bash "$STOP"
}

assert_blocks() { # assert_blocks <text the reason must hold>
  [ "$status" -eq 0 ]
  echo "$output" | jq -e --arg why "$1" '.decision == "block" and (.reason | contains($why))' ||
    { echo "expected a block mentioning '$1', got: $output"; return 1; }
}

assert_quiet() {
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "expected silence, got: $output"; return 1; }
}

# --- a repo the session only read ---

@test "read-only: a clean clone is left alone, even with a config --safe refuses" {
  clone_of "$NO_EFFECT"

  run stop_with

  assert_quiet
}

@test "read-only: a nested Claude worktree and local settings don't make it dirty" {
  clone_of "$NO_EFFECT"
  git -C "$REPO" worktree add -q "$REPO/.claude/worktrees/other" -b other
  echo '{}' > "$REPO/.claude/settings.local.json"

  run stop_with

  assert_quiet
}

@test "read-only: a fresh clone with nothing installed yet is left alone" {
  clone_of "$MISSING_IMPORT"

  run stop_with "$SHELL_TASK"

  assert_quiet
}

# --- work that is only here ---

@test "local work: an edited file is checked" {
  clone_of "$MISSING_IMPORT"
  echo 'x = 2' > "$REPO/app.py"

  run stop_with

  assert_blocks sqlalchemy
}

@test "local work: a new untracked file is checked, including one under .claude" {
  clone_of "$MISSING_IMPORT"
  mkdir -p "$REPO/.claude/hooks"
  touch "$REPO/.claude/hooks/new.sh"

  run stop_with

  assert_blocks sqlalchemy
}

@test "local work: a whole-project step still runs on a commit until a remote has it" {
  clone_of "$MISSING_IMPORT"
  git -C "$REPO" commit -qm local --allow-empty

  run stop_with
  assert_blocks sqlalchemy

  git -C "$REPO" push -q origin main
  run stop_with
  assert_quiet
}

@test "local work: a repo with no remote is checked" {
  clone_of "$MISSING_IMPORT"
  git -C "$REPO" remote remove origin

  run stop_with

  assert_blocks sqlalchemy
}

@test "local work: a passing check says nothing" {
  clone_of "$MISSING_IMPORT"
  mkdir -p "$REPO/.venv" && touch "$REPO/.venv/ok"
  echo 'x = 2' > "$REPO/app.py"

  run stop_with

  assert_quiet
}

@test "local work: hk lets the turn end once a Stop hook has already continued it" {
  clone_of "$MISSING_IMPORT"
  echo 'x = 2' > "$REPO/app.py"

  run stop_with "" true

  assert_quiet
}

# --- work still in flight ---

@test "in flight: a half-edited tree waits for the subagent, then is checked" {
  clone_of "$MISSING_IMPORT"
  echo 'x = 2' > "$REPO/app.py"

  run stop_with "$SUBAGENT"
  assert_quiet

  run stop_with
  assert_blocks sqlalchemy
}

@test "in flight: a workflow is waited for too" {
  clone_of "$MISSING_IMPORT"
  echo 'x = 2' > "$REPO/app.py"

  run stop_with "$WORKFLOW"

  assert_quiet
}

@test "in flight: a teammate is not, since an idle one stays running" {
  clone_of "$MISSING_IMPORT"
  echo 'x = 2' > "$REPO/app.py"

  run stop_with "$TEAMMATE"

  assert_blocks sqlalchemy
}

# A known gap, pinned so that changing it is a decision: a shell may be a dev server.
@test "in flight: setup in a background shell still blocks a tree with local work" {
  clone_of "$MISSING_IMPORT"
  echo 'x = 2' > "$REPO/app.py"

  run stop_with "$SHELL_TASK"

  assert_blocks sqlalchemy
}

# --- the escape hatch ---

MUTE="$BATS_TEST_DIRNAME/../mute-hk-check.sh"

type_prompt() { # type_prompt <text> [session_id]
  jq -nc --arg prompt "$1" --arg sid "${2:-e2e}" \
    '{session_id: $sid, hook_event_name: "UserPromptSubmit", prompt: $prompt}' | bash "$MUTE"
}

assert_says() { # assert_says <text the reply must hold>
  [ "$status" -eq 0 ]
  echo "$output" | jq -e --arg why "$1" '.decision == "block" and (.reason | contains($why))'
}

@test "mute: /hk:mute silences this session only, until /hk:unmute" {
  clone_of "$MISSING_IMPORT"
  echo 'x = 2' > "$REPO/app.py"
  export CLAUDE_PLUGIN_DATA="$BATS_TEST_TMPDIR/data"

  run type_prompt '/hk:mute'
  assert_says 'muted for this session'
  run stop_with
  assert_quiet

  # Another session in the same repo is still checked, and so is a manual run.
  run bash -c 'jq -nc --arg cwd "$1" "{session_id: \"other\", cwd: \$cwd}" | bash "$2"' _ "$REPO" "$STOP"
  assert_blocks sqlalchemy
  run hk --cd "$REPO" run check --safe
  [ "$status" -ne 0 ]

  run type_prompt '/hk:unmute'
  assert_says 'back on'
  run stop_with
  assert_blocks sqlalchemy
}

@test "mute: only the command itself mutes, not a prompt that mentions it" {
  export CLAUDE_PLUGIN_DATA="$BATS_TEST_TMPDIR/data"

  for text in 'what does /hk:mute do?' '/hk:muted' '/other:mute' 'hk:mute'; do
    run type_prompt "$text"
    [ "$status" -eq 0 ]
    [ -z "$output" ] || { echo "'$text' was handled: $output"; return 1; }
  done
  [ ! -e "$CLAUDE_PLUGIN_DATA/muted" ]
}

@test "mute: unmute without a mute says so" {
  export CLAUDE_PLUGIN_DATA="$BATS_TEST_TMPDIR/data"

  run type_prompt '/hk:unmute'

  assert_says "wasn't muted"
}

@test "mute: without a data directory it says nothing changed, and the check stays on" {
  clone_of "$MISSING_IMPORT"
  echo 'x = 2' > "$REPO/app.py"
  unset CLAUDE_PLUGIN_DATA

  run type_prompt '/hk:mute'
  assert_says 'nothing changed'
  run stop_with
  assert_blocks sqlalchemy
}

skill_call() { # skill_call <args> [agent_id] [skill]
  jq -nc --arg args "$1" --arg agent "${2:-}" --arg skill "${3:-hk:mute}" \
    '{session_id: "e2e", hook_event_name: "PostToolUse", tool_name: "Skill", tool_input: {skill: $skill, args: $args}}
     + (if $agent == "" then {} else {agent_id: $agent} end)' | bash "$MUTE"
}

@test "mute by Claude: a block says how, and a reason mutes and reaches the user" {
  clone_of "$MISSING_IMPORT"
  echo 'x = 2' > "$REPO/app.py"
  export CLAUDE_PLUGIN_DATA="$BATS_TEST_TMPDIR/data"
  run stop_with
  assert_blocks 'skill "hk:mute"'

  run skill_call 'deps are not installed in this checkout'
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.systemMessage | contains("deps are not installed")'

  run stop_with
  assert_quiet
}

@test "mute by Claude: no reason, or a subagent asking, mutes nothing" {
  clone_of "$MISSING_IMPORT"
  echo 'x = 2' > "$REPO/app.py"
  export CLAUDE_PLUGIN_DATA="$BATS_TEST_TMPDIR/data"

  run skill_call '  '
  echo "$output" | jq -e '.hookSpecificOutput.additionalContext | contains("not muted")'
  run skill_call 'a reason' agent-1
  echo "$output" | jq -e '.hookSpecificOutput.additionalContext | contains("not muted")'

  run stop_with
  assert_blocks sqlalchemy
}

@test "unmute by Claude: the check comes back and the user is told; a subagent can't" {
  clone_of "$MISSING_IMPORT"
  echo 'x = 2' > "$REPO/app.py"
  export CLAUDE_PLUGIN_DATA="$BATS_TEST_TMPDIR/data"
  run skill_call 'deps are not installed in this checkout'

  run skill_call '' agent-1 hk:unmute
  echo "$output" | jq -e '.hookSpecificOutput.additionalContext | contains("not unmuted")'
  run stop_with
  assert_quiet

  run skill_call '' '' hk:unmute
  echo "$output" | jq -e '.systemMessage | contains("back on")'
  run stop_with
  assert_blocks sqlalchemy
}
