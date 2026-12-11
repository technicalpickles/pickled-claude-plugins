#!/usr/bin/env bash
# Titles a session that opens with "unpark <path>" from the handoff's heading topic.
# hookSpecificOutput.sessionTitle is missing from the public hooks docs; verified on Claude Code 2.1.345.

set -u

input=$(cat)
prompt=$(printf '%s' "$input" | jq -r '.prompt // empty' | head -n 1)
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')
transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty')

path=$(printf '%s' "$prompt" | sed -nE 's#^/?(agent-meta:)?unpark[[:space:]]+(.+)$#\2#p')
[ -n "$path" ] || exit 0

path=${path%"${path##*[![:space:]]}"}
case "$path" in
  \"*\") path=${path#\"}; path=${path%\"} ;;
  \'*\') path=${path#\'}; path=${path%\'} ;;
esac
case "$path" in
  "~"/*) path="$HOME/${path#"~/"}" ;;
  /*) ;;
  *) path="$cwd/$path" ;;
esac
[ -f "$path" ] || exit 0

# Any existing title, from /rename or an earlier unpark, wins.
if [ -n "$transcript" ] && grep -qs '"type":"custom-title"' "$transcript"; then
  exit 0
fi

topic=$(grep -m 1 '^# ' "$path" | sed -nE 's/^# (Parked|Checkpoint): +(.+)$/\2/p')
[ -n "$topic" ] || exit 0

jq -n --arg title "${topic:0:60}" \
  '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", sessionTitle: $title}}'
