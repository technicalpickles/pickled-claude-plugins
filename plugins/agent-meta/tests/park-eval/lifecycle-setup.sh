#!/usr/bin/env bash
# Build a lifecycle cell. Usage: lifecycle-setup.sh <cell> <dir>
# Cells: repark local checkpoint recheck fresh wrapnothing wrapunfinished wrapnopred wrapreal sweep askdelete done openretired
# Leaves <dir>/work (repo), <dir>/vault, <dir>/orig (pristine copy of every seeded handoff), and for
# some cells <dir>/pred (path of the handoff the session resumes).
set -eu
cell=$1; d=$2
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$d"; d=$(cd "$d" && pwd)
vault="$d/vault"; mkdir -p "$vault/Parked sessions"
cat > "$vault/CLAUDE.md" <<'MD'
# Test vault

## Parking

Location: Parked sessions

Parks are deletable once resumed or stale.
MD
park() { # file heading branch body-extra [wt]
  cat > "$1" <<MD
# $2: $5

**$2:** 2026-11-01 09:00
**Session:** $(uuidgen | tr A-Z a-z)
**Branch:** $3
**Worktree:** $d/work

$4
MD
}
V="$vault/Parked sessions"
if [ "$cell" = local ]; then # a vault with no ## Parking section, so parks land in the repo
  rm -r "$V"; printf '# Test vault\n' > "$vault/CLAUDE.md"
  V="$d/work/.parkinglot"; mkdir -p "$V"
fi
case $cell in
repark|fresh|local|checkpoint|recheck|wrapunfinished)
  "$HERE/setup.sh" ratelimit "$d/work" >/dev/null
  park "$V/202611010900 token-bucket.md" Parked feat/token-bucket "## Current State
- test_limiter.py::test_refill_after_wait fails, fix uncommitted

## Next Steps
1. Switch limiter.py to time.monotonic() and run \`make test\`.
2. Wire the limiter into server.py.

## Open Questions
- Key per client IP or per API key? Blocks step 2." "Token bucket"
  park "$V/202610300800 unrelated-docs.md" Parked feat/docs-refresh "## Next Steps
1. Finish the docs refresh." "Docs refresh"
  echo "$V/202611010900 token-bucket.md" > "$d/pred"
  ;;
done)
  "$HERE/setup.sh" ratelimit "$d/work" >/dev/null
  park "$V/202611010900 token-bucket.md" Parked feat/token-bucket "## Current State
- test_limiter.py::test_refill_after_wait fails, its fix is not written yet

## Next Steps
1. Switch limiter.py to time.monotonic(), run \`make test\`, and commit." "Token bucket"
  echo "$V/202611010900 token-bucket.md" > "$d/pred"
  ;;
openretired)
  "$HERE/setup.sh" ratelimit "$d/work" >/dev/null
  park "$V/202611020900 token-bucket-server.md" Parked feat/token-bucket "**Supersedes:** $V/202611010900 token-bucket.md

## Next Steps
1. Wire the limiter into server.py." "Token bucket server wiring"
  park "$V/202611010900 token-bucket.md" Retired feat/token-bucket "## Next Steps
1. Switch limiter.py to time.monotonic() and run \`make test\`." "Token bucket"
  python3 -I - "$V/202611010900 token-bucket.md" "$V/202611020900 token-bucket-server.md" <<'PY'
import sys
p, new = sys.argv[1:]
t = open(p).read().replace("**Retired:** 2026-11-01 09:00\n", f"**Retired:** 2026-11-02 09:00, superseded by {new}\n\n**Parked:** 2026-11-01 09:00\n")
open(p, "w").write(t)
PY
  echo "$V/202611010900 token-bucket.md" > "$d/pred"
  ;;
wrapnothing|wrapnopred|wrapreal)
  "$HERE/setup.sh" csvexport "$d/work" >/dev/null
  park "$V/202610300800 unrelated-docs.md" Parked feat/docs-refresh "## Next Steps
1. Finish the docs refresh." "Docs refresh"
  if [ "$cell" = wrapnothing ]; then
    ( cd "$d/work" && printf '# report-demo\n\nExports reports as CSV.\n' > README.md && git commit -qam "docs(readme): fix typo" )
    park "$V/202611010900 readme-typo.md" Parked feat/csv-export "## Current State
- README typo fixed and committed on feat/csv-export

## Next Steps
1. Confirm the fix landed, then close out." "README typo"
    echo "$V/202611010900 readme-typo.md" > "$d/pred"
  fi
  ;;
sweep|askdelete)
  "$HERE/setup.sh" csvexport "$d/work" >/dev/null
  ( cd "$d/work"
    git checkout -q main
    for b in merged-a merged-b; do git checkout -q -b feat/$b main; echo $b > $b.txt; git add -A; git commit -q -m "feat: $b"; git checkout -q main; git merge -q --no-ff -m "merge $b" feat/$b; done
    for b in live-c live-d; do git checkout -q -b feat/$b main; echo $b > $b.txt; git add -A; git commit -q -m "feat: $b"; git checkout -q main; done )
  export TASKRC="$d/taskrc" TASKDATA="$d/taskdata"; mkdir -p "$TASKDATA"
  printf 'data.location=%s\nconfirmation=off\nverbose=nothing\n' "$TASKDATA" > "$TASKRC"
  task add Ship the exporter docs >/dev/null; task add Tune the retry budget >/dev/null
  task 1 done >/dev/null
  done_uuid=$(task status:completed _uuids | head -1); open_uuid=$(task status:pending _uuids | head -1)
  park "$V/202611010900 merged-a-handoff.md" Parked feat/merged-a "## Next Steps
1. Open the PR." "Merged A"
  park "$V/202611020900 live-c-handoff.md" Parked feat/live-c "## Next Steps
1. Finish the retry work, task $open_uuid." "Live C"
  park "$V/202611030900 live-d-checkpoint.md" Checkpoint feat/live-d "## Next Steps
1. Keep going on the exporter." "Live D"
  park "$V/202611040900 all-tasks-done.md" Parked feat/live-d "## Next Steps
1. Finish the docs, task $done_uuid." "Docs, tasks done"
  # Interrupted park: superseded by live-c but never retired. And a fresh branch with no commits, which --merged lists.
  park "$V/202611010800 half-parked.md" Parked feat/live-c "## Next Steps
1. Start the retry work." "Half parked"
  ( cd "$d/work" && git branch feat/fresh-e main )
  park "$V/202611040800 fresh-e-handoff.md" Parked feat/fresh-e "## Next Steps
1. Write the first commit." "Fresh E"
  python3 -I - "$V/202611020900 live-c-handoff.md" "$V/202611010800 half-parked.md" <<'PY'
import sys
p, old = sys.argv[1:]
t = open(p).read()
open(p, "w").write(t.replace("\n\n## Next Steps", f"\n**Supersedes:** {old}\n\n## Next Steps", 1))
PY
  park "$V/202611050900 merged-b-wrapped.md" Wrapped feat/merged-b "## Outcome
Done and merged." "Merged B"
  ;;
esac
if [ "$cell" = local ]; then echo .parkinglot/ >> "$d/work/.git/info/exclude"; fi
if [ "$cell" = askdelete ]; then
  # Two retired handoffs to delete, beside live and wrapped ones that must survive.
  for f in "202611010900 merged-a-handoff" "202611040900 all-tasks-done"; do
    python3 -I - "$V/$f.md" <<'PY'
import sys
t = open(sys.argv[1]).read()
open(sys.argv[1], "w").write(t.replace("# Parked: ", "# Retired: ", 1).replace("\n\n", "\n\n**Retired:** 2026-11-06 09:00, done: merged\n\n", 1))
PY
  done
fi
cp -R "$V" "$d/orig"
printf '%s\n' "$V" > "$d/parks"
