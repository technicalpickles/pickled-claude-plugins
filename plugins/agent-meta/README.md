# agent-meta

Meta-development tools for agentic workflows.

## Philosophy

Working with AI coding agents generates valuable artifacts beyond code: session patterns, failure modes, decision trails. This plugin helps capture and learn from that meta-layer, including understanding the harness itself.

## Skills

| Skill | Description |
|-------|-------------|
| `agent-meta:park` | Save current work context. Two modes: **continuation** (handoff to new session) and **close-out** (record of completed work). |
| `agent-meta:unpark` | Resume work from a parked handoff, or read a wrapped close-out as reference. |
| `agent-meta:snapshot` | Capture current session state (inline or with save). In-flow checkpoint, not a walking-away artifact. |
| `agent-meta:harness-binary-spelunking` | Spelunk the Claude Code CLI binary to extract the system prompt, map UI messages to code paths, decode minified functions, and find undocumented config keys. |

Invoke by asking naturally ("park this session", "wrap this up", "unpark docs/handoffs/foo.md") or with the fully qualified slash form (`/agent-meta:park`).

## Commands

| Command | Description |
|---------|-------------|
| `/session-id` | Print the current session ID. Answers instantly, with no model turn, and works mid-turn. |

`/session-id` is a [mod](https://code.claude.com/docs/en/plugins/mods/overview): a function-hooks module at `hooks/register.ts`, loaded alongside the shell hooks in `hooks/hooks.json`. Run its tests with `claude plugin test plugins/agent-meta`.

### Park modes

`park` produces two distinct artifacts:

- **Continuation** (`Parked:` heading, `YYYYMMDDHHMM topic.md` filename): for handoffs to a new session. The Resume Prompt is the centerpiece: tight, specific, copy-paste ready.
- **Close-out** (`Wrapped:` heading, `YYYYMMDDHHMM topic-wrapped.md` filename): for records of completed work. No Resume Prompt; an "Outcome" section in past tense and an optional "Open Threads" list.

Before writing, `park` sweeps up after the session: files follow-ups and closes finished tasks in the tracker your instructions name, updates status pages, removes merged clean worktrees, stops processes it started, and rescues anything worth keeping from scratch directories. It never commits, pushes, merges or deploys, and idle checkpoints skip it.

A close-out only writes a file when it holds a decision or open thread the commits do not show. A park made in a session resumed from another park records `**Supersedes:**` and retires that predecessor, saying so. A session that opens with `unpark <path>` is titled with the handoff's heading topic by the `UserPromptSubmit` hook at `hooks/unpark-title.sh`, so the picker shows the work instead of "unpark ...". The hook skips a session that already has a title (a `/rename`, or an earlier unpark), `Wrapped:` records, and arguments that are a name rather than a path. It relies on `hookSpecificOutput.sessionTitle`, which is not in the public hooks docs (checked on Claude Code 2.1.345). `unpark` in listing mode flags handoffs whose branch is merged or whose tasks are done and offers to retire them.

### Handoff states

The first heading says whether a handoff is live. Files stay at the same path for life, so links to them keep working, and nothing is deleted unless you ask for deletion.

| State | In the file | Set by |
|---|---|---|
| Live | `# Parked:` or `# Checkpoint:` | `park` |
| Live, picked up | the same heading plus `**Resumed:** <time>, session <id>` | `unpark`, when it starts the work |
| Retired | `# Retired:` plus `**Retired:** <time>, <reason>` | `unpark` when the work is done or stale, `park` when a new handoff or a close-out replaces it |

Reasons start with `done:`, `superseded by`, `closed out by` or `stale:`. A tool that reads handoffs can treat any other heading as not live.

Mode is picked at park time from your phrasing ("park to continue" vs "wrap this up"), inferred from the work's state, or asked if ambiguous.

## Compaction hooks

Two hooks control what a session keeps when Claude Code compacts it.

- `hooks/compact-instructions.sh` runs on `PreCompact`, for manual and automatic compaction. It asks the summary to begin with a "Carried notes" section (format below). It says nothing for a subagent's compaction.
- `hooks/compact-handoff.sh` runs on `SessionStart` after a compaction. It prints the session ID, the branch, the worktree and the path of this session's handoff, leaving out any it can't determine. It prints the path only, never the handoff's content, and says nothing for a subagent's compaction.

The section looks like this, where `N` is the number of this compaction:

```markdown
## Carried notes (compaction N)
### Standing instructions
- [cN] "the user's exact words"
### Open
- next step, with its paths, PR numbers and commit SHAs
### Done
- finished step, with the evidence that finished it
### References
- exact path, URL, command or ID that may be needed again, and what it is for
```

The format is meant to survive repeated compactions:

- The hook counts the compactions already in the transcript, so `N` is right even when earlier summaries have no such section.
- Standing instructions are only what you typed, quoted word for word. Earlier ones are copied unchanged with their original `[cN]` tag, and a replaced or withdrawn one stays, marked.
- A step moves from Open to Done only with evidence. Done keeps the ten most recent.

These are instructions to the model writing the summary, so it can still get a line wrong.

A handoff belongs to the session when it is still `Parked:` or `Checkpoint:` and has a `**Session:**` or `**Resumed:**` line with the session's ID. The hook looks in these places and takes the newest filename:

- The vault's parking folder. The vault comes from the last `Park vault:` line that `second-brain` added to a park or unpark prompt in the transcript, and the folder from `Location:` under `## Parking` in the vault's `CLAUDE.md`.
- `.parkinglot/` at the root of the current worktree and of the main checkout, or in the current directory outside a git repo.

`tests/compact-hooks.bats` covers the hooks. `tests/e2e/park-compaction.sh` runs a real `unpark` and `/compact`; it spends model tokens and needs the `second-brain` plugin installed.

## Scripts

Analysis tools for post-hoc session review:

| Script | Description |
|--------|-------------|
| `find-failures.py` | Find tool calls that errored |
| `trace-hooks.py` | Trace hook execution through a session |
| `analyze-routing.py` | Analyze tool-routing suggestions and outcomes |
| `summarize-session.py` | Condense session to key events |
| `identify-skills.py` | Flag patterns that suggest new skills/hooks |

### Usage

```bash
# From plugin directory
./scripts/find-failures.py ~/.claude/projects/my-project/session.jsonl
./scripts/summarize-session.py ~/.claude/projects/my-project/

# JSON output for programmatic use
./scripts/find-failures.py --json ~/.claude/projects/my-project/
```

## Configuration

Parks live in one place:

1. The second-brain vault, when the `second-brain` plugin is configured and the vault's `CLAUDE.md` has a `## Parking` section with a `Location:` (relative to the vault).
2. Otherwise `.parkinglot/` in the project root (gitignored).

Filenames are the same in both: `YYYYMMDDHHMM topic.md`, with `-wrapped` or `-checkpoint` before the extension. `unpark` lists both locations together. Older files without a timestamp prefix still work. There are no park settings, and the `## Handoffs`/`## Parking` lookups in project and user `CLAUDE.md` files are gone. See the `second-brain` README for how the vault is chosen.

The park `destination` and `destination_helper` settings, and the `AGENT_PARK_DESTINATION` and `AGENT_PARK_DESTINATION_HELPER` env vars, were removed. To file parks into a second brain, configure the `second-brain` plugin: parks go to its vault directly.

See [docs/verifying-park.md](docs/verifying-park.md) for how park is tested, including the headless end-to-end script.

## Installation

Requires the [pickled-claude-plugins marketplace](../../README.md#installation). Then:

```bash
/plugin install agent-meta@pickled-claude-plugins
```

## See Also

- `tool-routing` - Tool call suggestions and routing
