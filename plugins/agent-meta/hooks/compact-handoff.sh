#!/usr/bin/env bash
# SessionStart (compact): points the session back at what a summary tends to drop.
# The handoff is found by searching the park folders for this session's ID.

set -u

input=$(cat)
field() { printf '%s' "$input" | jq -r ".$1 // empty"; }

[ "$(field source)" = "compact" ] || exit 0
# A subagent's compaction: the handoff belongs to the main session.
[ -z "$(field agent_id)" ] || exit 0
session=$(field session_id)
[ -n "$session" ] || exit 0
cwd=$(field cwd)
transcript=$(field transcript_path)

branch=""
toplevel=""
main=""
if [ -n "$cwd" ]; then
  toplevel=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)
  if [ -n "$toplevel" ]; then
    branch=$(git -C "$cwd" branch --show-current 2>/dev/null)
    # The first entry is the main checkout, also when cwd is a linked worktree.
    main=$(git -C "$cwd" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
  fi
fi

# second-brain ends a park or unpark skill prompt with "Park vault: <path>".
park_folder() {
  local vault location
  [ -f "$transcript" ] || return 0
  vault=$(grep -F 'Park vault: ' "$transcript" | jq -rR '
    fromjson?
    | select(.type == "user" and .isMeta == true and .isSidechain != true)
    | .message.content
    | if type == "array" then .[] | select(.type == "text") | .text else . end
    | capture("\nPark vault: (?<vault>[^\n]+?)\\s*$") | .vault
  ' | tail -n 1)
  [ -n "$vault" ] && [ -f "$vault/CLAUDE.md" ] || return 0
  location=$(awk '
    /^## / { parking = /^## Parking[[:space:]]*$/; next }
    parking && /^Location:/ { sub(/^Location:[[:space:]]*/, ""); sub(/[[:space:]]+$/, ""); print; exit }
  ' "$vault/CLAUDE.md")
  [ -n "$location" ] && printf '%s\n' "$vault/$location"
}

handoff=""
newest=""
# Filenames start YYYYMMDDHHMM, so the basename that sorts last is the newest.
search() {
  local file name
  [ -d "$1" ] || return 0
  while IFS= read -r file; do
    # Retired and Wrapped records are not live.
    grep -m 1 '^# ' "$file" | grep -qE '^# (Parked|Checkpoint):' || continue
    name=${file##*/}
    if [[ "$name" > "$newest" ]]; then
      newest=$name
      handoff=$file
    fi
  done < <(grep -lE "^\*\*(Session:\*\* |Resumed:\*\* .*, session )${session}[[:space:]]*$" "$1"/*.md 2>/dev/null)
}

search "$(park_folder)"
if [ -n "$toplevel" ]; then
  search "$toplevel/.parkinglot"
  [ "$main" = "$toplevel" ] || search "$main/.parkinglot"
elif [ -n "$cwd" ]; then
  search "$cwd/.parkinglot"
fi

echo "After compaction (agent-meta):"
echo "Session: $session"
[ -z "$branch" ] || echo "Branch: $branch"
[ -z "$toplevel" ] || echo "Worktree: $toplevel"
[ -z "$handoff" ] || echo "Handoff: $handoff (read it for detail this summary dropped)"
