#!/usr/bin/env bats
# Tests for the primary-checkout guard. git runs for real against throwaway repos
# (a primary checkout with an origin, plus a linked worktree); the hook is fed
# PreToolUse JSON and always run under /bin/bash.

HOOK="$BATS_TEST_DIRNAME/../guard-primary-checkout.sh"

setup() {
  # Keep the host's git config (signing, hooks, aliases) out of the throwaway repos.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset PICKLED_GIT_PRIMARY_GUARD
  TMP="$BATS_TEST_TMPDIR/t"
  ORIGIN="$TMP/origin.git"
  PRIMARY="$TMP/my repo"
  WT="$TMP/my wt"
  mkdir -p "$TMP"
  git init -q -b main "$PRIMARY"
  git -C "$PRIMARY" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  git clone -q --bare "$PRIMARY" "$ORIGIN"
  git -C "$PRIMARY" remote add origin "$ORIGIN"
  git -C "$PRIMARY" fetch -q origin
  git -C "$PRIMARY" remote set-head origin main
  git -C "$PRIMARY" branch -q --set-upstream-to=origin/main main
  git -C "$PRIMARY" worktree add -q -b feat "$WT"
}

run_hook() { # run_hook <command> [cwd]
  local cwd=${2:-$PRIMARY}
  run bash -c "jq -n --arg c \"\$1\" --arg d \"\$2\" '{tool_name:\"Bash\",cwd:\$d,tool_input:{command:\$c}}' | /bin/bash '$HOOK'" _ "$1" "$cwd"
}

assert_denied() {
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.permissionDecision')" = deny ]
  [ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.hookEventName')" = PreToolUse ]
}

assert_silent() {
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "git commit in the primary is denied, with the worktree recipe" {
  run_hook "git commit -m x"
  assert_denied
  reason=$(printf '%s' "$output" | jq -r '.hookSpecificOutput.permissionDecisionReason')
  [[ "$reason" == *"wt switch --create"* ]]
  [[ "$reason" == *"git worktree add -b"* ]]
  [[ "$reason" == *"git-worktrees"* ]]
}

@test "git commit in the linked worktree is silent" {
  run_hook "git commit -m x" "$WT"
  assert_silent
}

@test "every HEAD-moving subcommand is denied in the primary" {
  for c in "commit -m x" "pull origin main" "merge feat" "rebase main" "reset --hard" \
    "checkout feat" "switch feat" "cherry-pick abc" "revert abc" "am x.patch" \
    "stash pop" "stash apply"; do
    run_hook "git $c"
    assert_denied
  done
}

@test "git -C <primary> pull from a worktree cwd is denied" {
  run_hook "git -C \"$PRIMARY\" pull origin main" "$WT"
  assert_denied
}

@test "git -C <worktree> commit from the primary cwd is silent" {
  run_hook "git -C \"$WT\" commit -m x"
  assert_silent
}

@test "git -C relative to cwd" {
  run_hook "git -C ../my\\ repo commit -m x" "$WT"
  assert_denied
  run_hook "git -C '../my wt' commit -m x" "$PRIMARY"
  assert_silent
}

@test "options before the subcommand are skipped" {
  run_hook "git -c user.name=x --no-pager commit -m x"
  assert_denied
  run_hook "git -c user.name=x -C \"$WT\" commit -m x"
  assert_silent
}

@test "pull --ff-only on a clean default branch is silent" {
  run_hook "git pull --ff-only"
  assert_silent
  run_hook "git pull --ff-only origin main"
  assert_silent
}

@test "pull --ff-only on a dirty tree is denied" {
  touch "$PRIMARY/untracked"
  run_hook "git pull --ff-only"
  assert_denied
}

@test "pull --ff-only on a non-default branch is denied" {
  git -C "$PRIMARY" checkout -q -b other
  run_hook "git pull --ff-only"
  assert_denied
}

@test "pull --ff-only of some other branch is denied" {
  run_hook "git pull --ff-only origin feat"
  assert_denied
}

@test "plain pull on the default branch is denied" {
  run_hook "git pull"
  assert_denied
}

@test "cd <primary> && git commit from elsewhere is denied" {
  run_hook "cd \"$PRIMARY\" && git commit -m x" "$TMP"
  assert_denied
}

@test "cd <worktree> && git commit from the primary is silent" {
  run_hook "cd \"$WT\" && git commit -m x" "$PRIMARY"
  assert_silent
}

@test "cd relative to cwd, with spaces in the paths" {
  run_hook "cd 'my repo' && git commit -m x" "$TMP"
  assert_denied
  run_hook "cd my\\ wt && git commit -m x" "$TMP"
  assert_silent
}

@test "git -C is relative to a preceding cd" {
  run_hook "cd \"$TMP\" && git -C 'my repo' commit -m x" "$WT"
  assert_denied
  run_hook "cd \"$TMP\" && git -C 'my wt' commit -m x" "$PRIMARY"
  assert_silent
}

@test "a later segment is judged after an earlier one passes" {
  run_hook "git status && git commit -m x"
  assert_denied
  run_hook "git status; git log | cat; git merge feat"
  assert_denied
  run_hook "false || git reset --hard"
  assert_denied
  run_hook "git status
git commit -m x"
  assert_denied
}

@test "read-only and non-HEAD-moving commands are silent in the primary" {
  for c in "status" "log" "diff" "fetch" "branch" "branch x" "worktree add -b x ../x" \
    "stash list" "stash show -p" "stash drop" "stash clear" "show HEAD" "push origin main"; do
    run_hook "git $c"
    assert_silent
  done
}

@test "every way of stashing changes away is denied in the primary" {
  for c in "stash" "stash -u" "stash -m wip" "stash -- a.txt" "stash push" "stash push -m wip a.txt" \
    "stash save wip" "stash branch x" "stash >/dev/null 2>&1" "stash 2>/dev/null"; do
    run_hook "git $c"
    assert_denied
  done
}

@test "stashing in the linked worktree is silent" {
  run_hook "git stash" "$WT"
  assert_silent
  run_hook "git -C \"$WT\" stash push -m x"
  assert_silent
}

@test "the deny message names the stash form that was used" {
  run_hook "git stash push -m x"
  [[ "$output" == *'`git stash push` would run'* ]]
  run_hook "git stash -u"
  [[ "$output" == *'`git stash` would run'* ]]
}

@test "reading the stash inside a command substitution is silent" {
  run_hook "n=\$(cd .; git stash list)"
  assert_silent
}

@test "git restore is denied when it writes the working tree" {
  for c in "a.txt" "." "-- a.txt" "-W a.txt" "--source HEAD~1 a.txt" "-s HEAD a.txt" "-sS a.txt" \
    "--staged --worktree a.txt" "-S -W a.txt" "-SW a.txt" "-- --staged"; do
    run_hook "git restore $c"
    assert_denied
  done
}

@test "git restore --staged only touches the index, so it is silent" {
  for c in "--staged a.txt" "-S a.txt" "-qS a.txt" "--staged --source=HEAD~1 a.txt" "-S -s HEAD a.txt" \
    "--staged -- a.txt" "a.txt --staged" "--staged -- -W"; do
    run_hook "git restore $c"
    assert_silent
  done
}

@test "git restore in the linked worktree is silent" {
  run_hook "git restore ." "$WT"
  assert_silent
}

@test "non-git commands are silent" {
  run_hook "ls -la"
  assert_silent
  run_hook "gitk --all"
  assert_silent
}

@test "quoted text that merely mentions git commands is silent" {
  run_hook "echo \"git commit\""
  assert_silent
  run_hook "echo 'a && git commit -m x'"
  assert_silent
}

@test "commit message with &&, ;, newline or git words does not trip the worktree case" {
  run_hook "git -C \"$WT\" commit -m \"a && git reset b\""
  assert_silent
  run_hook "git -C \"$WT\" commit -m 'a; git reset --hard'"
  assert_silent
  run_hook "git -C \"$WT\" commit -m \"first
git reset --hard\""
  assert_silent
  run_hook "git commit -m \"x || git merge y\"" "$WT"
  assert_silent
}

@test "a quoted && does not hide the real command" {
  run_hook "git commit -m \"a && b\""
  assert_denied
  run_hook "echo \"a;b\" && git commit -m x"
  assert_denied
}

@test "escaped quote inside a double-quoted message" {
  run_hook "git -C \"$WT\" commit -m \"say \\\"hi\\\" && git reset\""
  assert_silent
}

@test "heredoc commit message in a worktree is silent, in the primary is denied" {
  msg=$'git commit -m "$(cat <<'"'"'EOF'"'"'\nfix: thing\n\nit'"'"'s a \"quote\" and\ngit reset --hard\nEOF\n)"'
  run_hook "$msg" "$WT"
  assert_silent
  run_hook "$msg" "$PRIMARY"
  assert_denied
}

@test "heredoc body lines are not parsed as commands" {
  msg=$'cat > notes.txt <<EOF\ngit commit -m x\nEOF\ngit -C '"'$WT'"' status'
  run_hook "$msg"
  assert_silent
}

@test "opt-out env var silences the guard" {
  PICKLED_GIT_PRIMARY_GUARD=off run_hook "git commit -m x"
  assert_silent
}

@test "opt-out still reads its input, so the writer never hits a broken pipe" {
  run env PICKLED_GIT_PRIMARY_GUARD=off /bin/bash -c \
    '{ sleep 0.2; echo "{}"; } 2>/dev/null | /bin/bash "$1"; exit "${PIPESTATUS[0]}"' _ "$HOOK"
  assert_silent
}

@test "a separator is still seen wherever it falls in a long command" {
  for n in 985 990 995 998 999 1000 1001 1002 1003 1005 1010 2000; do
    pad=$(printf '%*s' "$n" '' | tr ' ' x)
    run_hook "echo $pad 2>&1 && git commit -m x"
    assert_denied
    run_hook "echo '$pad && git commit -m x'"
    assert_silent
  done
}

@test "a bare git init scratch repo is a primary checkout too" {
  git init -q -b main "$TMP/scratch"
  run_hook "git commit -m x" "$TMP/scratch"
  assert_denied
}

@test "a bare repository is not a primary checkout" {
  run_hook "git commit -m x" "$ORIGIN"
  assert_silent
}

@test "a directory that does not exist or is not a repo fails open" {
  run_hook "cd /nonexistent/dir && git commit -m x"
  assert_silent
  run_hook "git commit -m x" "$BATS_TEST_TMPDIR"
  assert_silent
}

@test "malformed JSON and empty input exit 0 silently" {
  run bash -c "printf 'not json{' | /bin/bash '$HOOK'"
  assert_silent
  run bash -c "/bin/bash '$HOOK' < /dev/null"
  assert_silent
  run bash -c "printf '{\"tool_input\":{}}' | /bin/bash '$HOOK'"
  assert_silent
}

@test "missing jq exits 0 silently" {
  run_hook "git commit -m x"
  assert_denied
  nojq="$BATS_TEST_TMPDIR/nojq"
  mkdir -p "$nojq"
  for tool in git cat sed awk head tr dirname basename; do ln -s "$(command -v "$tool")" "$nojq/$tool"; done
  payload=$(jq -n --arg d "$PRIMARY" '{cwd:$d,tool_input:{command:"git commit -m x"}}')
  run env PATH="$nojq" /bin/bash -c "printf '%s' '$payload' | /bin/bash '$HOOK'"
  assert_silent
}
