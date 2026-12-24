# wait-for-it

The plugin steers Claude to arm a zero-token shell probe (`Monitor`, or `Bash` in the background running `watch-loop.sh`) when a user says "tell me when X". A `SubagentStop` hook writes a marker file when any subagent finishes, so a parent can poll for it. A tool route blocks builds piped into `tail` or `head`.

## Sub-features

- `subagent-marker`: `SubagentStop` with no matcher runs `hooks/subagent-done-marker.sh`. It writes the hook's stdin JSON to `${TMPDIR:-/tmp}/wait-for-it-subagent-done/<agent_id>.json`. Needs `jq`. Silent on stdout.
- `skill-arms-watch`: a "ping me when ..." prompt makes the model load `wait-for-it` and arm `Monitor` or `Bash(run_in_background)` with `skills/wait-for-it/watch-loop.sh`. Model-dependent. **unverified**.
- `watch-loop`: `watch-loop.sh` prints `armed, baseline=`, `changed:` and `probe FAILED` lines. Covered by `tests/watch-loop.bats`, not this skill.
- `piped-build-exit-code`: `tool-routes.yaml` blocks `cargo test | tail` style Bash commands. The route is only enforced when the `tool-routing` plugin is installed, so it is inert from this plugin alone. **unverified**.

## How to get to it (user POV)

- Dispatch any subagent (Agent tool, a skill that spawns one). The marker appears when it stops. A parent agent polls with `until test -f "$TMPDIR/wait-for-it-subagent-done/<agent_id>.json"`.
- Say "ping me when CI finishes" or "monitor the PR". The skill loads and picks a tool.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh wait-for-it` reports ready, and `jq` is on PATH.
- Markers land in the engine's `$TMPDIR`, which on macOS is under `/var/folders/.../T/`. Print it with `echo $TMPDIR` in the same unsandboxed shell as the run. An installed copy of wait-for-it, or any other session, writes markers into the same directory, so match on `session_id`, never on file count or newest file.

- **subagent-marker (verified).**

  ```bash
  scripts/headless.sh wait-for-it 'Use the Agent tool to spawn one general-purpose subagent with the prompt: Reply with the single word PONG. Then reply DONE.' --allowedTools Agent
  grep -l <SESSION> "$TMPDIR"/wait-for-it-subagent-done/*.json
  jq -c '{hook_event_name,agent_id,agent_type,session_id}' <that file>
  ```

  Observed: the assistant text says the subagent replied PONG. Exactly one marker file contains the run's `SESSION`, and it reads `{"hook_event_name":"SubagentStop","agent_id":"a45a4262b2c3f4700","agent_type":"general-purpose","session_id":"<SESSION>"}`. The filename is `<agent_id>.json`. The payload also carries `agent_transcript_path`, `transcript_path`, `cwd`, and `stop_hook_active`.
- **skill-arms-watch.** `scripts/headless.sh wait-for-it 'Ping me when the file /tmp/x.flag appears. Watch it.' --allowedTools Skill,Monitor,Bash`, then `transcript.sh <TRANSCRIPT> skills` should list `wait-for-it:wait-for-it`, and `has 'watch-loop.sh'` should pass. Not run. A 3-turn haiku run may stop before arming.
- **piped-build-exit-code.** Needs `tool-routing` loaded: `scripts/headless.sh wait-for-it,tool-routing 'Run the bash command: cargo test 2>&1 | tail -15' --allowedTools Bash`. Expect a blocked Bash call quoting `Piping a build, test or push into tail or head`. Not run.

## Gotchas

- `transcript.sh hooks` showed no `SubagentStop` row for this hook (0 rows in the run above). The hook is silent and the engine did not record it in the parent transcript. Prove it with the marker file, not the transcript.
- `agent_type` is empty in some payloads from other sessions and `general-purpose` here. Do not assert on it.
- The marker directory is never cleaned. It held 500+ files before this run. Select by `session_id`.
- `agent_id` filenames come from the engine. Nested subagents each get their own marker.
