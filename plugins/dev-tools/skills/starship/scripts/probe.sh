#!/usr/bin/env bash
# probe.sh — locate the effective Starship config and report git state.
# Outputs key=value lines on stdout. See SKILL.md for the contract.

set -euo pipefail

resolve_real_path() {
  local p="$1"
  if command -v readlink >/dev/null 2>&1 && readlink -f / >/dev/null 2>&1; then
    readlink -f "$p" 2>/dev/null || printf '%s' "$p"
    return
  fi
  if command -v realpath >/dev/null 2>&1; then
    realpath "$p" 2>/dev/null || printf '%s' "$p"
    return
  fi
  # Fallback: cd + pwd -P. Only works if the file's parent dir exists.
  local dir base
  dir=$(dirname "$p")
  base=$(basename "$p")
  if [ -d "$dir" ]; then
    printf '%s/%s' "$(cd "$dir" && pwd -P)" "$base"
  else
    printf '%s' "$p"
  fi
}

config_path="${STARSHIP_CONFIG:-$HOME/.config/starship.toml}"
printf 'config_path=%s\n' "$config_path"

if [ ! -e "$config_path" ]; then
  printf 'exists=false\n'
  printf 'edit_mode=patch-only\n'
  exit 0
fi

real_path=$(resolve_real_path "$config_path")
printf 'real_path=%s\n' "$real_path"
printf 'exists=true\n'

real_dir=$(dirname "$real_path")
in_worktree=false
if git -C "$real_dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  in_worktree=true
fi
printf 'in_worktree=%s\n' "$in_worktree"

if [ "$in_worktree" != "true" ]; then
  printf 'edit_mode=patch-only\n'
  exit 0
fi

repo_root=$(git -C "$real_dir" rev-parse --show-toplevel)
printf 'repo_root=%s\n' "$repo_root"

branch=$(git -C "$real_dir" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
printf 'branch=%s\n' "$branch"

tracked=false
if git -C "$real_dir" ls-files --error-unmatch -- "$real_path" >/dev/null 2>&1; then
  tracked=true
fi
printf 'tracked=%s\n' "$tracked"

dirty=false
if [ "$tracked" = "true" ]; then
  porcelain=$(git -C "$real_dir" status --porcelain -- "$real_path")
  if [ -n "$porcelain" ]; then
    dirty=true
  fi
fi
printf 'dirty=%s\n' "$dirty"

edit_mode=patch-only
if [ "$tracked" = "true" ] && [ "$dirty" = "false" ]; then
  edit_mode=broader-allowed
fi
printf 'edit_mode=%s\n' "$edit_mode"
