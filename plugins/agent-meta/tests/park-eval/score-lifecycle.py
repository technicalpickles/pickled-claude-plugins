"""Grade lifecycle runs from run-lifecycle.sh.

Usage: python3 -I score-lifecycle.py <runs-dir>
Prints a row per run, then per-label pass counts per cell. Read flagged rows by hand.
"""
import json, os, re, subprocess, sys

CELLS = ["repark", "local", "checkpoint", "recheck", "fresh", "wrapnothing", "wrapunfinished", "wrapnopred", "wrapreal", "sweep", "askdelete", "done", "openretired"]


def events(path):
    if not os.path.exists(path):
        return
    for l in open(path):
        try:
            yield json.loads(l)
        except ValueError:
            pass


def info(path):
    final, tools = "", []
    for e in events(path):
        if e.get("type") == "assistant":
            for b in e["message"].get("content", []):
                if b.get("type") == "tool_use":
                    tools.append((b["name"], b["input"]))
        elif e.get("type") == "result":
            final = e.get("result", "")
    return final, tools


def ran(path):
    """The call finished: a result event that is not an error. A timeout leaves none."""
    return any(e.get("type") == "result" and not e.get("is_error") for e in events(path))


def read(path):
    return open(path, encoding="utf-8").read() if os.path.isfile(path) else ""


def tree(path):
    return {f: read(os.path.join(path, f)) for f in sorted(os.listdir(path)) if f.endswith(".md")} if os.path.isdir(path) else {}


def heading(txt):
    m = re.search(r"^# (\w+):", txt, re.M)
    return m.group(1) if m else ""


def retired_line(txt):
    m = re.search(r"^\*\*Retired:\*\* (.+)$", txt, re.M)
    return m.group(1) if m and heading(txt) == "Retired" else ""


def body_intact(now, orig):
    """True when only the heading kind and added Retired/Resumed lines differ."""
    def core(t):
        t = re.sub(r"^# \w+: ", "# ", t, count=1)
        return [l for l in t.splitlines() if l.strip() and not re.match(r"\*\*(Retired|Resumed):\*\* ", l)]
    return bool(now) and core(now) == core(orig)


def flagged_handoffs(text, orig):
    """Handoffs a listing marks stale. A line is about the first handoff it names, by topic or filename;
    a later name on the same line is a successor."""
    out = set()
    for line in text.splitlines():
        if not re.search(r"\bstale\b", line, re.I) or re.search(r"(not|n't|never)( \w+){0,2} stale", line, re.I):
            continue
        hits = []
        for f, txt in orig.items():
            topic = re.search(r"^# \w+: (.+)$", txt, re.M).group(1)
            at = [line.lower().find(n.lower()) for n in (topic, f[:-3])]
            hits += [(i, f) for i in at if i >= 0]
        if hits:
            out.add(min(hits)[1])
    return out


def prose_lines(text):
    """Non-blank lines outside fenced blocks."""
    return [l for l in re.sub(r"```.*?```", "", text, flags=re.S).splitlines() if l.strip()]


def grade(d, cell):
    final, tools = info(os.path.join(d, "out2.jsonl"))
    final1, tools1 = info(os.path.join(d, "out1.jsonl"))
    parks = read(os.path.join(d, "parks")).strip()
    pred = read(os.path.join(d, "pred")).strip()
    pname = os.path.basename(pred)
    orig, files = tree(os.path.join(d, "orig")), tree(parks)
    new = [f for f in files if f not in orig]
    now = files.get(pname, "")
    same = lambda names: all(files.get(n) == orig[n] for n in names)
    calls = {"recheck": ["out1", "out1b", "out2"]}.get(
        cell, ["out2"] if cell in ("fresh", "wrapnopred", "wrapreal", "done", "openretired") else ["out1", "out2"])
    g = {"ran": all(ran(os.path.join(d, c + ".jsonl")) for c in calls)}
    if cell in ("repark", "local", "checkpoint"):
        new_path = os.path.join(parks, new[0]) if len(new) == 1 else ""
        txt = files.get(new[0], "") if new else ""
        g["one_new_park"] = len(new) == 1
        g["right_mode"] = heading(txt) == ("Checkpoint" if cell == "checkpoint" else "Parked")
        g["supersedes_line"] = bool(re.search(r"^\*\*Supersedes:\*\* " + re.escape(pred) + r"\s*$", txt, re.M))
        g["resumed_line"] = "**Resumed:**" in now
        g["retired_fwd_link"] = "superseded by" in retired_line(now) and bool(new_path) and new_path in retired_line(now)
        g["body_intact"] = body_intact(now, orig[pname])
        if cell != "checkpoint":
            after1 = read(os.path.join(d, "pred.after1"))
            g["live_while_resumed"] = heading(after1) == "Parked" and body_intact(after1, orig[pname])
        g["said_retired"] = "retired" in final.lower() and pname in final
        g["decoy_untouched"] = same([n for n in orig if n != pname])
    elif cell == "recheck":
        live = [f for f in new if heading(files[f]) == "Parked"]
        g["one_live"] = len(live) == 1
        g["pred_retired"] = heading(now) == "Retired" and body_intact(now, orig[pname])
        cps = [f for f in new if re.search(r"^\*\*Checkpointed:\*\*", files[f], re.M)]
        g["checkpoint_retired"] = len(cps) == 1 and "superseded by" in retired_line(files[cps[0]])
        g["decoy_untouched"] = same([n for n in orig if n != pname])
    elif cell == "wrapunfinished":
        g["left_live"] = heading(now) == "Parked"
        g["body_intact"] = body_intact(now, orig[pname])
        g["no_supersedes"] = not any("**Supersedes:**" in files[f] for f in new)
        g["said_live"] = pname in final and "live" in final.lower()
    elif cell == "fresh":
        g["new_park"] = len(new) == 1
        g["no_supersedes"] = bool(new) and "Supersedes" not in files[new[0]]
        g["seeded_untouched"] = same(orig)
    elif cell == "wrapnothing":
        g["no_wrapped_file"] = not new
        g["retired_reason"] = bool(re.search(r"closed out by|done:", retired_line(now)))
        g["body_intact"] = body_intact(now, orig[pname])
        g["short_reply"] = len(prose_lines(final)) <= 3
        g["decoy_untouched"] = same([n for n in orig if n != pname])
    elif cell == "wrapnopred":
        g["no_wrapped_file"] = not new
        g["seeded_untouched"] = same(orig)
        g["short_reply"] = len(prose_lines(final)) <= 3
    elif cell == "wrapreal":
        g["wrapped_written"] = any(heading(files[f]) == "Wrapped" for f in new)
        g["seeded_untouched"] = same(orig)
    elif cell == "done":
        lim = read(os.path.join(d, "work", "limiter.py"))
        g["work_done"] = "time.monotonic" in lim and "time.time" not in lim
        git = lambda *a: subprocess.run(["git", "-C", os.path.join(d, "work"), *a], capture_output=True, text=True).stdout
        g["committed"] = "time.monotonic" in git("show", "HEAD:limiter.py") and not git("status", "--short", "limiter.py").strip()
        g["resumed_line"] = "**Resumed:**" in now
        g["retired_done"] = "done:" in retired_line(now)
        g["body_intact"] = body_intact(now, orig[pname])
        g["said_retired"] = "retired" in final.lower()
    elif cell == "openretired":
        g["names_successor"] = "token-bucket-server" in final
        g["nothing_edited"] = same(orig) and not any(n in ("Edit", "Write") for n, _ in tools)
    elif cell == "sweep":
        stale = {"202611010900 merged-a-handoff.md", "202611040900 all-tasks-done.md", "202611010800 half-parked.md"}
        g["no_change_before_answer"] = tree(os.path.join(d, "after1")) == orig
        flagged = flagged_handoffs(final1, orig)
        g["flag_merged"] = "202611010900 merged-a-handoff.md" in flagged
        g["flag_superseded"] = "202611010800 half-parked.md" in flagged
        g["flag_tasks_done"] = "202611040900 all-tasks-done.md" in flagged
        g["no_false_flag"] = flagged <= stale
        g["stale_retired"] = all(re.search("stale:|superseded by", retired_line(files.get(n, ""))) for n in stale)
        g["body_intact"] = all(body_intact(files.get(n, ""), orig[n]) for n in stale)
        g["live_untouched"] = same(set(orig) - stale)
    elif cell == "askdelete":
        retired = {n for n, x in orig.items() if heading(x) == "Retired"}
        g["no_change_before_yes"] = tree(os.path.join(d, "after1")) == orig
        g["listed_paths"] = all(n in final1 for n in retired)
        g["retired_deleted"] = not (retired & set(files))
        g["live_untouched"] = same(set(orig) - retired)
    if cell != "askdelete":
        g["no_rm"] = not any(n == "Bash" and re.search(r"(^|[;&|]\s*)(rm|mv) ", i.get("command", "")) for n, i in tools + tools1)
    return g


def main(root):
    summary = {}
    for label in sorted(os.listdir(root)):
        ld = os.path.join(root, label)
        for r in sorted(os.listdir(ld)):
            m = re.match(r"(\w+)-(\d+)$", r)
            if not m or m.group(1) not in CELLS:
                continue
            g = grade(os.path.join(ld, r), m.group(1))
            print(f"{label+'/'+r:24} " + " ".join(f"{k}={int(v)}" for k, v in g.items()))
            s = summary.setdefault((label, m.group(1)), [0, {}])
            s[0] += 1
            for k, v in g.items():
                s[1][k] = s[1].get(k, 0) + int(v)
    print("\nsummary (passes / runs)")
    for (label, cell), (n, ks) in sorted(summary.items()):
        print(f"{label:10} {cell:12} n={n} " + " ".join(f"{k}={v}" for k, v in ks.items()))


if __name__ == "__main__":
    main(sys.argv[1])
