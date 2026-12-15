#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/lib.sh"

PROBE="$SCRIPTS_DIR/probe.sh"

test_missing_file() {
  local dir="$1"
  STARSHIP_CONFIG="$dir/nope.toml" output=$(bash "$PROBE")
  assert_eq "missing: exists=false" "false" "$(get_kv "$output" exists)"
  assert_eq "missing: edit_mode=patch-only" "patch-only" "$(get_kv "$output" edit_mode)"
}

test_outside_git() {
  local dir="$1"
  printf '# minimal\n' > "$dir/starship.toml"
  STARSHIP_CONFIG="$dir/starship.toml" output=$(bash "$PROBE")
  assert_eq "outside git: exists=true" "true" "$(get_kv "$output" exists)"
  assert_eq "outside git: in_worktree=false" "false" "$(get_kv "$output" in_worktree)"
  assert_eq "outside git: edit_mode=patch-only" "patch-only" "$(get_kv "$output" edit_mode)"
}

test_in_git_untracked() {
  local dir="$1"
  ( cd "$dir" && git init -q -b main && git config user.email t@t && git config user.name t )
  printf '# minimal\n' > "$dir/starship.toml"
  STARSHIP_CONFIG="$dir/starship.toml" output=$(bash "$PROBE")
  assert_eq "untracked: in_worktree=true" "true" "$(get_kv "$output" in_worktree)"
  assert_eq "untracked: tracked=false" "false" "$(get_kv "$output" tracked)"
  assert_eq "untracked: edit_mode=patch-only" "patch-only" "$(get_kv "$output" edit_mode)"
}

test_in_git_tracked_clean() {
  local dir="$1"
  ( cd "$dir" && git init -q -b main && git config user.email t@t && git config user.name t )
  printf '# minimal\n' > "$dir/starship.toml"
  ( cd "$dir" && git add starship.toml && git commit -q -m init )
  STARSHIP_CONFIG="$dir/starship.toml" output=$(bash "$PROBE")
  assert_eq "clean: tracked=true" "true" "$(get_kv "$output" tracked)"
  assert_eq "clean: dirty=false" "false" "$(get_kv "$output" dirty)"
  assert_eq "clean: edit_mode=broader-allowed" "broader-allowed" "$(get_kv "$output" edit_mode)"
}

test_in_git_tracked_dirty() {
  local dir="$1"
  ( cd "$dir" && git init -q -b main && git config user.email t@t && git config user.name t )
  printf '# minimal\n' > "$dir/starship.toml"
  ( cd "$dir" && git add starship.toml && git commit -q -m init )
  printf '# changed\n' >> "$dir/starship.toml"
  STARSHIP_CONFIG="$dir/starship.toml" output=$(bash "$PROBE")
  assert_eq "dirty: tracked=true" "true" "$(get_kv "$output" tracked)"
  assert_eq "dirty: dirty=true" "true" "$(get_kv "$output" dirty)"
  assert_eq "dirty: edit_mode=patch-only" "patch-only" "$(get_kv "$output" edit_mode)"
}

test_symlink_resolved_into_repo() {
  local dir="$1"
  mkdir "$dir/repo" "$dir/elsewhere"
  ( cd "$dir/repo" && git init -q -b main && git config user.email t@t && git config user.name t )
  printf '# minimal\n' > "$dir/repo/starship.toml"
  ( cd "$dir/repo" && git add starship.toml && git commit -q -m init )
  ln -s "$dir/repo/starship.toml" "$dir/elsewhere/starship.toml"
  STARSHIP_CONFIG="$dir/elsewhere/starship.toml" output=$(bash "$PROBE")
  assert_eq "symlink: in_worktree=true" "true" "$(get_kv "$output" in_worktree)"
  assert_eq "symlink: edit_mode=broader-allowed" "broader-allowed" "$(get_kv "$output" edit_mode)"
  assert_contains "symlink: real_path resolves into repo" "/repo/starship.toml" "$(get_kv "$output" real_path)"
}

run_in_tmpdir test_missing_file
run_in_tmpdir test_outside_git
run_in_tmpdir test_in_git_untracked
run_in_tmpdir test_in_git_tracked_clean
run_in_tmpdir test_in_git_tracked_dirty
run_in_tmpdir test_symlink_resolved_into_repo

finish_tests
