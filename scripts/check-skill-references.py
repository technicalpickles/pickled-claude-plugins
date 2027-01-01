#!/usr/bin/env python3
"""Fail when a skill or command points at a bundled file that isn't there.

Claude opens these paths relative to the file that names them, so
`references/x.md` in skills/route/SKILL.md means skills/route/references/x.md,
even when the file lives in a sibling skill or at the plugin root.

Checks references/, scripts/, templates/ and assets/ paths in every SKILL.md
and commands/*.md, in links, backticks and code blocks alike. A path with
something in front of it (`<repo>/scripts/x.sh`, `$DIR/scripts/x.sh`) is not a
bundled path and is ignored.

Usage: ./scripts/check-skill-references.py [repo-root]
"""

import os
import re
import sys
from pathlib import Path

BUNDLED = re.compile(
    r"(?<![\w/{}.$~>-])((?:\.\./)*(?:[\w-]+/)*?(?:references|scripts|templates|assets)/[\w./-]*\.\w+)"
)

LINK_LABEL = re.compile(r"\[[^\]]*\]\(")  # only a link's target has to resolve


def suggestion(plugin, doc, ref):
    """The path that works from doc, if the plugin has the file somewhere else."""
    tail = re.search(r"(?:references|scripts|templates|assets)/.*", ref)[0]
    found = [p for p in sorted(plugin.rglob("*")) if p.is_file() and p.as_posix().endswith("/" + tail)]
    if not found:
        return f"no {tail} anywhere in plugins/{plugin.name}. Add the file or drop the reference."
    return "use " + " or ".join(f"`{Path(os.path.relpath(p, doc.parent)).as_posix()}`" for p in found)


def main():
    root = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).parent.parent).resolve()
    docs = sorted([*root.glob("plugins/*/skills/*/SKILL.md"), *root.glob("plugins/*/commands/**/*.md")])
    problems = 0
    for doc in docs:
        plugin = root / "plugins" / doc.relative_to(root).parts[1]
        for number, line in enumerate(doc.read_text().splitlines(), 1):
            for ref in dict.fromkeys(BUNDLED.findall(LINK_LABEL.sub("(", line))):
                if not (doc.parent / ref).exists():
                    problems += 1
                    print(f"{doc.relative_to(root)}:{number}: {ref} doesn't exist from here")
                    print(f"    Fix: {suggestion(plugin, doc, ref)}")
    if problems:
        print(f"\n{problems} broken reference(s). Paths resolve from the file that names them.")
        return 1
    print(f"All bundled file references in {len(docs)} skills and commands resolve.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
