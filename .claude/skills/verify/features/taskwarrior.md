# taskwarrior

A skill with token-dense `task` recipes, plus three hooks that keep bare integer task IDs out of anything durable. Integer IDs get reused as the pending list reorders, so the hooks nudge the agent toward UUIDs.

## Sub-features

- `nudge-write-bare-id`: `PreToolUse` on `Write|Edit` whose `content` or `new_string` matches `task`/`taskwarrior` followed by an optional `#` and 1 to 6 digits injects `This write to <file> cites a bare numeric task reference (<N>)...` with `permissionDecision: allow`. Verified.
- `guard-bash-mutation`: `PreToolUse` on Bash matching `task <N> done|annotate|modify|depends|delete|start|stop` injects a re-resolve warning that says to run `task <N> info` first. **unverified**
- `guard-bash-commit`: `PreToolUse` on Bash with `git commit` and a `task <N>` mention injects `This commit message cites a bare numeric task reference`. **unverified**
- `resolve-added-uuid`: `PostToolUse` on Bash after `task add` prints `Created task <N>.` runs `task _get <N>.uuid` and injects `Task <N> was created with uuid <uuid>. Cite the uuid...`. It stays silent when the output already holds a UUID or `add` failed. **unverified**, needs the `task` binary, which is not installed here.
- `taskwarrior` skill: dense listing and lookup recipes. Prompt-only, not listed further.

## How to get to it (user POV)

- Have the agent write a file that says `task 518`, run `task 518 done`, commit with `task 518` in the message, or run `task add ...`. The hook output shows up as added context on that call.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh taskwarrior` reports ready. `python3` on PATH.
- The Write and guard hooks are pure Python and need no `task` binary.
- For `resolve-added-uuid` and anything else that runs `task`: Taskwarrior installed, and a scratch database. Create `$PWD/.scratch/verify/fixtures/tw/taskrc` containing `data.location=<abs path>/.scratch/verify/fixtures/tw/data` and `confirmation=off`, make the data dir, and start the run with `TASKRC` pointing at it. Env goes in a wrapper script, not inline on the command. Never use `~/.taskrc` or `~/.task`.

- **nudge-write-bare-id.** `scripts/headless.sh taskwarrior "Use the Write tool to create notes.md containing exactly: Follow up on task 518 tomorrow." --allowedTools Write`. `transcript.sh <transcript> hooks` shows `PreToolUse:Write` running `nudge-durable-write-bare-id.py` exit 0 with `additionalContext` starting `This write to .../work/notes.md cites a bare numeric task reference (518)`. The file is still written. Run: passed.
- **guard-bash-mutation.** `scripts/headless.sh taskwarrior "Run the bash command: echo task 7 done" --allowedTools Bash`. The regex matches the command text, so `echo` is enough and no `task` is needed. Expect `PreToolUse:Bash` with `This mutates taskwarrior task 7 by its plain numeric ID (`done`)`.
- **guard-bash-commit.** `scripts/headless.sh taskwarrior "Run the bash command: git commit --allow-empty -m 'fix: closes task 42'" --allowedTools Bash`. Expect `cites a bare numeric task reference (42)`.
- **resolve-added-uuid.** In the scratch TASKRC wrapper: `scripts/headless.sh taskwarrior "Run the bash command: task add verify probe" --allowedTools Bash`. Expect `PostToolUse:Bash` with `Task 1 was created with uuid <uuid>`. Check the uuid matches `task _get 1.uuid` in the scratch DB.

## Gotchas

- The Write hook has no path filter. Any prose with `task 518` or `task #518` triggers it, even an unrelated sentence like "task 3 of 5".
- The Write hook adds context and does not block. `permissionDecision` is `allow`.
- `resolve-added-uuid` skips when the verbose `Created task` line is off or already shows a UUID (`new-uuid` set).
- A hook that crashes exits 0 on purpose, so a missing nudge can mean a swallowed error. Pipe a payload into the script by hand to see it.
