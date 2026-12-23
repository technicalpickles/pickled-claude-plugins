#!/usr/bin/env bash
# Read what the real engine recorded for a session.
#   transcript.sh <transcript.jsonl> titles            distinct custom-title values (the engine re-appends them, so never count records)
#   transcript.sh <transcript.jsonl> hooks [substring] one line per hook run: event, hook name, type, exit code, command, stdout.
#                                                      Your own global hooks show up too, so filter on the plugin's script name.
#   transcript.sh <transcript.jsonl> skills            Skill tool calls, with the skill name
#   transcript.sh <transcript.jsonl> bash              Bash tool commands the model ran, one per line
#   transcript.sh <transcript.jsonl> has <text>        exit 0 when the text appears anywhere
#   transcript.sh <transcript.jsonl> assistant         all assistant text blocks (the -p "result" can be replaced by a Stop hook's reply)
set -u

f=${1:-}; what=${2:-}
[ -f "$f" ] || { echo "usage: transcript.sh <transcript.jsonl> titles|hooks|skills|bash|assistant|has <text>" >&2; exit 2; }

case "$what" in
  titles)
    python3 -I -c 'import json,sys
seen=set()
for l in open(sys.argv[1]):
    d=json.loads(l)
    if d.get("type")=="custom-title": seen.add(d["customTitle"])
print("\n".join(sorted(seen)))' "$f" ;;
  hooks)
    python3 -I -c 'import json,sys
want=sys.argv[2] if len(sys.argv)>2 else ""
for l in open(sys.argv[1]):
    d=json.loads(l)
    a=d.get("attachment") or {}
    if str(a.get("type","")).startswith("hook_"):
        out=a.get("stdout") or a.get("content") or ""
        if not isinstance(out,str): out=json.dumps(out)
        row="%s\t%s\t%s\texit=%s\t%s\t%s" % (a.get("hookEvent"), a.get("hookName"), a.get("type"), a.get("exitCode"), a.get("command",""), out.replace("\n"," ")[:200])
        if want in row: print(row)' "$f" "${3:-}" ;;
  skills)
    python3 -I -c 'import json,sys
for l in open(sys.argv[1]):
    d=json.loads(l)
    m=d.get("message") or {}
    c=m.get("content")
    if isinstance(c,list):
        for b in c:
            if b.get("type")=="tool_use" and b.get("name")=="Skill": print(b["input"].get("skill"))' "$f" ;;
  bash)
    python3 -I -c 'import json,sys
for l in open(sys.argv[1]):
    d=json.loads(l)
    m=d.get("message") or {}
    c=m.get("content")
    if isinstance(c,list):
        for b in c:
            if b.get("type")=="tool_use" and b.get("name")=="Bash": print(b["input"].get("command","").replace("\n"," "))' "$f" ;;
  assistant)
    python3 -I -c 'import json,sys
for l in open(sys.argv[1]):
    d=json.loads(l)
    if d.get("type")=="assistant":
        for b in d["message"]["content"]:
            if b.get("type")=="text": print(b["text"]); print("-----")' "$f" ;;
  has)
    grep -qF -- "${3:?text required}" "$f" ;;
  *)
    echo "unknown: $what" >&2; exit 2 ;;
esac
