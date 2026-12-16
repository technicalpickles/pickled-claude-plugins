# working-in-monorepos

A SessionStart hook inspects the git repo the session starts in. With a `.monorepo.json` it prints a one-line confirmation. Without one, but with two or more project files near the root, it suggests `/monorepo-init`. The command writes `.monorepo.json`, and the skill then keeps the agent on absolute paths across subprojects.

## Sub-features

- `detect-configured`: a repo with `.monorepo.json` prints `✓ Monorepo detected: N subproject(s) configured in .monorepo.json`. **unverified** (see Gotchas).
- `detect-suggest`: a repo with at least 2 of `package.json`, `Gemfile`, `go.mod`, `pyproject.toml`, `Cargo.toml`, `build.gradle`, `pom.xml` within 3 levels and no `.monorepo.json` prints `Potential monorepo detected (N project files found)` and `Run /monorepo-init to configure subproject navigation`. Verified 2026-12-11 (headless with `--work`, Claude Code 2.1.346): a `SessionStart:startup` `hook_success` row with `Potential monorepo detected (2 project files found)`.
- `detect-silent`: a git repo with fewer than 2 project files, or a non-git directory, prints nothing and exits 0. Verified by one run (hook did not fail the session; no output).
- `monorepo-init`: `/working-in-monorepos:monorepo-init` runs `skills/working-in-monorepos/scripts/monorepo-init --dry-run`, then `--write`. **unverified**.
- `skill`: the `working-in-monorepos` skill loads after init. **unverified**.
- `validate`: `/working-in-monorepos:validate --quick` runs the plugin's pytest suite. Not an engine feature, skipped.

## How to get to it (user POV)

- Start a Claude session inside a git repo with several subprojects. The hook output shows at session start.
- Type `/monorepo-init` to write the config, then ask for work across subprojects.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh working-in-monorepos` reports ready. `jq` is on PATH (the configured branch needs it).
- A scratch monorepo stand-in: a git repo containing `ruby/Gemfile` and `cli/package.json`, plus optionally `.monorepo.json` with `{"subprojects":[{"name":"ruby"},{"name":"cli"}]}`. Build the stand-in first and pass it with `--work`, so the files exist before SessionStart runs:

```bash
M=$(mktemp -d "$TMPDIR/mono.XXXXXX")
cd "$M" && git init -q . && mkdir ruby cli
echo "source 'https://rubygems.org'" > ruby/Gemfile && echo '{}' > cli/package.json
```

- **detect-silent.** `scripts/headless.sh working-in-monorepos 'Reply with the single word OK.'` in the default empty repo. `claude exit: 0` and `transcript.sh <transcript> hooks detect-monorepo` prints nothing (a silent success leaves no row).
- **detect-suggest.** `scripts/headless.sh --work $M working-in-monorepos 'Reply with the single word OK.'`, then `scripts/transcript.sh <TRANSCRIPT> hooks detect-monorepo`. Expect `Potential monorepo detected (2 project files found)` and `Run /monorepo-init to configure subproject navigation`.
- **detect-configured (unverified).** Add `.monorepo.json` with `{"subprojects":[{"name":"ruby"},{"name":"cli"}]}` to `$M` and rerun. Expect `✓ Monorepo detected: 2 subproject(s) configured in .monorepo.json`.
- **monorepo-init (unverified).** Start `scripts/tmux.sh start monorepo --work $M working-in-monorepos`, then send `/working-in-monorepos:monorepo-init`. Proof is `.monorepo.json` on disk and `transcript.sh <file> skills` showing `working-in-monorepos:working-in-monorepos`.

## Gotchas

- A default `headless.sh` run starts in an empty repo, so detection never sees project files. Always pass `--work` for the detect cases.
- A SessionStart hook with no output leaves no transcript line. Only non-empty stdout shows in `hooks`.
- The hook counts files with `find -maxdepth 3`, so nested projects deeper than that do not count.
- The hook does not read the stdin JSON. It uses the process cwd.
