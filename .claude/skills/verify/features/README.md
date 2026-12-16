# Plugin verification map

This directory is the maintained source for verifying what each plugin in this repo does in the real engine. Read the index, then open the plugin's file as the recipe. A proof that drives one convenient entry point is incomplete when the file lists others.

## Baseline preconditions

- Run from the repo root of a checkout (a worktree is fine). `scripts/doctor.sh <plugin>` must report ready.
- Every run loads source with `--plugin-dir plugins/<name>` through `scripts/headless.sh` or `scripts/tmux.sh`, in a scratch directory under `.scratch/verify/`.
- Run `claude` unsandboxed. Plugin data dirs and transcripts live under `~/.claude`.
- A plugin that reads a vault, a task database, or the network needs its own scratch copy, named in its file. Never point a run at real data.

## Driving conventions

- Headless first, tmux only for what a transcript can't show.
- Trigger a tool hook by making the model call the tool: `Run the bash command: <cmd>`.
- Read proof from the transcript with `scripts/transcript.sh`. Assert on injected values, not labels.
- Distinct `custom-title` values, never record counts.
- Rerun a model-dependent failure once. A hook's effect is deterministic.

## Proof and skip reporting

- Capture the prompt, the hook or skill that fired, and the resulting state or output.
- Record the feature ID and entry point with every artifact.
- Report an unreachable path with the command tried and the unmet precondition. Do not report a skipped entry point as verified through another one.
- Entries marked **unverified** have not been driven yet. Drive one before trusting its recipe, then fix the recipe and drop the mark.

## Feature entry contract

Each file starts with an H1 and one paragraph on the user-visible behavior, then exactly four H2s in order: `Sub-features`, `How to get to it (user POV)`, `Driving it with scripts/headless.sh` (or `scripts/tmux.sh`), `Gotchas`. The driving section starts with `Preconditions:`.

## Plugins

Engine-dependent behavior only. Plugins with skills and no hooks or mods (prompt-only) are checked by invoking the skill and reading the output, as in the Skill recipe in `SKILL.md`, and are not listed.

"Driven" means at least one feature was run for real against the engine (Claude Code 2.1.346, 2026-12-11). Each file marks which features, and says why the rest are unverified.

- [actually-lsp](./actually-lsp.md): SessionStart nudge to install a language-server plugin. Driven.
- [agent-meta](./agent-meta.md): unpark titles the session, park and unpark routing, idle-checkpoint notice. Driven.
- [buildkite](./buildkite.md): PreToolUse block steering `bk` toward the preferred tool. Driven.
- [git](./git.md): PreToolUse routes on `git commit -t` and PR fetches, PostToolUse merge nudge. Driven.
- [hk](./hk.md): PostToolUse instructions injection, Stop check. Stop block driven, injection intermittent.
- [inflight-artifact](./inflight-artifact.md): session start, cwd change and end hooks. Not driven (hooks return early under `-p`, tmux recipe unrun).
- [pickle-mode](./pickle-mode.md): SessionStart routing context. Driven.
- [sandbox-advisor](./sandbox-advisor.md): PostToolUseFailure advice after a sandbox denial. Driven.
- [second-brain](./second-brain.md): devlog nudge, WebFetch ladder, `sb-run` command and guard, park-vault mod. Devlog nudge and `sb-run` (PATH and npx) driven.
- [tailscale](./tailscale.md): PreToolUse nudge on the crit skill. Driven with a stand-in plugin.
- [taskwarrior](./taskwarrior.md): guards and nudges around task references. Write nudge driven.
- [tool-routing](./tool-routing.md): PreToolUse route checks. Heredoc route driven.
- [wait-for-it](./wait-for-it.md): SubagentStop marker. Driven.
- [woodpecker](./woodpecker.md): PostToolUse pointer to the Woodpecker CI skill. Mention path driven.
- [working-in-monorepos](./working-in-monorepos.md): SessionStart monorepo detection. Suggest path driven.
- [writing-tools](./writing-tools.md): PreToolUse em-dash check on outbound text. Block driven.
