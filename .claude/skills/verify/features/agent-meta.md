# agent-meta

Park writes a handoff file so a session can continue elsewhere. Unpark resumes from one. A hook titles a session that opens with `unpark <path>` from the handoff's heading topic, and a mod notifies on unpark.

## Sub-features

- `title-first`: `unpark <path>` as the first prompt titles the session from `# Parked: <topic>` or `# Checkpoint: <topic>`.
- `title-sticky`: a later `unpark` or any later prompt in a titled session keeps the first title.
- `title-none`: an ordinary prompt gets no title from the hook.
- `park-routing`: park writes `YYYYMMDDHHMM topic.md` to the vault's Parking location, else `.parkinglot/`.
- `unpark-find`: unpark lists and resumes handoffs from the vault and from `.parkinglot/`.
- `compact`: `PreCompact` asks the summary for a numbered "Carried notes" section, and `SessionStart:compact` prints the session ID, branch, worktree and handoff path.

## How to get to it (user POV)

- Paste `unpark <absolute path>` as the first message of a new session (plain text, not a slash command).
- `/agent-meta:unpark`, `/agent-meta:park`, or plain words like "park this session".
- The idle-checkpoint park fires automatically after inactivity.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh agent-meta` reports ready.
- A scratch handoff exists whose first line is `# Parked: first topic`. Write it into the run's work dir (a heading with no topic is skipped on purpose).

- **title-first.** `scripts/headless.sh agent-meta "unpark \"<abs path with spaces>\""` prints `WORK`, `SESSION` and `TRANSCRIPT`. `transcript.sh <TRANSCRIPT> titles` prints exactly `first topic`. Verified 2026-12-11 (Claude Code 2.1.346). The hook returns only a title, so `transcript.sh hooks` shows no row for it.
- **title-sticky.** Resume from the same directory: `scripts/headless.sh --work <WORK> agent-meta "unpark \"<other handoff>\"" --resume <SESSION>`, then again with `Reply with the single word OK.`. `titles` still prints only `first topic`. Without `--work` the resume lands in a new directory and finds no session.
- **title-none.** `scripts/headless.sh agent-meta "Reply with the single word OK."`. `titles` prints nothing.
- **park-routing, unpark-find.** Need the vault line from the `second-brain` plugin: `headless.sh agent-meta,second-brain ...` with a scratch vault passed through `SB_NOTE_VAULT`. `plugins/agent-meta/tests/e2e/park-vault.sh` is the full scripted run (about three minutes). Proof is the `Park vault:` line in the transcript and the file on disk.
- **compact.** `plugins/agent-meta/tests/e2e/park-compaction.sh` runs a real `unpark`, then `/compact`, and asserts on the on-disk transcript. It needs `second-brain` installed. Verified 2026-12-28 (Claude Code 2.1.358). Run `unpark` on sonnet: haiku can leave the session ID off the `Resumed:` line.

Scripted equivalents that already assert this: `plugins/agent-meta/tests/e2e/unpark-title.sh` (title cases) and `plugins/agent-meta/tests/e2e/park-vault.sh` (routing). Prefer running them over rewriting the recipe.

## Gotchas

- The title hook skips any session whose transcript already has a `custom-title`. A `/rename` before unpark wins.
- The hook runs on every prompt and exits early. A name or an empty argument keeps the default title.
- `sessionTitle` is an undocumented hook-output field. Re-run `unpark-title.sh` after a Claude Code upgrade.
- `agent-meta` installed in your user scope also loads. The title proof is safe because the checkout and the installed copy produce the same title, so check `hooks` shows the checkout's `${CLAUDE_PLUGIN_ROOT}` path when it matters.
- Plain-words park goes through a `Skill` call and `/agent-meta:park` doesn't. Test both for close-out wording.
