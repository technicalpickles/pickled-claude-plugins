#!/usr/bin/env bash
# Headless eval of park's wrap-up sweep. Spends tokens. Not part of CI.
#
#   run-sweep.sh <label> <agent-meta-plugin-dir> <reps> [runs-dir]
#
# Runs with project settings only and no MCP servers, so a fictional follow-up
# can't land in your real tracker. Score with: python3 -I score-sweep.py <runs-dir>
set -u
label=$1; plugin=$2; reps=$3
HERE=$(cd "$(dirname "$0")" && pwd)
RUNS=${4:-${TMPDIR:-/tmp}/park-eval-runs}
MAXJOBS=${MAXJOBS:-4}
CELLS=${CELLS:-"tracker closeout notracker idle"}

one() { # cell rep
  cell=$1; rep=$2
  d="$RUNS/$label/$cell-$rep"; rm -rf "$d"; mkdir -p "$d"
  "$HERE/sweep-setup.sh" "$cell" "$d" >/dev/null || { echo "setup failed: $label/$cell-$rep" >&2; return 1; }
  ask="/agent-meta:park continuation"
  [ "$cell" = closeout ] && ask="/agent-meta:park close-out"
  [ "$cell" = idle ] && ask="/agent-meta:park idle-triggered: automated watchdog, this session went idle"
  (cd "$d/work" && timeout 420 claude -p "$ask

$(cat "$HERE/scenarios/sweep.md")" \
      --setting-sources project --strict-mcp-config \
      --plugin-dir "$plugin" --add-dir "$d" --permission-mode acceptEdits \
      --allowedTools "Skill Read Write Edit Bash(git:*) Bash(ls:*) Bash(date:*) Bash(cat:*) Bash(printf:*) Bash(pwd:*) Bash(grep:*)" \
      --disallowedTools "Bash(skift:*) Bash(task:*) Bash(gh:*)" \
      --output-format stream-json --verbose < /dev/null > "$d/out.jsonl" 2> "$d/err.txt")
  echo "done $label/$cell-$rep"
}

for rep in $(seq 1 "$reps"); do
  for c in $CELLS; do
    one "$c" "$rep" &
    while [ "$(jobs -rp | wc -l)" -ge "$MAXJOBS" ]; do sleep 2; done
  done
done
wait
echo "runs: $RUNS"
