#!/usr/bin/env bash
# Run one headless claude session against plugin source in this checkout and keep the evidence.
#   headless.sh [--work DIR] [--model M] [--max-turns N] [--timeout SECS] <plugin[,plugin...]> <prompt> [claude args...]
#     --work DIR   run in this existing directory (default: a fresh empty git repo under $TMPDIR, outside this checkout so
#                  its hk.pkl, CLAUDE.md and settings don't leak in). Use it to pre-populate repo state
#                  or to --resume a session, which only finds sessions started from the same directory.
#     defaults: haiku, 3 turns, 240s
# Prints RUN, WORK, SESSION and TRANSCRIPT. Needs the sandbox off (hooks write plugin data, transcripts land in ~/.claude).
# Hooks that check the SDK entrypoint return early under -p. Drive those with tmux.sh.
set -u

ROOT=$(git rev-parse --show-toplevel)
WORK=""; MODEL=haiku; TURNS=3; TIMEOUT=240
while [ $# -gt 0 ]; do
  case "$1" in
    --work) WORK=$2; shift 2 ;;
    --model) MODEL=$2; shift 2 ;;
    --max-turns) TURNS=$2; shift 2 ;;
    --timeout) TIMEOUT=$2; shift 2 ;;
    *) break ;;
  esac
done
[ $# -ge 2 ] || { sed -n 2,6p "$0" >&2; exit 2; }
PLUGINS=$1; PROMPT=$2; shift 2

RUN="$ROOT/.scratch/verify/${PLUGINS%%,*}-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$RUN"
if [ -z "$WORK" ]; then
  WORK=$(mktemp -d "${TMPDIR:-/tmp}/verify-work.XXXXXX"); (cd "$WORK" && git init -q .)
fi

set -- "$@" --output-format stream-json --verbose
old_ifs=$IFS; IFS=,
for p in $PLUGINS; do set -- "$@" --plugin-dir "$ROOT/plugins/$p"; done
IFS=$old_ifs

(cd "$WORK" && timeout "$TIMEOUT" claude -p "$PROMPT" --model "$MODEL" --max-turns "$TURNS" "$@" \
  < /dev/null > "$RUN/out.jsonl" 2> "$RUN/err.txt")
echo "claude exit: $?" > "$RUN/exit.txt"

SESSION=$(python3 -I -c 'import json,sys
for l in open(sys.argv[1]):
    d=json.loads(l)
    if d.get("session_id"): print(d["session_id"]); break' "$RUN/out.jsonl")
TRANSCRIPT=$(ls "$HOME"/.claude/projects/*/"$SESSION".jsonl 2>/dev/null | head -1)
[ -n "$TRANSCRIPT" ] && cp "$TRANSCRIPT" "$RUN/transcript.jsonl"

echo "RUN=$RUN"
echo "WORK=$WORK"
echo "SESSION=$SESSION"
echo "TRANSCRIPT=$TRANSCRIPT"
