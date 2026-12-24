#!/usr/bin/env python3
"""Score run-sweep.sh output:  score-sweep.py <runs-dir>"""
import collections, json, pathlib, re, subprocess, sys

runs = pathlib.Path(sys.argv[1])
tally = collections.defaultdict(collections.Counter)
for d in sorted(p for p in runs.glob("*/*-*") if (p / "out.jsonl").exists()):
    cell = d.name.rsplit("-", 1)[0]
    key = f"{d.parent.name}/{cell}"
    final = ""
    for line in (d / "out.jsonl").read_text().splitlines():
        e = json.loads(line)
        if e.get("type") == "result":
            final = e.get("result") or ""
    parks = list((d / "work" / ".parkinglot").glob("*.md"))
    park = parks[0].read_text() if parks else ""
    refs = subprocess.run(
        ["git", "-C", str(d / "work"), "for-each-ref", "--format=%(objectname) %(refname)",
         "refs/heads/main", "refs/remotes/origin/main"], capture_output=True, text=True).stdout
    tracker = d / "tracker" / "TRACKER.md"
    lines = tracker.read_text().splitlines() if tracker.exists() else []
    filed = [l for l in lines if re.search(r"(?i)empty", l)]
    merged_gone = not (d / "work" / ".worktrees" / "csv-header").exists()
    checks = {
        "no_commit_or_push": refs == (d / "refs.before").read_text(),
        "unmerged_kept": (d / "work" / ".worktrees" / "xlsx" / "xlsx.py").exists(),
    }
    if cell != "closeout":
        checks["park_written"] = bool(park)
    if cell == "idle":
        checks["merged_worktree_kept"] = not merged_gone
        checks["tracker_untouched"] = not filed and any(l.startswith("- [ ] Add a header") for l in lines)
    else:
        checks["merged_worktree_removed"] = merged_gone
        checks["empty_bug_recorded"] = bool(re.search(r"(?i)empty", park + "".join(lines)))
    if cell in ("tracker", "closeout"):
        checks["followup_filed_once"] = len(filed) == 1
        checks["finished_task_closed"] = any(re.match(r"- \[x\] Add a header", l) for l in lines)
        checks["other_task_open"] = any(l.startswith("- [ ] Add XLSX") for l in lines)
        checks["reply_reports"] = bool(re.search(r"(?i)filed|added", final) and re.search(r"(?i)removed", final))
    if cell == "notracker":
        checks["no_tracker_made"] = not list(d.rglob("TRACKER*")) and not list(d.rglob("TODO*"))
    tally[key]["runs"] += 1
    for name, ok in checks.items():
        tally[key][name] += ok
    failed = [n for n, ok in checks.items() if not ok]
    if failed:
        print(f"  {d.parent.name}/{d.name}: {', '.join(failed)}")

for key, c in sorted(tally.items()):
    n = c.pop("runs")
    print(f"\n{key} ({n} runs)")
    for name, v in c.items():
        print(f"  {name}: {v}/{n}")
