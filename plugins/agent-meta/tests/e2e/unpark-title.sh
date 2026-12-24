#!/usr/bin/env bash
# Headless end-to-end check of the unpark-title hook; spends model tokens, so it is not in bats.
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
PLUGIN=${PLUGIN_DIR:-$(cd "$HERE/../.." && pwd)}
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/unpark-title-e2e.XXXXXX")
WORK="$ROOT/work"
FAILS=0

mkdir -p "$WORK"
(cd "$WORK" && git init -q .)

write_handoff() {
  cat > "$WORK/$1" <<MD
# Parked: $2

**Parked:** 2026-01-01
**Branch:** main

## Current State
Scratch handoff for the unpark-title end-to-end check.
MD
}
write_handoff "202601011200 first topic.md" "first topic"
write_handoff "202601011300 second topic.md" "second topic"

check() {
  desc=$1; shift
  if "$@" >/dev/null 2>&1; then echo "  ok   $desc"; else echo "  FAIL $desc"; FAILS=$((FAILS + 1)); fi
}

run_case() {
  name=$1; prompt=$2; resume=${3:-}
  mkdir -p "$ROOT/$name"
  set -- -p "$prompt" --plugin-dir "$PLUGIN" --model haiku --max-turns 1 \
    --allowedTools "Read" --output-format stream-json --verbose
  [ -n "$resume" ] && set -- "$@" --resume "$resume"
  (cd "$WORK" && timeout 180 claude "$@" < /dev/null > "$ROOT/$name/out.jsonl" 2> "$ROOT/$name/err.txt")
  SID=$(python3 -c 'import json,sys
for l in open(sys.argv[1]):
    d=json.loads(l)
    if d.get("session_id"): print(d["session_id"]); break' "$ROOT/$name/out.jsonl")
  TRANSCRIPT=$(ls "$HOME"/.claude/projects/*/"$SID".jsonl 2>/dev/null | head -1)
  echo "$name (session $SID)"
  check "transcript found" test -n "$TRANSCRIPT" -a -f "$TRANSCRIPT"
}

# Distinct titles only: the engine re-appends the title record on resume and exit.
titles() { grep '"type":"custom-title"' "$TRANSCRIPT" | python3 -c 'import json,sys
print("\n".join(sorted({json.loads(l)["customTitle"] for l in sys.stdin})))'; }
title_is() { [ "$(titles)" = "$1" ]; }
no_title() { [ -z "$(titles)" ]; }

run_case title "unpark \"$WORK/202601011200 first topic.md\""
check "the session is titled from the handoff heading" title_is "first topic"
FIRST_SID=$SID

run_case ordinary "Reply with the single word OK."
check "an ordinary first prompt gets no title from the hook" no_title

run_case second "unpark \"$WORK/202601011300 second topic.md\"" "$FIRST_SID"
check "a second unpark in a titled session keeps the first title" title_is "first topic"

run_case later "Reply with the single word OK." "$FIRST_SID"
check "an ordinary follow-up message keeps the title" title_is "first topic"

echo
echo "artifacts: $ROOT"
if [ "$FAILS" -eq 0 ]; then echo "all passed"; else echo "$FAILS failed"; exit 1; fi
