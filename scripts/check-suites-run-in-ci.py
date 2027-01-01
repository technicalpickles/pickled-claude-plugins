#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["pyyaml>=6"]
# ///
"""Fail when a test suite exists that no pull request workflow runs.

A suite counts as run when some workflow step runs it (bats, pytest, unittest,
`claude plugin test`, or the script by path) and that workflow's `paths` filter
matches the suite's own file.

A suite that can't run in CI says so on a line of its own, with the reason:

    # not-in-ci: needs a logged-in Claude Code

Usage: ./scripts/check-suites-run-in-ci.py [repo-root]
"""

import fnmatch
import posixpath
import re
import shlex
import subprocess
import sys
import tomllib
from pathlib import Path

import yaml

SUITE = re.compile(
    r"^(plugins/.*(\.bats|\.test\.ts|/run-tests\.sh)"
    r"|plugins/(?!.*/src/).*/test_[^/]*\.py"
    r"|tests/scenarios/test-[^/]*\.sh)$"
)
EXEMPT = re.compile(r"^\s*(?:#|//)\s*not-in-ci:[ \t]*\S", re.M)


def list_suites(root):
    out = subprocess.run(
        ["git", "-C", root, "ls-files", "--cached", "--others", "--exclude-standard", "plugins", "tests"],
        check=True, capture_output=True, text=True,
    ).stdout
    return sorted({p for p in out.splitlines() if SUITE.match(p) and (root / p).is_file()})


def glob_regex(glob):
    """GitHub path filter: `**` crosses directories, `*` and `?` don't."""
    parts = re.split(r"(\*\*/|\*\*|\*|\?)", glob)
    table = {"**/": "(?:.*/)?", "**": ".*", "*": "[^/]*", "?": "[^/]"}
    return re.compile("".join(table.get(p, re.escape(p)) for p in parts) + r"\Z")


def triggers_on(pull_request, path):
    config = pull_request or {}
    if "paths" in config:
        hit = False
        for glob in config["paths"]:
            if glob_regex(glob.lstrip("!")).match(path):
                hit = not glob.startswith("!")
        return hit
    return not any(glob_regex(g).match(path) for g in config.get("paths-ignore", []))


def steps(workflow):
    """Yield (working directory, shell line) for each run step, matrix expanded."""
    default = workflow.get("defaults", {}).get("run", {}).get("working-directory", ".")
    for job in workflow.get("jobs", {}).values():
        job_dir = job.get("defaults", {}).get("run", {}).get("working-directory", default)
        matrix = job.get("strategy", {}).get("matrix", {})
        axes = {k: v for k, v in matrix.items() if isinstance(v, list)} if isinstance(matrix, dict) else {}
        for step in job.get("steps", []):
            text = step.get("run", "").replace("\\\n", " ")
            for line in text.splitlines():
                rows = [(step.get("working-directory", job_dir), line)]
                for key, values in axes.items():
                    ref = re.compile(r"\$\{\{\s*matrix\.%s\s*\}\}" % re.escape(key))
                    rows = [
                        tuple(ref.sub(lambda _: str(value), part) for part in row)
                        for row in rows for value in values
                    ]
                yield from rows


def under(path, directory):
    return directory == "." or path.startswith(directory + "/")


def pytest_dirs(root, cwd):
    config = root / cwd / "pyproject.toml"
    if config.is_file():
        options = tomllib.loads(config.read_text()).get("tool", {}).get("pytest", {}).get("ini_options", {})
        return options.get("testpaths") or ["."]
    return ["."]


def runs(root, cwd, line, path):
    """Does this shell line, run in cwd, run the suite at path?"""
    try:
        words = shlex.split(line, comments=True)
    except ValueError:
        return False

    def at(word):
        return posixpath.normpath(posixpath.join(cwd, word))

    name = posixpath.basename(path)
    if words[:1] == ["bats"]:
        recursive = "-r" in words or "--recursive" in words
        targets = [at(w) for w in words[1:] if not w.startswith("-")]
        return path.endswith(".bats") and any(
            path == t or posixpath.dirname(path) == t or (recursive and under(path, t)) for t in targets
        )
    if words[:3] == ["claude", "plugin", "test"]:
        return path.endswith(".test.ts") and under(path, at(words[3] if len(words) > 3 else "."))
    if "unittest" in words and "discover" in words:
        start = words[words.index("-s") + 1] if "-s" in words else "."
        pattern = words[words.index("-p") + 1] if "-p" in words else "test*.py"
        return under(path, at(start)) and fnmatch.fnmatch(name, pattern)
    if "pytest" in words:
        args = words[len(words) - words[::-1].index("pytest"):]
        targets = [w for w in args if not w.startswith("-")] or pytest_dirs(root, cwd)
        return name.endswith(".py") and any(path == at(t) or under(path, at(t)) for t in targets)
    script = words[1:] if words[:1] in (["bash"], ["sh"]) else words
    return bool(script) and at(script[0]) == path


def main():
    root = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).parent.parent).resolve()
    workflows = {}
    for file in sorted((root / ".github/workflows").glob("*.y*ml")):
        workflow = yaml.safe_load(file.read_text())
        events = workflow.get("on", workflow.get(True))  # YAML 1.1 reads `on` as true
        if "pull_request" in events:
            config = events["pull_request"] if isinstance(events, dict) else None
            workflows[file.name] = (config, list(steps(workflow)))

    problems = 0
    suites = list_suites(root)
    for path in suites:
        if EXEMPT.search((root / path).read_text()):
            continue
        runners = [n for n, (_, lines) in workflows.items() if any(runs(root, d, l, path) for d, l in lines)]
        if any(triggers_on(workflows[n][0], path) for n in runners):
            continue
        problems += 1
        if runners:
            print(f"{path}\n    {runners[0]} runs it, but `paths` there doesn't match it, so a PR that changes it skips the run.")
            print(f"    Fix: add '{'/'.join(path.split('/')[:2])}/**' to `paths` in .github/workflows/{runners[0]}.")
        else:
            print(f"{path}\n    No pull request workflow runs it.")
            print("    Fix: add a step for it, and its plugin's path, to .github/workflows/plugin-tests.yml or the plugin's own workflow.")

    if problems:
        print(f"\n{problems} test suite(s) never run in CI. See docs/testing-plugins.md.")
        return 1
    print(f"All {len(suites)} test suites run in CI or say why not.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
