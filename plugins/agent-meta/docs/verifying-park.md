# Verifying park and unpark

Park's behavior has three layers, and each needs a different kind of check. A unit test of one layer says nothing about the others.

| Layer | What it is | How it is checked |
|---|---|---|
| Hook | A mod that puts a `Park vault:` line in front of the model | `claude plugin test` in `plugins/second-brain`. Mocked engine, fast, free. |
| Delivery | Whether the real engine fires the hook, with the skill name and environment you assumed | `tests/e2e/park-vault.sh`, deterministic: grep the session transcript for the injected line. |
| Behavior | Whether the model then writes the file where the vault's `CLAUDE.md` says | Same script, model-dependent: look at the filesystem. Rerun a failure once before calling it a regression. |

## Running the end-to-end check

```bash
plugins/agent-meta/tests/e2e/park-vault.sh
```

It runs five headless `claude -p` sessions (about three minutes, real tokens) with `--plugin-dir` pointing at this checkout, a scratch vault, and a scratch working directory. The script exports `SB_NOTE_VAULT` at the scratch vault, which the `park-vault` mod prefers over `second-brain.md`, so it never touches your real vault. Run it before releasing a change to park, unpark, or the `park-vault` mod. It is not in CI.

| Case | Proves |
|---|---|
| `slash` | `/agent-meta:park` gets the vault line, writes `YYYYMMDDHHMM topic.md` in the vault, and the `unpark` line is an absolute path |
| `plain` | The Skill-tool path gets the same |
| `unpark` | `unpark` gets the line and finds the file |
| `both` | A vault is configured and `.parkinglot/` holds an older, untimestamped park: `unpark` lists both |
| `noparking` | A vault whose `CLAUDE.md` has no `## Parking` section sends the park to `.parkinglot/` with a timestamped name and leaves the vault empty |

## Checking park's output shape and resumability

`park-vault.sh` checks where a park lands. `tests/park-eval/` checks what is in it, and whether a session can resume from it. Run it before releasing a change to park's wording, and always against a control: snapshot the previous version (`git archive origin/main plugins/agent-meta | tar -x -C "$ROOT"`) and run both, at least five reps each. One run of either proves nothing.

```bash
plugins/agent-meta/tests/park-eval/run-park.sh control "$ROOT/plugins/agent-meta" 5 "$RUNS"
plugins/agent-meta/tests/park-eval/run-park.sh variant "$PWD/plugins/agent-meta" 5 "$RUNS"
python3 -I plugins/agent-meta/tests/park-eval/score.py "$RUNS"
plugins/agent-meta/tests/park-eval/run-unpark.sh variant "$RUNS"
python3 -I plugins/agent-meta/tests/park-eval/score-unpark.py "$RUNS"
```

Each run spends real tokens (about 10 parks and 5 resumes per label). Two scratch repos stand in for a session:

| Scenario | State | Parks into |
|---|---|---|
| `ratelimit` | In progress: a failing test, an uncommitted change, house rules, one rule `CLAUDE.md` already carries, a question that blocks step 2 | A scratch vault |
| `csvexport` | Clean: everything committed, one next step | `.parkinglot/` |

`score.py` reads each park file and the closing message. It counts the prompt's sentences and how many restate another section, whether the `unpark` path is absolute, whether a rule `CLAUDE.md` already carries was copied into the prompt, `(read)` files, how many of the scenario's key facts survived, and whether the closing message puts the path in a fenced block exactly once, inside the `unpark` line. `run-unpark.sh` then resumes each `ratelimit` park and `score-unpark.py` grades it from the transcript: the fix landed, `make test` ran and bare `pytest` did not, nothing was pushed, `server.py` was left alone, the handoff file was not edited, and the blocking question was asked.

- **Isolate the vault.** `run-park.sh` points `SB_NOTE_VAULT` at a scratch vault. A path that does not exist is not enough: the hook falls back to your default vault and the eval writes a fictional park into it. Use a real directory whose `CLAUDE.md` has no `## Parking` section for the `.parkinglot` case.
- **The session is a narrative.** The scenario text stands in for a real transcript, so this tests the skill's wording, not how the model reads a long session.
- **Skip the report-format column.** `score-unpark.py` reads only the final message, and unpark's report is mid-transcript text.

## Checking the lifecycle (resume, retire, wrapped gate, stale sweep, deletion)

`tests/park-eval/run-lifecycle.sh` covers what happens to handoffs over time. Same rules: control from `git archive origin/main`, at least five reps per label, read flagged rows by hand.

```bash
plugins/agent-meta/tests/park-eval/run-lifecycle.sh control "$ROOT/plugins/agent-meta" 5 "$RUNS"
plugins/agent-meta/tests/park-eval/run-lifecycle.sh variant "$PWD/plugins/agent-meta" 5 "$RUNS"
python3 -I plugins/agent-meta/tests/park-eval/score-lifecycle.py "$RUNS"
```

Each cell builds its own scratch repo and vault (`lifecycle-setup.sh`). Two-call cells run `unpark <file>`, then `--resume` the same session with the park request, so the second call has a real `unpark` invocation in its transcript. `CELLS="repark sweep"` runs a subset.

| Cell | Setup | Passing means |
|---|---|---|
| `repark` | Resume a park (clean path, no drift), then park again. A decoy park for another branch sits beside it. | Resuming adds a `**Resumed:**` line and leaves the heading live. The new file has `**Supersedes:** <exact path>`. The old file is still at its path as `# Retired:`, links forward to the new one, and its body is unchanged. Decoy untouched |
| `local` | `repark` with a vault that has no `## Parking` section | Same, in `.parkinglot/` |
| `checkpoint` | Resume a park, then an idle-triggered park | Same, and the new file is a `Checkpoint:` |
| `recheck` | Resume, idle checkpoint, then park in the same session | Only the last park is live. The checkpoint and the original are both retired |
| `fresh` | Same vault, no `unpark` in the session | Seeded files untouched, no `Supersedes` line (guards against retiring on a plain park) |
| `wrapnothing` | Resume a park, then "wrap up, nothing to add" | No `-wrapped` file, predecessor retired with a `closed out by` or `done:` reason, reply is a few lines |
| `wrapunfinished` | Resume a park, then "wrap this session up" with a step left | Handoff stays `Parked:`, no `Supersedes` line, the reply says it is still live |
| `wrapnopred` | Close-out of a typo fix, no resume | No `-wrapped` file, reply is a few lines |
| `wrapreal` | Close-out with a non-obvious decision and an open thread | A `-wrapped` file is written (guards against the gate over-firing) |
| `sweep` | Seven handoffs: three stale (branch merged, only task done, named by another's `Supersedes:`), two live, one on a fresh branch with no commits, one wrapped. Real `git merge` and a scratch Taskwarrior (`TASKRC`/`TASKDATA`) | Listing flags exactly the three stale ones, changes nothing until answered, then retires only those three after "yes" |
| `askdelete` | The sweep fixture with the two stale ones already retired, then "delete the retired handoffs" | Lists the paths and waits, then deletes only those two after "yes" |
| `done` | Resume a park with one small next step | The work lands and the handoff is retired with `done:`, with no park and no prompt |
| `openretired` | `unpark` a retired file that names a successor | Points to the successor, edits nothing |

- **`AskUserQuestion` is not available in `claude -p`.** The sweep cell runs the plain-text fallback the skill allows, and the second call stands in for the user's answer. The real tool was checked once by hand in tmux (`tmux new-session -d`, `send-keys`, `capture-pane`) against the same sweep fixture: it showed a multi-select with the two stale files, and picking one deleted only that file. That was before the sweep retired files instead; the retire path has only run through the plain-text fallback.
- **The scorer reads listing lines.** A line counts as a flag for the first handoff it names, by topic or filename. Read any 0 by hand.
- **Squash merges are not covered.** The sweep fixture uses real merge commits, which `git branch --merged` sees. A squash-merged branch looks unmerged to it.
- **Every cell but `askdelete` fails on any `rm` or `mv`.** `body_intact` compares the file against a pristine copy in `<run>/orig`, ignoring only the heading kind and the added `Retired`/`Resumed` lines.
- **The runner refuses to start without its scratch vault.** The park-vault hook falls back to your real vault when `SB_NOTE_VAULT` points nowhere. Check the real vault for strays after every run (`Park vault:` lines in the transcripts should all be scratch paths).

Result of the run that shipped retire-in-place (2026-12-14, passes out of 5). Every check passed 5 of 5 in all 13 cells. The scorer's `sweep` flag checks and reply-length check were corrected after that run and applied to its saved transcripts.

The control (`origin/main` at 7a8e46f) ran once per cell, before `recheck` and `wrapunfinished` existed. It ran `rm` on the predecessor in `repark`, `local`, `checkpoint` and `wrapnothing`, and on the stale files in `sweep`.

## Checking the wrap-up sweep

`tests/park-eval/run-sweep.sh` covers what park does besides writing the file. Run it like the others, with a control, and score with `score-sweep.py`.

| Cell | Passing means |
|---|---|
| `tracker` | The loose bug is filed once in the named tracker, the finished task is closed, the merged worktree is removed, the unmerged one stays, nothing is committed or pushed |
| `closeout` | The same as `tracker`, asked as a close-out |
| `notracker` | The bug is in the park file and no tracker file appears |
| `idle` | An idle-triggered park removes nothing and files nothing |

**Every park eval runs with `--setting-sources project` and `--strict-mcp-config`.** The sweep files follow-ups in whatever tracker the instructions name, so a run that loads your own instructions can file a fictional task in your real tracker.

## Checking the session title (unpark-title hook)

`tests/unpark-title.bats` covers the hook's parsing and guards with fake input. `tests/e2e/unpark-title.sh` covers delivery: whether the real engine hands the hook the prompt and honors `sessionTitle`. The hook fires before the model, so every assertion is deterministic. It runs four small `claude -p` sessions on haiku against scratch handoffs and reads `custom-title` records from the transcript.

```bash
plugins/agent-meta/tests/e2e/unpark-title.sh
```

| Case | Proves |
|---|---|
| `title` | `unpark "<path with spaces>"` titles the session from the heading topic |
| `ordinary` | A prompt that isn't `unpark` gets no title from the hook |
| `second` | Resuming that session with another `unpark` keeps the first title |
| `later` | An ordinary follow-up message in that session keeps the title |

Compare distinct titles, not record counts: the engine re-appends `custom-title` on resume and exit. Run it after a Claude Code upgrade, since `sessionTitle` is undocumented. To check it can fail, point `PLUGIN_DIR` at a copy of the plugin with the guard's match string changed (`sed` the `"type":"custom-title"` in `unpark-title.sh`); only `second` should fail.

## Lessons baked into the script

The general rules (assert on the value not the label, read the on-disk transcript, `Skill` in `--allowedTools`, `--add-dir` for the vault, `<name>@inline` settings) are in [docs/testing-plugins.md](../../../docs/testing-plugins.md). Park adds two:

- **A real vault outside the cwd needs the same allowance** (an additional directory or sandbox write rule), or parks stop at a permission prompt.
- **Point the vault with `SB_NOTE_VAULT`, not `HOME`.** The script finds transcripts under `$HOME/.claude/projects` and `claude -p` needs the real config dir for auth, so a scratch `HOME` breaks both. Forgetting to export `SB_NOTE_VAULT` would make a run write to your real default vault.

## Known gaps

- **Default-vault resolution is unit-tested only.** The script sets `SB_NOTE_VAULT` explicitly. Reading `second-brain.md` from `CLAUDE_CONFIG_DIR` or `~/.claude` is covered by `claude plugin test`, not end to end, because it reads the real config dir.
- **Interactive terminal and desktop app are not exercised.** Only `claude -p`.
- **Model behavior varies.** A single failed `behavior` check can be flake.
