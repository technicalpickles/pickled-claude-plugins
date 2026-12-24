# woodpecker

Skills and a helper for investigating and authoring Woodpecker CI pipelines. The engine-dependent pieces are a `PostToolUse` hook that points Claude at the two skills once per session, and a tool route that blocks WebFetch on pipeline URLs.

## Sub-features

- `pointer-config`: the first `Bash`, `Read`, `Edit`, `MultiEdit` or `Write` call whose payload `cwd` is at or below a dir with `.woodpecker.yml`, `.woodpecker.yaml` or `.woodpecker/` injects `This project builds with Woodpecker CI. ...` naming `woodpecker:woodpecker-investigating-pipelines` and `woodpecker:woodpecker-authoring-pipelines`. Once per session. **unverified** (see Gotchas)
- `pointer-mention`: with no config above cwd, a tool call whose input or output matches `.woodpecker.yml`, `.woodpecker/`, `ci/woodpecker/`, `woodpecker-cli` or `/repos/<id>/pipeline/<n>` injects `That tool call touched Woodpecker CI. ...`. Verified.
- `route-pipeline-url`: the route `woodpecker-pipeline` blocks WebFetch on `https?://<host>/repos/<id>/pipeline/<n>` and points at the investigating skill. Needs `tool-routing` loaded. **unverified**
- `snapshot`: `scripts/woodpecker-snapshot` prints `State: <state>` plus step states and a failed step's log tail. Needs `woodpecker-cli` logged in to a server. **unverified**, `woodpecker-cli` is not installed here.

## How to get to it (user POV)

- Work in a repo with a Woodpecker config, or touch one from another directory. The pointer shows up after the first tool call.
- Paste a Woodpecker pipeline URL and ask why it failed. The route blocks WebFetch.
- Invoke `woodpecker:woodpecker-investigating-pipelines` or `woodpecker:woodpecker-authoring-pipelines`.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh woodpecker` reports ready. `jq` on PATH.
- Scratch repo: `.scratch/verify/fixtures/wp-proj/` with `git init` and a `.woodpecker.yml`:

```yaml
steps:
  - name: hi
    image: alpine
    commands:
      - echo hi
```

- For the route: also load `tool-routing`.
- For the snapshot: `woodpecker-cli` logged in to a server you may query. Do not point it at real servers' secrets.

- **pointer-mention.** `scripts/headless.sh woodpecker "Run the bash command: cd $PWD/.scratch/verify/fixtures/wp-proj && ls -a" --allowedTools Bash` (`VERIFY_MAX_TURNS=4`). `transcript.sh <transcript> hooks` shows `PostToolUse:Bash` `woodpecker-pointer.sh` exit 0 and stdout starting `{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"That tool call touched Woodpecker CI. To find out what a pipeline did...`. The listing output contains `.woodpecker.yml`, which is what matched. Run: passed.
- **pointer-config.** Needs the payload `cwd` inside the project. In the pointer-mention run the hook took the mention path even though the command had `cd`'d into the fixture, so the payload cwd did not follow that `cd` there. headless.sh fixes cwd to its own work dir. Use `scripts/tmux.sh start wp woodpecker`, `cd` into the fixture, then run `ls` with a command whose output does not name the config (`pwd`), and read the transcript for `This project builds with Woodpecker CI.`.
- **route-pipeline-url.** `scripts/headless.sh woodpecker,tool-routing "Fetch https://ci.example.com/repos/3/pipeline/42 with WebFetch." --allowedTools WebFetch`. Expect `has 'Do not use WebFetch for Woodpecker pipeline URLs'`.

## Gotchas

- `pointer-config` and `pointer-mention` share a once-per-session marker under `${TMPDIR:-/tmp}/woodpecker-plugin-pointer/<session>`. Only the first firing in a session shows.
- headless.sh work dirs sit inside this repo, which has no Woodpecker config, so headless runs reach only the mention path. The config path needs a cwd inside the fixture.
- Evidence from the run: after `cd <fixture> && ls -a` the hook said `touched Woodpecker CI`, not `This project builds with Woodpecker CI`. Check cwd-follows-cd before relying on it.
- The mention match scans tool input and output, so a Read of any file that mentions `woodpecker-cli` also triggers it.
- No `SessionStart` hook exists on purpose: it never sees a later `cd`.
