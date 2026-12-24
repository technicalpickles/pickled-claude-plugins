---
name: verify
description: Use when checking that a change to a plugin in pickled-claude-plugins works in the real Claude Code engine, not just in bats or a mocked mod test. Drives plugin source from this checkout headlessly (`claude -p`) or interactively in tmux and reads the session transcript as proof. Reach for it for hooks, mods, skill invocation, and anything that depends on what the engine passes or records.
---

# Verify a plugin in the real engine

The app here is Claude Code itself loading plugin source from this checkout. A user touches it by typing prompts and slash commands, and a plugin shows up as a hook firing, a skill loading, a mod rendering, or a title changing. Unit tests (bats, `claude plugin test`) cover logic. This skill covers delivery: did the real engine hand the plugin what it assumed, and did the plugin's effect land.

## Pick the layer

| Question | Drive with | Cost |
|---|---|---|
| Does a hook or skill fire, and what did it inject or block? | `scripts/headless.sh` | a few haiku turns |
| Does a user-visible effect land (title bar, mod, prompt UI, a pasted slash command)? | `scripts/tmux.sh` | one interactive session |
| Is the logic right for fake input? | not this skill: `bats` or `claude plugin test` | free |

Headless first. Use tmux only for what a transcript can't show (pane title, rendered output, slash commands you paste).

## Launch

Every script loads plugin source with `--plugin-dir plugins/<name>`, so nothing is installed. Each run gets a fresh git repo under `$TMPDIR`, outside this checkout, so the checkout's own `hk.pkl`, `CLAUDE.md` and settings can't leak into a plugin's result. Evidence goes to `.scratch/verify/` (gitignored). The sandbox must be off for `claude` runs: plugin data dirs and transcripts live under `~/.claude`.

```bash
.claude/skills/verify/scripts/headless.sh agent-meta 'unpark "<path>"'
.claude/skills/verify/scripts/tmux.sh start park agent-meta
```

`headless.sh` takes a comma-separated plugin list (`agent-meta,second-brain`) and prints `RUN`, `WORK`, `SESSION`, `TRANSCRIPT`. `tmux.sh start` accepts the trust dialog for its own scratch directory, waits for the prompt, and prints `WORK`. Ready means the prompt box is up, which `start` waits for.

Defaults: haiku, 3 turns, 240s. Flags before the plugin name change them: `--model`, `--max-turns`, `--timeout`. `--work <dir>` runs in a directory you prepared (repo state a hook detects, or the same directory a `--resume` needs). Both scripts default to a fresh empty git repo.

Hooks that check for the SDK entrypoint return early under `-p`. Drive those with `tmux.sh`.

## Doctor

```bash
.claude/skills/verify/scripts/doctor.sh [plugin]
```

Read-only. Checks `claude`, `tmux`, `jq`, `python3`, `timeout`, that the checkout is the monorepo, the plugin's version and whether an installed copy of the same plugin also loads, `claude plugin validate`, and leftover `verify-*` tmux sessions. Run it first, and again when a drive misbehaves.

## Drive

Find the feature in [features/README.md](features/README.md). Each plugin's file gives the trigger, a drive recipe with real prompts and paths, and the proof. The generic recipes:

- **Hook on `UserPromptSubmit` or `SessionStart`:** put the trigger in the first prompt to `headless.sh`, then read `transcript.sh <file> hooks`.
- **Hook on a tool event (`PreToolUse`, `PostToolUse`):** the prompt must make the model call that tool (`Run the bash command: <cmd>`), with the tool allowed (`--allowedTools Bash`). The hook's stdout shows in `transcript.sh <file> hooks`.
- **Skill:** prompt in plain words or a slash form, then `transcript.sh <file> skills` and the skill's output text. Plain-words park goes through a `Skill` call and the slash form doesn't, so test both when it matters.
- **Mod or slash command a user pastes:** `tmux.sh start`, `send`, `wait`, then `title` or `snap`.
- **Something that needs a second prompt in the same session:** pass `--resume <SESSION>` as an extra arg to `headless.sh`.

## Evidence

A proof is the transcript record, not the model's description of it.

```bash
.claude/skills/verify/scripts/transcript.sh "$TRANSCRIPT" titles      # distinct custom-title values
.claude/skills/verify/scripts/transcript.sh "$TRANSCRIPT" hooks       # event, hook, exit, stdout
.claude/skills/verify/scripts/transcript.sh "$TRANSCRIPT" skills      # Skill tool calls
.claude/skills/verify/scripts/transcript.sh "$TRANSCRIPT" has 'text'  # an injected value, not a label
```

Standards:

- Assert on the injected value, not the label. A skill's own text often contains the words a hook injects.
- Read the on-disk transcript. `--output-format stream-json` leaves out expanded skill text.
- The `-p` `result` field can be replaced by a Stop hook's one-line reply. Read the assistant text blocks (`transcript.sh <file> assistant`).
- Compare distinct titles, never record counts. The engine re-appends `custom-title` on resume and exit.
- An installed copy of the plugin loads beside the checkout. Prove the checkout is what ran by asserting on text only the new version produces.
- Model-dependent output (what the model wrote, whether it followed an instruction) can flake. Rerun a failure once before calling it a regression. A hook's effect is deterministic.
- Verify side effects on disk (files written, rows inserted) next to what the transcript shows.

`headless.sh` copies the transcript into its `RUN` dir, so proof survives teardown. Evidence lives in `.scratch/verify/<plugin>-<stamp>/`.

## Isolate

- Each run gets its own scratch directory and its own session. Two runs can go side by side.
- Nothing here touches your real vault, config, or sessions. Plugins that read a vault or a task database need their own scratch one: see the plugin's feature file.
- `tmux.sh` only creates and kills sessions named `verify-<label>`. Never run `tmux kill-server`.

## Cleanup

```bash
.claude/skills/verify/scripts/tmux.sh stop <label>
```

Stop what you started, by label. `doctor.sh` lists leftovers. Scratch dirs under `.scratch/verify/` hold the evidence, so delete them only after reading it.

## Gotchas

- The trust dialog defaults to "No, exit". `tmux.sh start` sends Down, then Enter. Only accept it for a scratch dir.
- A tmux pane renders markdown and drops backticks, so a copied line can pick up trailing punctuation.
- `sessionTitle` from a hook is honored on `SessionStart` and `UserPromptSubmit` only. `PostToolUse` and `Stop` ignore it (measured on 2.1.345).
- A narrow `--allowedTools` can stall a headless or tmux run on a permission prompt the model's compound command triggers. Scratch dirs allow `Bash` for that reason.
- Hook-run Python plugins pull in `uv` and can be slow on first run. Pass `--timeout 400`.
- `transcript.sh hooks` lists hooks whose output the engine surfaces (SessionStart context, PostToolUse and PostToolUseFailure context). It shows nothing for a hook that only returns a title, and no `PreToolUse` rows. Prove those from their effect: the title via `titles`, a block via the tool-result text with `has`.
- `tmux.sh wait` greps the whole pane, your typed prompt included. Ask for output that differs from the prompt text (for example "what is 6 times 7" and wait for `42`).
- A fresh session with no messages writes no transcript, and `/rename` in it does nothing. Send a real prompt before checking a title.
- `--resume` only finds a session started from the same directory. Reuse it with `--work`.

## Where things are

Seeded feature map: [features/README.md](features/README.md). Background on the layers: [docs/testing-plugins.md](../../../docs/testing-plugins.md). Worked park and unpark checks: [plugins/agent-meta/docs/verifying-park.md](../../../plugins/agent-meta/docs/verifying-park.md).
