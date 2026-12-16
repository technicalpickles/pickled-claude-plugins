# second-brain

Second-brain keeps an Obsidian-style vault. The engine-dependent parts are a SessionStart nudge that tells the agent to write devlog entries, WebFetch recovery and preference hooks, a Bash guard that runs while sb-dependent skills are active, the `sb-run` command those skills call to reach the `sb` CLI, and two mods: a park-vault mod that tells `park` and `unpark` which vault to use, and an opt-in devlog sidechain that judges turns from a background fork.

## Sub-features

- `devlog-nudge`: SessionStart hook `hooks/session-start-devlog-nudge.sh` injects a `## Devlog` block as additional context. It stays silent when `CLAUDE_PLUGIN_OPTION_DEVLOG_MODE` is `sidechain`.
- `webfetch-ladder`: `hooks/webfetch-failed-ladder.py` runs on PostToolUse and PostToolUseFailure for WebFetch. On HTTP 401, 403, 429, 451 or 5xx, an empty body, a small bot-check page, or a failure error naming one of those or a timeout, it adds the lightpanda, browser, mirror, secondary-source ladder as context. It never blocks.
- `webfetch-prefer-lightpanda`: skill-scoped PreToolUse on WebFetch, declared in the `capture` skill's frontmatter. When `lightpanda` is on PATH it denies WebFetch for a host until a `lightpanda` Bash call for that host has failed (error, or under 200 chars of output). It waits when one is still in the background.
- `sb-run`: plugin `bin/sb-run`, on PATH while the plugin is enabled. Every sb-using skill and command calls it as a bare `sb-run <command>` (allow rule `Bash(sb-run:*)`). It runs the `sb` binary when one is on PATH and otherwise `npx @techpickles/sb`. Skills say it is already on PATH, so the agent doesn't bundle a `command -v` check into the call.
- `sb-guard`: skill-scoped PreToolUse on Bash, declared in `capture`, `devlog`, `process-inbox` and the `insight`, `route`, `search` and `setup` commands. A command containing `sb-run` or `@techpickles/sb` triggers `scripts/diagnose-sb.sh`. Healthy sb injects nothing. A broken sb allows the call with `sb CLI diagnostic found a problem before this call:` context.
- `park-vault`: mod `hooks/park-vault/register.ts` on `skill.prompt` for `park`, `unpark`, `agent-meta:park`, `agent-meta:unpark`. It appends `Park vault: <path>` to the skill text. The vault comes from `SB_NOTE_VAULT`, else the default vault in `<config dir>/second-brain.md`. A missing path adds nothing.
- `devlog-sidechain`: mod `hooks/devlog-sidechain/register.ts`, active only when the `devlog_mode` plugin option is `sidechain` or `both`. It registers `/devlog-check [turns]` and every 4th turn over 15 seconds it forks the model and appends `ENTRY:` lines to `$DEVLOG_SIDECHAIN_DIR/<session8>.md` and a `.usage.jsonl` record.
- `skills`: `capture`, `devlog`, `process-inbox`, `ingest`, `enrich`, `route`, `connect`, `link-daily`, `distill-rules` read and write a vault through the `sb` CLI. They need a vault, so they are out of scope here beyond the hooks above.

## How to get to it (user POV)

- Open any session with the plugin enabled. The nudge loads at start with no action.
- Ask the agent to read a URL and make a note, or to log a devlog entry. That loads `capture` or `devlog` and arms the skill-scoped hooks.
- Run `/agent-meta:park` or `park this session` with a vault configured.
- Set the plugin option `devlog_mode` to `sidechain` and type `/devlog-check 2` in the TUI.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh second-brain` reports ready.
- `devlog-nudge` needs nothing else.
- `webfetch-ladder` needs a WebFetch that fails. Use a scratch HTTP server in the run's work dir that answers 403 (for example `python3 -m http.server` patched to `send_error(403)`), and prompt for `http://127.0.0.1:<port>/`. WebFetch may refuse a loopback URL before the hook sees it.
- `webfetch-prefer-lightpanda` needs `lightpanda` on PATH (`which lightpanda`) and the `capture` skill loaded first.
- `sb-run` needs a scratch vault, a scratch config and an `sb` that honors `SB_CONFIG_PATH` (technicalpickles/sb#40; until it is published pass `--sb-dir <built sb checkout>`). `scripts/second-brain-scratch.sh path|npx` builds all of it and prints `SCRATCH`, `WORK`, `VAULT` and `SETTINGS`.
- `sb-guard` needs `npx` and a skill loaded that declares the hook.
- `park-vault` needs a scratch vault directory and `SB_NOTE_VAULT` set. Pass it with `--settings '{"env":{"SB_NOTE_VAULT":"<abs scratch dir>"}}'`, not on the command line. Load `agent-meta` too: `headless.sh agent-meta,second-brain ...`.
- `devlog-sidechain` needs a tmux session, `devlog_mode` set to `sidechain`, and `DEVLOG_SIDECHAIN_DIR` pointed at a scratch dir.

- **devlog-nudge (verified).** `scripts/headless.sh second-brain 'Reply with the single word OK.'`. Then `scripts/transcript.sh <transcript> hooks session-start-devlog-nudge`. Expected: one row `SessionStart  SessionStart:startup  hook_success  exit=0  ${CLAUDE_PLUGIN_ROOT}/hooks/session-start-devlog-nudge.sh` whose stdout holds `"additionalContext": "## Devlog\n\nThis session has the `second-brain:devlog` skill available.` Observed on 2026-12-11 with haiku, exit 0, assistant text `OK`.
- **webfetch-ladder. Unverified.** Not run: needs a failing WebFetch and a loopback URL may be refused by the engine first. Recipe: `scripts/headless.sh second-brain 'Use WebFetch on http://127.0.0.1:<port>/ and tell me the title.' --allowedTools WebFetch`. Proof is a `PostToolUse` row for `webfetch-failed-ladder.py` with stdout starting `WebFetch didn't get http://127.0.0.1:<port>/ (HTTP 403).`.
- **webfetch-prefer-lightpanda. Unverified.** Not run. Recipe: `scripts/headless.sh second-brain 'Use the second-brain:capture skill, then use WebFetch on https://example.com/ and report the first line.' --allowedTools Skill,WebFetch`. Proof is the tool result `Try lightpanda before WebFetch: lightpanda fetch --dump markdown https://example.com/`.
- **sb-run, sb on PATH (verified).** `eval "$(scripts/second-brain-scratch.sh path --sb-dir <built sb>)"`, then `scripts/headless.sh --work "$WORK" --max-turns 8 --timeout 300 second-brain 'Use the second-brain:capture skill. Source: this text only, no web fetch: <text>. Create the note titled "zz probe" in the vault, then stop.' --permission-mode dontAsk --allowedTools Skill --setting-sources project --settings "$SETTINGS"`. Proof: `scripts/transcript.sh <transcript> bash` lists plain `sb-run vault info` and `sb-run note create ...` calls and no `npx @techpickles`, and `$VAULT/Inbox` holds the note. Then `rm -rf "$SCRATCH"`. Observed 2026-12-16 on the sb-run branch, 5 of 5 runs.
- **sb-run, no sb on PATH (verified).** Same, with `scripts/second-brain-scratch.sh npx --sb-dir <built sb>`. It refuses to run if `sb` is on PATH. The run dir holds the package, so `npx @techpickles/sb` resolves locally. Proof is the same `bash` listing and a note in `$VAULT/Inbox`. This shows the fallback chain, not a registry fetch, so it says nothing about a registry 401. Observed 2026-12-16.
- **sb-run allow rule (verified).** A bare `sb-run` call must match `Bash(sb-run:*)`. Prove it under `--permission-mode dontAsk --setting-sources project`, which denies anything unmatched. A compound of allowed commands (`sb-run a && sb-run b`) passes. A `command -v` check or a pipe into another command in the same call is denied, and so is an alias such as `H=<path>; $H arg`.
- **sb-guard. Unverified.** Not run. A healthy sb leaves no trace, so proof needs a broken sb: run with a `PATH` that has no `npx`. Expected context begins `sb CLI diagnostic found a problem before this call:`.
- **park-vault. Unverified.** Not run here. Recipe: `scripts/headless.sh agent-meta,second-brain 'park this session as topic x' --settings '{"env":{"SB_NOTE_VAULT":"<abs scratch dir>"}}'`, then `scripts/transcript.sh <transcript> has 'Park vault: <abs scratch dir>'`. `plugins/agent-meta/tests/e2e/park-vault.sh` is the scripted run.
- **devlog-sidechain. Unverified.** Not run: needs the TUI. Recipe with `scripts/tmux.sh`: `start devlog second-brain`, `send devlog '/devlog-check'`, `wait`, `snap`. Expected reply starts `devlog-check: none` or `devlog-check: entry:`, and `$DEVLOG_SIDECHAIN_DIR/<session8>.usage.jsonl` gains a line with `"via":"command"`.

## Gotchas

- Your own global SessionStart hooks show in `transcript.sh hooks`. Filter on `session-start-devlog-nudge`.
- The skill-scoped hooks register only after the skill loads and stay for the session. Load the skill first, in the same session.
- `webfetch-ladder` is plugin-wide, so it also fires inside subagents.
- `webfetch-prefer-lightpanda` allows everything when `lightpanda` is not on PATH.
- The `park-vault` mod only matches the exact skill names above. A vault path that does not exist adds nothing and gives no error.
- Plain `claude -p` here does not gate Bash, so a run proves nothing about allow rules. Use `--permission-mode dontAsk --allowedTools Skill --setting-sources project` for any permission check. Without `--allowedTools Skill` the Skill call itself is denied.
- The `Write` of the note body into the scratch vault is denied under `dontAsk`: `capture` only allows `~/.claude/vaults/**/*.md`. The `sb-run note create` call still lands the note. That denial is expected.
- `SETTINGS` carries `SB_CONFIG_PATH` and, for the PATH case, a `PATH` with the `sb` shim first. Env set through `--settings` reaches the Bash tool.
- Don't put `npx` in a probe note's title if you grep the `bash` listing for it.
- `devlog_mode` defaults to `nudge`. The mod returns early in that mode, so `/devlog-check` does not exist.
- The real `~/.claude/second-brain.md` is read when `SB_NOTE_VAULT` is unset. Always set `SB_NOTE_VAULT` to a scratch dir for a park-vault run.
