# inflight-artifact

A private "what's in flight" page published as a Claude artifact: open PRs with CI links, running sessions, what shipped, what needs you. Three hooks log each interactive session's repo, branch and state into `${CLAUDE_PLUGIN_DATA}/sessions/<id>.json`. Two skills own the page: refresh (state) and design (structure).

## Sub-features

- `session-start`: SessionStart writes `sessions/<id>.json` with `cwd`, `repo`, `branch`, `state: "running"`, `cli`, `started`. **unverified**.
- `cwd-changed`: CwdChanged updates `cwd`, `repo` and `branch` from `new_cwd`. **unverified**.
- `session-end`: SessionEnd sets `state: "idle"` if it was `running` and the same CLI session owns the row. **unverified**.
- `headless-skip`: with `CLAUDE_CODE_ENTRYPOINT=sdk-cli` (`claude -p`) the hook returns before writing. Observed by reading the code and by the transcript's `entrypoint: sdk-cli`, not asserted by a run.
- `refresh` skill (`inflight-artifact-refresh`): gathers with `gather.py`, renders, publishes. Needs `gh`, the Artifact tool and the plugin's four settings. **unverified**.
- `design` skill (`inflight-artifact-design`): edits `pages/<page>.json` in `config_dir` and previews. **unverified**.

## How to get to it (user POV)

- Open an interactive session. The hooks run silently and the session appears on the page after a refresh.
- Say "refresh in-flight", "what's open", or "that session is the cache work". Say "add a section for X" for design.

## Driving it with scripts/tmux.sh

Preconditions:

- `scripts/doctor.sh inflight-artifact` reports ready. `python3` and `git` on PATH.
- The hooks are no-ops under `claude -p`, so `headless.sh` cannot prove them. Use tmux.
- A state dir stand-in. Run the plugin with its own data dir: `CLAUDE_PLUGIN_DATA` is set by the engine. After the run read it at `~/.claude/plugins/data/inflight-artifact-*/sessions/`. For the skills, a scratch `config_dir` copied from `plugins/inflight-artifact/examples/config` and a scratch `github_user`. Never point `config_dir` at a real vault.

- **session-start (unverified).** `scripts/tmux.sh start inflight inflight-artifact`. Then `ls ~/.claude/plugins/data/inflight-artifact-*/sessions/` and read the newest file. Expect JSON with `"state": "running"`, `"cwd"` equal to the printed `WORK`, `"repo"` and `"branch"` (`main`).
- **cwd-changed (unverified).** Make the engine report a cwd change (ask the model to call EnterWorktree into another scratch git repo). Expect the file's `cwd`, `repo` and `branch` to change. Untried, so the trigger itself is unconfirmed.
- **session-end (unverified).** `scripts/tmux.sh stop inflight`, then re-read the file. Expect `"state": "idle"`.
- **skills (unverified).** `Refresh in-flight` and read `transcript.sh <file> skills` for `inflight-artifact:inflight-artifact-refresh`. Needs `gh` auth and a scratch config.

## Gotchas

- Not run: the hooks skip `claude -p`, and no tmux session was started for this file.
- A nested `claude` inside a desktop session inherits `CLAUDE_CODE_HOST_SESSION_ID`. A startup from another CLI session under that id is ignored on purpose.
- The hooks never fail the session. A missing row can mean a silent error. Run `python3 plugins/inflight-artifact/scripts/session_hook.py start --state-dir <dir>` with a stdin JSON to see it.
- `gather.py` must run in the foreground and calls `gh`. A credential broker denies detached runs.
- Tests that do not need the engine: `python3 -m unittest discover -s tests` in the plugin folder.
