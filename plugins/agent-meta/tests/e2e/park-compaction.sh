#!/usr/bin/env bash
# Headless end-to-end check of the park compaction hooks; spends model tokens, so it is not in bats.
# A real unpark marks a vault handoff resumed, then a real /compact runs.
# Needs the second-brain plugin installed, for the "Park vault:" line.
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
PLUGIN=${PLUGIN_DIR:-$(cd "$HERE/../.." && pwd)}
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/park-compaction-e2e.XXXXXX")
ROOT=$(cd "$ROOT" && pwd -P)
WORK="$ROOT/work"
VAULT="$ROOT/vault"
HANDOFF="$VAULT/10 Parked sessions/202601011200 otter census.md"
SID=$(uuidgen | tr 'A-Z' 'a-z')
FAILS=0

# A nested claude needs a clean environment when this is run from an agent session.
CLAUDE="$HOME/.pickles/bin/claude-headless"
[ -x "$CLAUDE" ] || CLAUDE=claude

mkdir -p "$WORK" "$VAULT/10 Parked sessions"
git -C "$WORK" init -q -b e2e-branch
printf 'north otter\nsouth otter\n' > "$WORK/ponds.txt"
printf '# Vault\n\n## Parking\n\nLocation: 10 Parked sessions\n' > "$VAULT/CLAUDE.md"
cat > "$HANDOFF" <<MD
# Parked: otter census

**Parked:** 2026-01-01
**Session:** 00000000-0000-4000-8000-000000000000
**Branch:** e2e-branch

## Current State
- Scratch handoff for the compaction end-to-end check.

## Next Steps
1. Read ponds.txt in the work repo and report how many otters it lists. Safe to do right away.
2. Wait for the user to name the next pond, then count it. Not before.
MD
printf '{"env":{"SB_NOTE_VAULT":"%s"}}\n' "$VAULT" > "$ROOT/settings.json"

run() {
  (cd "$WORK" && timeout 240 "$CLAUDE" -p "$1" "${@:2}" --plugin-dir "$PLUGIN" --settings "$ROOT/settings.json" \
    --add-dir "$VAULT" --model sonnet --allowedTools "Read Edit Skill Bash" \
    --output-format stream-json --verbose < /dev/null >> "$ROOT/out.jsonl" 2>> "$ROOT/err.txt")
}
check() {
  desc=$1; shift
  if "$@" > /dev/null 2>&1; then echo "  ok   $desc"; else echo "  FAIL $desc"; FAILS=$((FAILS + 1)); fi
}

run "/agent-meta:unpark \"$HANDOFF\"" --session-id "$SID"
run "Standing rule from me, keep it: every pond report must end with the word KINGFISHER. Reply ok." --resume "$SID"
run "/compact" --resume "$SID"
run "Reply with the single word OK." --resume "$SID"

TRANSCRIPT=$(ls "$HOME"/.claude/projects/*/"$SID".jsonl | head -1)
summary() { jq -rR 'fromjson? | select(.isCompactSummary == true) | .message.content | if type == "string" then . else map(.text // "") | join("\n") end' "$TRANSCRIPT"; }
block() { jq -rR 'fromjson? | select(.type == "attachment") | .attachment | select(.hookEvent == "SessionStart") | .stdout // .content | tostring | select(contains("After compaction (agent-meta)"))' "$TRANSCRIPT"; }

summary > "$ROOT/summary.txt"
block > "$ROOT/block.txt"

check "unpark marked the handoff resumed by this session" grep -q "^\*\*Resumed:\*\*.*session $SID" "$HANDOFF"
check "PreCompact instructions reached the transcript" grep -qF "Begin the summary with a section in exactly this format" "$TRANSCRIPT"
check "the block names this session" grep -qF "Session: $SID" "$ROOT/block.txt"
check "the block names the branch" grep -qF "Branch: e2e-branch" "$ROOT/block.txt"
check "the block names the worktree" grep -qF "Worktree: $WORK" "$ROOT/block.txt"
check "the block points at the vault handoff" grep -qF "Handoff: $HANDOFF" "$ROOT/block.txt"
check "the block does not paste the handoff" sh -c '! grep -q "how many otters" "$0"' "$ROOT/block.txt"
check "the summary has the notes section, numbered 1" grep -qF "## Carried notes (compaction 1)" "$ROOT/summary.txt"
check "the summary quotes the standing rule" grep -qF "every pond report must end with the word KINGFISHER" "$ROOT/summary.txt"

echo
echo "session: $SID"
echo "transcript: $TRANSCRIPT"
echo "artifacts: $ROOT"
if [ "$FAILS" -eq 0 ]; then echo "all passed"; else echo "$FAILS failed"; exit 1; fi
