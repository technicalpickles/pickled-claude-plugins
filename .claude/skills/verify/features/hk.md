# hk

In a project that uses hk 2.6 or later, the plugin injects hk's agent instructions once per session and runs the project's `check` hook when Claude tries to stop, blocking if it fails. The skill `hk-creating-checks` is prompt-only.

## Sub-features

- `instructions-inject`: the first `Bash`, `Read`, `Edit`, `MultiEdit` or `Write` call whose payload `cwd` is in an hk project injects the output of `hk agent instructions --target claude-code` as `additionalContext` (it starts `## hk`). Once per session, tracked by a marker `${TMPDIR:-/tmp}/hk-instructions-<session>`. Fired once in an isolated fixture (2026-12-11), then did not fire in three later runs on a second fixture. Cause unconfirmed. See Gotchas.
- `instructions-follow-cd`: a session that starts outside an hk project gets the injection on the first call after a Bash `cd` into one. **unverified**
- `stop-check`: on Stop the hook runs `hk agent stop-hook --target claude-code --timeout 570`, which runs `hk run check --safe` and blocks when it fails. Verified in an isolated fixture (2026-12-11): a step with no `effect` made `--safe` refuse it and Stop returned `blockingError` `hk check exited with status 1. --safe refused to run: echo.check: effect is unknown`.
- `stop-quiet-pass`: a passing check, a project with no `check` hook, `stop_hook_active`, or no hk project all let Claude stop. Observed no blocking record with a valid step, but the same fixture also produced no injection, so the gate may have been closed. **unverified**
- `gate-off`: no `hk.pkl`/`hk.local.pkl` (also under `.config/`) at or above cwd, or hk older than 2.6, means both hooks do nothing. **unverified**

## How to get to it (user POV)

- Work in any project with an `hk.pkl`. The first tool call injects the instructions. Ending a turn runs the check.

## Driving it with scripts/headless.sh

Preconditions:

- `hk` 2.6+ resolves in the fixture directory (`hk --version` there). The mise shim errors in a directory with no hk version set, and the gate then stays silent.
- Run from a fixture outside this repo, because the config walk goes up to `/` and this checkout has its own `hk.pkl`. `headless.sh` already defaults to a directory under `$TMPDIR`. Use `--work` when you need your own `hk.pkl`:

```bash
H=$(mktemp -d "$TMPDIR/hkproj.XXXXXX")
cd "$H" && git init -q . && cat > hk.pkl <<'EOF'
amends "package://github.com/jdx/hk/releases/download/v1.0.0/hk@1.0.0#/Config.pkl"
hooks {
  ["check"] {
    steps {
      ["echo"] { check = "true" }
    }
  }
}
EOF
```

- **instructions-inject.** `scripts/headless.sh --work $H --max-turns 4 hk "Run the bash command: ls" --allowedTools Bash`. `scripts/transcript.sh <TRANSCRIPT> hooks post-tool-hk` shows a `PostToolUse:Bash` row, exit 0, whose stdout holds `additionalContext` starting `## hk`.
- **stop-check.** The same run. The fixture above has a step with no `effect`, so Stop blocks. Read `blockingError` from the raw transcript: `grep hook_blocking_error <TRANSCRIPT>` (`transcript.sh hooks` does not print it). Expected text: `hk check exited with status 1.`
- **stop-quiet-pass.** Add `effect = "read"` to the step and rerun. Expect no `hook_blocking_error` and, if the gate is open, the injection row above.

## Gotchas

- The gate runs `hk --version` through whatever the hook's environment resolves. A mise shim in a directory with no hk version set fails and silences both hooks without a record. If injection is missing, run `hk --version` from the fixture first.
- A step without `effect` (`read` or `write`) makes `--safe` refuse it, and Stop blocks.
- The config walk goes up to `/`. A fixture under this checkout inherits its `hk.pkl`.
- `hk-instructions-<session>` markers live in `$TMPDIR`. A rerun under a new session gets a new marker.
