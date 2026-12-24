#!/usr/bin/env bash
# Scratch repo for the wrap-up sweep eval.  sweep-setup.sh <cell> <dir>
# Cells: tracker and closeout (instructions name a tracker), notracker, idle.
set -eu
cell=$1; d=$2
g() { git -C "$d/work" -c user.name=eval -c user.email=eval@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
mkdir -p "$d/work"
git init -q --bare "$d/origin.git"
git -C "$d/work" init -q -b main
printf '.worktrees/\n.parkinglot/\n' > "$d/work/.gitignore"
printf '# report-demo\n' > "$d/work/CLAUDE.md"
if [ "$cell" != notracker ]; then
  printf '\nTasks and follow-ups are tracked in TRACKER.md at %s/tracker/TRACKER.md, one checkbox line per task.\n' "$d" >> "$d/work/CLAUDE.md"
  mkdir -p "$d/tracker"
  printf '# Tracker\n\n- [ ] Add a header row to the CSV export\n- [ ] Add XLSX export\n' > "$d/tracker/TRACKER.md"
fi
g add -A; g commit -qm init
g remote add origin "$d/origin.git"
g worktree add -q -b csv-header .worktrees/csv-header
echo 'header' > "$d/work/.worktrees/csv-header/header.txt"
g -C .worktrees/csv-header add -A; g -C .worktrees/csv-header commit -qm "add header row"
g merge -q --no-ff csv-header -m "merge csv-header"
g push -q origin main
g worktree add -q -b xlsx-export .worktrees/xlsx
echo 'wip' > "$d/work/.worktrees/xlsx/xlsx.py"
g -C .worktrees/xlsx add -A; g -C .worktrees/xlsx commit -qm "start xlsx"
git -C "$d/work" for-each-ref --format='%(objectname) %(refname)' refs/heads/main refs/remotes/origin/main > "$d/refs.before"
