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

# Put a commit on origin's main that adds <file>, unseen by the primary.
push_upstream() { # push_upstream <file>
  git clone -q "$ORIGIN" "$TMP/other"
  echo upstream >"$TMP/other/$1"
  git -C "$TMP/other" add -- "$1"
  git -C "$TMP/other" -c user.name=t -c user.email=t@t commit -q -m "add $1"
  git -C "$TMP/other" push -q origin main
}

assert_reason() { # assert_reason <text>...
  local reason want
  assert_denied
  reason=$(printf '%s' "$output" | jq -r '.hookSpecificOutput.permissionDecisionReason')
  for want in "$@"; do
    [[ "$reason" == *"$want"* ]] || { echo "missing '$want' in: $reason"; return 1; }
  done
}

@test "pull --ff-only with only untracked files is silent, and the pull keeps them" {
  push_upstream incoming
  echo mine >"$PRIMARY/untracked"
  run_hook "git pull --ff-only origin main"
  assert_silent
  git -C "$PRIMARY" pull -q --ff-only origin main
  [ "$(cat "$PRIMARY/untracked")" = mine ]
  [ "$(cat "$PRIMARY/incoming")" = upstream ]
}

# The guard relies on this: git itself refuses a fast-forward over an untracked file.
@test "pull --ff-only that would overwrite an untracked file is left to git, which refuses" {
  push_upstream incoming
  echo mine >"$PRIMARY/incoming"
  run_hook "git pull --ff-only origin main"
  assert_silent
  run git -C "$PRIMARY" pull --ff-only origin main
  [ "$status" -ne 0 ]
  [ "$(cat "$PRIMARY/incoming")" = mine ]
}

@test "pull --ff-only with tracked changes is denied and names the files" {
  push_upstream "a file"
  git -C "$PRIMARY" pull -q --ff-only origin main
  echo edit >>"$PRIMARY/a file"
  echo new >"$PRIMARY/staged"
  git -C "$PRIMARY" add staged
  touch "$PRIMARY/untracked"
  run_hook "git pull --ff-only"
  assert_reason "a file" "staged" "uncommitted changes"
  [[ "$output" != *untracked* ]]
}

@test "a long list of changed files is cut short with a count" {
  for n in 1 2 3 4 5 6 7 8; do echo x >"$PRIMARY/f$n"; done
  git -C "$PRIMARY" add .
  run_hook "git pull --ff-only"
  assert_reason '`f1`, `f2`' "f5" "and 3 more"
  [[ "$output" != *f6* ]]
}

@test "pull --ff-only on a non-default branch is denied" {
  git -C "$PRIMARY" checkout -q -b other
  run_hook "git pull --ff-only"
  assert_reason '`other`' '`main`'
}

@test "pull --ff-only on a detached HEAD is denied" {
  git -C "$PRIMARY" checkout -q --detach
  run_hook "git pull --ff-only"
  assert_reason "detached"
}

@test "pull --ff-only with no origin/HEAD is denied and says how to set it" {
  git -C "$PRIMARY" remote set-head origin --delete
  run_hook "git pull --ff-only"
  assert_reason "git remote set-head origin --auto"
}

@test "a redirect on an allowed pull doesn't count as a branch" {
  for r in "2>&1" "2>&1 | tail -3" "2>/dev/null" "> /dev/null 2>&1" ">> pull.log 2>&1" ">log.\$!" ">/dev/null" "&>/dev/null"; do
    run_hook "git pull --ff-only origin main $r"
    assert_silent
  done
}

@test "a redirect doesn't hide another branch" {
  # The parser splits at the | in >|, so the words after it land in another segment.
  for c in "origin feat 2>&1" "2>&1 origin feat" "> /dev/null origin feat" "origin main feat 2>/dev/null" \
    ">| log origin feat" "origin 2>|log feat" ">>| log origin feat" ">&| log origin feat" \
    "&>| log origin feat" ">>&| log origin feat" "2>& log origin feat" "origin main <(true)" \
    "origin >! feat" "origin 2>log! feat" "origin >log.\$! feat" "origin >log\\& feat"; do
    run_hook "git pull --ff-only $c"
    assert_denied
  done
}

@test "a later flag that cancels --ff-only is denied" {
  for f in --no-ff --ff; do
    run_hook "git pull --ff-only $f origin main"
    assert_reason 'without `--ff-only`'
  done
}

@test "pull --ff-only of some other branch is denied" {
  run_hook "git pull --ff-only origin feat"
  assert_reason '`origin feat`' "git pull --ff-only origin main"
}

@test "plain pull on the default branch is denied" {
  run_hook "git pull"
  assert_reason 'without `--ff-only`' "git pull --ff-only origin main"
}

@test "merge --ff-only of the default branch on a clean checkout is silent, and fast-forwards" {
  for c in "merge -q --ff-only origin/main" "merge --ff-only" "merge origin/main --ff-only 2>&1 | tail -3"; do
    run_hook "git $c"
    assert_silent
  done
  git -C "$WT" -c user.name=t -c user.email=t@t commit -q --allow-empty -m next
  git -C "$WT" push -q origin feat:main
  git -C "$PRIMARY" fetch -q
  run_hook "git merge --ff-only origin/main"
  assert_silent
  git -C "$PRIMARY" merge -q --ff-only origin/main
  [ "$(git -C "$PRIMARY" rev-parse HEAD)" = "$(git -C "$WT" rev-parse HEAD)" ]
}

@test "merge --ff-only of the default branch is denied when the pull would be, and says why" {
  git -C "$PRIMARY" switch -q -c other
  run_hook "git merge --ff-only origin/main"
  assert_reason 'this checkout is on `other`' "git pull --ff-only origin main"
}

@test "merge --ff-only with tracked changes is denied and names the files" {
  echo a > "$PRIMARY/f"
  git -C "$PRIMARY" add f
  run_hook "git merge --ff-only origin/main"
  assert_reason 'uncommitted changes to: `f`'
}

@test "any other merge is denied with no pull explanation" {
  for c in "merge feat" "merge --ff-only feat" "merge origin/main" "merge --ff-only --no-ff origin/main" "merge --ff-only origin main" "merge --ff-only origin/main feat"; do
    run_hook "git $c"
    assert_denied
    reason=$(printf '%s' "$output" | jq -r '.hookSpecificOutput.permissionDecisionReason')
    [[ "$reason" != *"git pull"* ]]
  done
}

# Puts the primary one commit behind origin/main, with a file in that commit.
fall_behind() {
  BASE=$(git -C "$PRIMARY" rev-parse HEAD)
  echo x > "$WT/new"
  git -C "$WT" add new
  git -C "$WT" -c user.name=t -c user.email=t@t commit -q -m next
  git -C "$WT" push -q origin feat:main
  git -C "$PRIMARY" fetch -q
}

# Every form the guard lets through, so each can be run for real.
allowed_forms() {
  local f
  for f in "" -q --quiet -v --verbose --progress --no-progress --stat --no-stat -n --no-edit; do
    echo "merge --ff-only $f origin/main"
    echo "pull --ff-only $f origin main"
  done
  for f in -p --prune --tags --no-tags --no-rebase --rebase=false --no-autostash --no-recurse-submodules; do
    echo "pull --ff-only $f origin main"
  done
  echo "merge --ff-only"
  echo "pull --ff-only"
  echo "pull --ff-only origin"
}

@test "every allowed form leaves a clean tree and fast-forwards to origin/main" {
  fall_behind
  while IFS= read -r c; do
    git -C "$PRIMARY" reset -q --hard "$BASE"
    run_hook "git $c"
    assert_silent || { echo "denied: $c: $output"; return 1; }
    git -C "$PRIMARY" $c >/dev/null 2>&1 || { echo "git failed: $c"; return 1; }
    [ -z "$(git -C "$PRIMARY" status --porcelain)" ] || { echo "dirty after: $c"; return 1; }
    [ "$(git -C "$PRIMARY" rev-parse HEAD)" = "$(git -C "$PRIMARY" rev-parse origin/main)" ] || { echo "not at origin/main: $c"; return 1; }
  done < <(allowed_forms)
}

@test "no allowed form moves a diverged branch" {
  fall_behind
  git -C "$PRIMARY" -c user.name=t -c user.email=t@t commit -q --allow-empty -m local
  local head
  head=$(git -C "$PRIMARY" rev-parse HEAD)
  while IFS= read -r c; do
    run git -C "$PRIMARY" $c
    [ "$status" -ne 0 ] || { echo "succeeded: $c"; return 1; }
    [ "$(git -C "$PRIMARY" rev-parse HEAD)" = "$head" ] || { echo "HEAD moved: $c"; return 1; }
    [ -z "$(git -C "$PRIMARY" status --porcelain)" ] || { echo "dirty after: $c"; return 1; }
  done < <(allowed_forms)
}

@test "an unlisted flag is denied by name, however git would read it" {
  for f in --squash --squ --squas --no-f --strategy=ours -sours -qsours -Xtheirs --rebase --autostash --recurse-submodules; do
    for c in "merge --ff-only $f origin/main" "pull --ff-only $f origin main"; do
      run_hook "git $c"
      assert_reason "\`$f\` is not one of the flags" || { echo "for: $c"; return 1; }
    done
  done
}

@test "with no branch named, main must track origin/main" {
  git -C "$PRIMARY" push -q origin main:side
  git -C "$PRIMARY" branch -q --set-upstream-to=origin/side main
  for c in "merge --ff-only" "pull --ff-only" "pull --ff-only origin"; do
    run_hook "git $c"
    assert_reason 'does not track `origin/main`' || { echo "for: $c"; return 1; }
  done
  for c in "merge --ff-only origin/main" "pull --ff-only origin main"; do
    run_hook "git $c"
    assert_silent
  done
}

@test "with no origin/HEAD, an unrelated merge gets no pull explanation" {
  git -C "$PRIMARY" remote set-head origin --delete
  run_hook "git merge --ff-only feat"
  assert_denied
  [[ "$output" != *"pull of the default branch"* ]]
  run_hook "git merge --ff-only origin/main"
  assert_reason 'set-head origin --auto'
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

# --- marked retry

MARK="git -c pickled.primaryCheckout=ask"

run_hook_mode() { # run_hook_mode <permission mode> <command>
  run bash -c "jq -n --arg m \"\$1\" --arg c \"\$2\" --arg d \"\$3\" '{permission_mode:\$m,cwd:\$d,tool_input:{command:\$c}}' | /bin/bash '$HOOK'" _ "$1" "$2" "$PRIMARY"
}

assert_asked() {
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.permissionDecision')" = ask ]
}

@test "the deny message gives the marked form, and that form asks" {
  run_hook "git stash push -m x"
  assert_reason "$MARK"
  run_hook "$MARK stash push -m x"
  assert_asked
  [[ "$output" == *'`git stash push`'* ]]
  [[ "$output" == *"$PRIMARY"* ]]
}

@test "every denied subcommand asks when marked" {
  for c in "commit -m x" "pull origin main" "merge feat" "rebase main" "reset --hard" "checkout feat" \
    "switch feat" "cherry-pick abc" "revert abc" "am x.patch" "stash" "restore a.txt"; do
    run_hook "$MARK $c"
    assert_asked || { echo "for: $c: $output"; return 1; }
  done
  run_hook "$MARK -C \"$PRIMARY\" stash" "$WT"
  assert_asked
}

@test "an unmarked command in the same line is still denied, in either order" {
  for c in "$MARK stash && git reset --hard" "git reset --hard; $MARK stash"; do
    run_hook "$c"
    assert_denied
  done
}

@test "a marked command that is allowed anyway is silent" {
  run_hook "$MARK pull --ff-only origin main"
  assert_silent
  run_hook "$MARK commit -m x" "$WT"
  assert_silent
}

@test "only the exact marker, before the subcommand, asks" {
  for c in "git -c pickled.primaryCheckout=allow stash" "git -c pickled.primaryCheckout stash" \
    "git commit -m x -c pickled.primaryCheckout=ask" "git commit -m 'git -c pickled.primaryCheckout=ask stash'"; do
    run_hook "$c"
    assert_denied || { echo "for: $c"; return 1; }
  done
}

@test "modes that don't prompt keep denying a marked command and don't offer it" {
  for m in bypassPermissions dontAsk; do
    run_hook_mode "$m" "$MARK stash"
    assert_reason "in their own terminal"
    [[ "$output" != *primaryCheckout* ]]
  done
  for m in default auto acceptEdits; do
    run_hook_mode "$m" "$MARK stash"
    assert_asked
  done
}

@test "git ignores the marker" {
  echo x >"$PRIMARY/f" && git -C "$PRIMARY" add f
  cd "$PRIMARY"
  $MARK -c user.name=t -c user.email=t@t stash push -q
  [ "$(git stash list | wc -l | tr -d ' ')" = 1 ]
}

# --- restoring edits that are already on origin/<default>

# The primary is behind origin/main, with "a file" and dir/b edited to what origin/main has.
merged_edits() {
  mkdir -p "$PRIMARY/dir"
  echo old >"$PRIMARY/a file"
  echo old >"$PRIMARY/dir/b"
  git -C "$PRIMARY" add .
  git -C "$PRIMARY" -c user.name=t -c user.email=t@t commit -q -m files
  git -C "$PRIMARY" push -q origin main
  git clone -q "$ORIGIN" "$TMP/other"
  echo new >"$TMP/other/a file"
  echo new >"$TMP/other/dir/b"
  git -C "$TMP/other" -c user.name=t -c user.email=t@t commit -q -am edit
  git -C "$TMP/other" push -q origin main
  git -C "$PRIMARY" fetch -q
  echo new >"$PRIMARY/a file"
  echo new >"$PRIMARY/dir/b"
}

@test "restoring edits that match origin/main is silent, and the pull brings them back" {
  merged_edits
  for c in "'a file' dir/b" "-- dir/b" "-q --worktree dir/b 2>&1 | tail -1" "./dir/b 2>/dev/null"; do
    run_hook "git restore $c"
    assert_silent || { echo "for: $c: $output"; return 1; }
  done
  run_hook "git -C dir restore b"
  assert_silent
  git -C "$PRIMARY" restore .
  run_hook "git pull --ff-only origin main"
  assert_silent
  git -C "$PRIMARY" pull -q --ff-only origin main
  [ "$(cat "$PRIMARY/a file")" = new ]
}

@test "a pull blocked only by edits that match origin/main says to restore them" {
  merged_edits
  run_hook "git pull --ff-only origin main"
  assert_reason "already match"
  # The command in the message is allowed as written, from a subdirectory too.
  run_hook "git pull --ff-only origin main" "$PRIMARY/dir"
  hint=$(printf '%s' "$output" | jq -r '.hookSpecificOutput.permissionDecisionReason' | sed -n 's/.*so `\(git -C [^`]*\)` is allowed.*/\1/p')
  [ -n "$hint" ]
  run_hook "$hint" "$PRIMARY/dir"
  assert_silent
  bash -c "$hint"
  run_hook "git pull --ff-only origin main"
  assert_silent
  echo mine >"$PRIMARY/dir/b"
  run_hook "git pull --ff-only origin main"
  assert_denied
  [[ "$output" != *"already match"* ]]
}

@test "a pull blocked by a staged change doesn't suggest a restore" {
  merged_edits
  git -C "$PRIMARY" add dir/b
  run_hook "git pull --ff-only origin main"
  assert_denied
  [[ "$output" != *"already match"* ]]
}

@test "restore is denied if any file it would touch differs from origin/main" {
  merged_edits
  echo mine >"$PRIMARY/dir/b"
  for c in dir/b dir . "'a file' dir/b"; do
    run_hook "git restore $c"
    assert_denied || { echo "for: $c"; return 1; }
  done
  run_hook "git restore 'a file'"
  assert_silent
}

refuses_restore() { # refuses_restore <path>...: denied, whatever git diff makes of it
  local c
  for c in "$@"; do
    run_hook "git restore $c"
    assert_denied || { echo "allowed: $c"; return 1; }
  done
}

@test "restore is denied when the path changed type and hides untracked work" {
  merged_edits
  git -C "$TMP/other" rm -q "a file" dir/b
  git -C "$TMP/other" -c user.name=t -c user.email=t@t commit -q -m gone
  git -C "$TMP/other" push -q origin main
  git -C "$PRIMARY" fetch -q
  rm "$PRIMARY/a file" && mkdir "$PRIMARY/a file" && echo mine >"$PRIMARY/a file/notes"
  rm -r "$PRIMARY/dir" && echo mine >"$PRIMARY/dir"
  refuses_restore "'a file'" dir/b dir .
}

@test "restore is denied through a symlink" {
  merged_edits
  mv "$PRIMARY/dir" "$TMP/elsewhere" && ln -s "$TMP/elsewhere" "$PRIMARY/dir"
  mv "$PRIMARY/a file" "$TMP/target" && ln -s "$TMP/target" "$PRIMARY/a file"
  refuses_restore dir/b "'a file'"
}

@test "restore is denied when git diff can't see the edit" {
  merged_edits
  echo mine >"$PRIMARY/dir/b"
  git -C "$PRIMARY" config diff.algorithm bogus
  refuses_restore dir/b
  git -C "$PRIMARY" config --unset diff.algorithm
  git -C "$PRIMARY" update-index --assume-unchanged dir/b
  refuses_restore dir/b
  git -C "$PRIMARY" update-index --no-assume-unchanged dir/b
  git -C "$PRIMARY" config filter.s.clean 'grep -v SECRET'
  echo 'dir/b filter=s' >"$PRIMARY/.git/info/attributes"
  printf 'new\nSECRET mine\n' >"$PRIMARY/dir/b"
  refuses_restore dir/b
}

@test "restore is denied when an edited file's name looks like a flag or a redirect" {
  merged_edits
  for f in -q '>x' '2>x'; do echo mine >"$PRIMARY/$f"; done
  git -C "$PRIMARY" add -- -q '>x' '2>x'
  refuses_restore "-- -q dir/b" "dir/b '>x'" "dir/b '2>x'"
}

@test "restore is denied for a staged or intent-to-add file" {
  merged_edits
  git -C "$PRIMARY" add dir/b
  refuses_restore dir/b
  git -C "$PRIMARY" reset -q
  echo n >"$TMP/other/n" && git -C "$TMP/other" add n
  git -C "$TMP/other" -c user.name=t -c user.email=t@t commit -q -m n
  git -C "$TMP/other" push -q origin main
  git -C "$PRIMARY" fetch -q
  echo n >"$PRIMARY/n" && git -C "$PRIMARY" add -N n
  refuses_restore n
}

no_hint() {
  run_hook "git pull --ff-only origin main"
  assert_denied
  [[ "$output" != *"already match"* ]]
}

@test "no restore hint when following it wouldn't unblock the pull" {
  merged_edits
  git -C "$PRIMARY" -c user.name=t -c user.email=t@t commit -q --allow-empty -m local
  no_hint
  git -C "$PRIMARY" reset -q --soft HEAD~1
  echo n >"$TMP/other/n" && git -C "$TMP/other" add n
  git -C "$TMP/other" -c user.name=t -c user.email=t@t commit -q -m n
  git -C "$TMP/other" push -q origin main
  git -C "$PRIMARY" fetch -q
  echo n >"$PRIMARY/n"
  no_hint
  rm "$PRIMARY/n"
  run_hook "git pull --ff-only origin main"
  assert_reason "already match"
}

@test "diff.relative doesn't hide a file that differs" {
  merged_edits
  echo mine >"$PRIMARY/dir/b"
  git -C "$PRIMARY" config diff.relative true
  run_hook "git -C dir restore b"
  assert_denied
}

@test "restore is denied when the paths or the tree can't be read from the command" {
  merged_edits
  for c in 'git restore $F' 'git restore "$F" dir/b' 'git restore *' 'git restore {dir/b,x}' 'git restore ~/x' \
    "git restore ':!dir'" 'git restore dir/b missing' 'git restore' 'git restore > dir/b' \
    'git restore -s HEAD~1 dir/b' 'git restore -SW dir/b' 'git restore -p dir/b' \
    'git --work-tree=/tmp restore dir/b' 'git -c core.worktree=/tmp restore dir/b' 'GIT_WORK_TREE=/tmp git restore dir/b'; do
    run_hook "$c"
    assert_denied || { echo "for: $c: $output"; return 1; }
  done
}

@test "restore is denied off the default branch or once it has diverged" {
  merged_edits
  git -C "$PRIMARY" switch -q -c other
  run_hook "git restore dir/b"
  assert_denied
  git -C "$PRIMARY" switch -q main
  git -C "$PRIMARY" -c user.name=t -c user.email=t@t commit -q --allow-empty -m local
  run_hook "git restore dir/b"
  assert_denied
}
