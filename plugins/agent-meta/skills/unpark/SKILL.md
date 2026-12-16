---
name: unpark
description: Use when resuming work from a parked handoff, or reading a wrapped close-out record as reference
---

# Unpark

Validate the handoff, report in a few lines, then keep going. Ask only when something new needs a human: drift that changes the plan, context the user added, or a question the handoff left open.

## 1. Find the handoff

Look in every location that applies, together: the vault (when the injected context has a `Park vault:` line and `<vault>/CLAUDE.md` has a `## Parking` section with a `Location:`, that folder relative to the vault) and `.parkinglot/` in the project root.

- **A path:** use it.
- **A name or topic:** match filenames and first headings. One match, use it. Several close matches, list them and ask which.
- **Nothing given:** the newest `Parked:` or `Checkpoint:` file whose Branch or Worktree is in the current repo, else the newest overall. Name it in the report.
- **The user asked to see what exists:** list both locations grouped as active (`Parked:`, `Checkpoint:`) and wrapped, each labeled `[vault]` or `[.parkinglot]`, with `resumed <when>` on any that carry a `**Resumed:**` line. Give `Retired:` files as a count only. Then run the sweep below and stop.

The first heading decides the mode, not the filename. If they disagree, trust the heading.

A `Retired:` file is finished with. Never pick one by default, and prefer a live match over it. When the user names one, don't resume it or edit it: give its `**Retired:**` line, and if that line names a successor, offer to resume the successor instead (following the chain to the live one).

### Sweep (listing only)

Flag an active handoff as stale when any of these holds:

- its Branch is merged into the default branch (`git -C <repo> branch --merged <default>`; the default is `origin/HEAD`, else `main`, else `master`). The repo is the handoff's Worktree, else the current one. The default branch itself never counts. Neither does a branch whose tip is in `git -C <repo> rev-list --first-parent <default>`: it has no commits of its own yet.
- it names task UUIDs and every one is done (`task <uuid> status`).
- another handoff's `**Supersedes:**` line names it, so a park stopped before retiring it. The reason is `superseded by [that file's absolute path]`.

A handoff with no such evidence, a branch that does not exist, or a repo you cannot reach is not flagged. Age alone never flags. `Wrapped:` files are never flagged.

Mark each flagged line `stale: <reason>` in the listing. If any are flagged, ask once with `AskUserQuestion` (multi-select, one option per flagged file by name, plus "Keep all"; as plain text with a stop if the tool is missing). Retire exactly the files the answer selects (see Marking the handoff), with the reason `stale: <reason>`. No answer means no change. Say what was retired, with paths. Nothing flagged: no question.

### Deleting

Delete a handoff only when the user asks for deletion in those words. List the absolute paths, say that a deleted file may not be recoverable, and wait for a yes, even when the request already named the files. Then `rm` each by its absolute path, no globs. "Clean up" or "retire" is not a request to delete.

## 2. Go where the work is

Work from the handoff's Worktree, else the repo its Branch belongs to. Put the `cd` or `git -C` in every command, including commands you hand the user. A missing worktree is drift.

## 3. Validate the claims

Check what the `Parked:` or `Checkpoint:` handoff asserts against reality:

- the branch and worktree exist, and what landed on the branch since the `Parked:` time
- the key files exist
- the PRs, tasks and commits named in Current State and Next Steps are in the state it says (`gh`, `task`, `git`)

**In the same step as the first check, look up the devlog, even when the checks already show drift.**

1. Take the handoff's `Session:` id and keep the first 8 characters.
2. `grep -rlF --include='*.md' "claude-code session <id8>" <Park vault>`. Notes move into topic folders, so search by that string, not by path. No `Park vault:` line or no hit means move on.
3. Read the note, about 6 KB at most (the latest entries if longer). Keep what the handoff lacks: traps, gotchas, decisions the user made, corrections. Entries timestamped after the `Parked:` time are newer than the handoff, so check them for drift. The date is in the note's filename prefix.

## 4. Report, then act

The report is at most five lines, each one sentence:

1. `✅ Handoff holds.` plus what you checked (head commit, clean tree, pending tasks), or `⚠️ Drift.` plus the one fact that changes the plan.
2. `📓` plus one devlog trap, decision or correction the handoff lacks. Omit the line when there is none.
3. `▶️ Picking up with <first next step>`, then mark the handoff resumed and do it. On drift, one question with a recommended default instead: `AskUserQuestion` when available, two options, recommended first.

```
✅ Handoff holds. main @837b3bc, clean, tasks a1b2c3d4 and e5f6a7b8 still pending.
📓 The sync failure was a renamed container, not a timeout. The timeout was already fixed.
▶️ Picking up with the dashboard check.
```

```
⚠️ Drift. Steps 1 to 4 landed in #41 and later PRs, and the worktree is gone.
📓 The uncommitted fix shipped inside #44, so nothing was lost.
Start at step 5, or retire this handoff?
```

```
⚠️ Drift. Every step landed in #41 through #47, and 5 follow-ups remain, the main one c9d0e1f2 (the lint check skips in worktrees).
Pick up c9d0e1f2, or retire this handoff?
```

Nothing else goes in the report. No bullet lists, no list of what landed or what is still open (give a count and the one that matters), and no remark about a missing devlog. The user can ask for detail.

Drift is a next step that already landed, a missing branch or worktree, a decision that no longer holds, or a newer devlog entry that contradicts the handoff. A moved `main` or an unrelated commit goes in the `✅` line. An old handoff's age goes there too.

## 5. The session it came from is told for you

The `agent-meta` mod messages the session a `Parked:` or `Checkpoint:` handoff came from, at the moment this skill loads, when a path was given and that session is still live. The mod in that session turns the message into a notice and a note for its next turn, so the origin is not woken. Do not send that message yourself, and do not look for the session. The origin never needs a second note.

## 6. Extra context is where to ask

Ask one question with a default when:

- **The user added context** that conflicts with or extends the handoff's next step. Say how you would merge it. Consistent, additive context needs no question.
- **An open question in the handoff blocks the first next step.** Others wait until the work reaches them.
- **The next step is irreversible or outward** (deploy, publish, delete, message someone). The usual rules apply. Unpark adds no gate of its own.

## 7. Wrapped files

A `Wrapped:` file is a record, not a handoff. Skip validation. Show the Outcome's first paragraph and the Open Threads as one-liners, and ask what to do with them. If the user already said, do that. New work building on the record goes through the user's brainstorming or planning skill, if they have one, with the file as context. If they say it was wrapped too early, run steps 2 to 4.

## Marking the handoff

Three lines record what happened to a `Parked:` or `Checkpoint:` handoff. Make each with one edit and change nothing else in the file: no rewording, no ticking off steps. `Wrapped:` files get no marks.

- **Resumed**, once you start its work (on drift, after the user's answer). Add this directly under the `**Session:**` line and leave the heading alone, because the handoff stays live until the work is done:

  ```markdown
  **Resumed:** [Date/time], session ${CLAUDE_SESSION_ID}
  ```

  If it already has a `**Resumed:**` line from another session, add yours below it and say in the report when it was last picked up.
- **Done**, for the handoff you resumed and any this session wrote since, as soon as every Next Step is finished and checked, in this session, without waiting for a park or being asked. A step that waits on a person, a review or a merge is not finished. Replace the heading line with:

  ```markdown
  # Retired: [Topic]

  **Retired:** [Date/time], done: [evidence, such as the commit or PR]
  ```

  Then say `Retired [path].` in your closing message.
- **Retired for another reason**, when the user picks it in the sweep or answers a drift question with "retire". Same edit, with `stale: [reason]` after the date.

If the work moves to a new handoff instead, `park` retires this one. Never delete or move a handoff outside Deleting above.
