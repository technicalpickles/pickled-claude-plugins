# tailscale

A PreToolUse hook on the `Skill` tool watches for `crit:crit`. When the model is about to load crit, the hook injects a reminder to resolve the tailnet URL with the plugin's `resolve-tailnet-url.sh` instead of re-deriving it from `tailscale status --json`. The hook only adds context. It never blocks or rewrites. Two reference skills cover the CLI and exposure patterns.

## Sub-features

- `nudge-on-crit`: `PreToolUse` on `Skill` with `skill == "crit:crit"` injects `additionalContext` starting `Before launching crit with a Tailscale --public-url, resolve the URL with`.
- `nudge-quiet`: any other skill, any other tool, or an unparseable payload produces no output and exit 0.
- `resolve-url-helper`: `scripts/resolve-tailnet-url.sh <port> [path]` prints `http://<Self.DNSName without trailing dot>:<port>/<path>`, or exits 1 with nothing on stdout when tailscale is missing or `BackendState` is not `Running`. **unverified**: needs a real connected tailnet node.
- `skills`: `tailscale-cli` and `tailscale-serve-patterns` are prompt-only reference skills. Not covered here.

## How to get to it (user POV)

- Ask Claude to review something with crit. The model calls the `crit:crit` skill, and the hook fires just before it loads.
- Run `${CLAUDE_PLUGIN_ROOT}/scripts/resolve-tailnet-url.sh 8080` by hand to see the helper alone.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh tailscale` reports ready.
- The hook matches the exact skill name `crit:crit`, so a crit plugin must load. This repo has no crit plugin. Use a scratch stand-in and pass it as an extra `--plugin-dir`:

```bash
S=$PWD/.scratch/verify/stand-ins/crit
mkdir -p $S/.claude-plugin $S/skills/crit
echo '{"name":"crit","version":"0.0.0","description":"scratch stand-in for crit"}' > $S/.claude-plugin/plugin.json
printf -- '---\nname: crit\ndescription: Stand-in for crit. Use when asked to review with crit.\n---\nReply with the single word STANDIN.\n' > $S/skills/crit/SKILL.md
```

- No `tailscale` binary is needed for the hook. `resolve-url-helper` needs one and a `Running` backend, so it stays unverified on machines without it.

- **nudge-on-crit (verified).**

  ```bash
  scripts/headless.sh tailscale 'Invoke the crit:crit skill, then reply with its output.' --plugin-dir $S --allowedTools Skill
  scripts/transcript.sh <TRANSCRIPT> hooks    # PreToolUse  PreToolUse:Skill  hook_success exit=0 ... nudge-tailscale-on-crit.py
  scripts/transcript.sh <TRANSCRIPT> skills   # crit:crit
  scripts/transcript.sh <TRANSCRIPT> has 'resolve-tailnet-url.sh'
  ```

  Observed: a `PreToolUse:Skill` row for `nudge-tailscale-on-crit.py` with exit 0 and stdout `{"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": "Before launching crit with a Tailscale --public-url, resolve the URL with ...`, a following `hook_additional_context` row with the same text, `skills` printing `crit:crit`, and the assistant text `STANDIN`.
- **nudge-quiet.** `scripts/headless.sh tailscale 'Reply with the single word OK.'`. `hooks` shows no `nudge-tailscale-on-crit.py` row. Not run.
- **resolve-url-helper.** Run `plugins/tailscale/scripts/resolve-tailnet-url.sh 8080 foo` unsandboxed on a connected node. Expect `http://<host>.<tailnet>.ts.net:8080/foo`. With tailscale stopped, expect exit 1 and an empty stdout. Not run.

## Gotchas

- The hook matches `crit:crit` exactly. A bare `crit` skill name does not trigger it, so the stand-in plugin must be named `crit` with a skill named `crit`.
- A silent exit leaves no hook record. A missing row for `nudge-quiet` is the pass, so check the other hooks' rows appear to confirm the transcript is intact.
- Reading tailscaled status needs the sandbox bypass. `claude` runs need it anyway.
- Installed plugins (second-brain, superpowers, pstack and others) also fire their SessionStart hooks in these runs. Filter `hooks` by `nudge-tailscale`.
