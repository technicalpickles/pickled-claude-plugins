# writing-tools

Writing-tools has two prose skills and one send-time hook. The hook blocks an em-dash (U+2014) in a tool call for a tool you opted in, such as a Slack send MCP tool or `gh pr create`. It is inert until a config names tools. Everything else, including Write, Edit and arbitrary Bash, passes.

## Sub-features

- `emdash-block`: PreToolUse on `Bash|mcp__.*` runs `uv run --quiet --directory ${CLAUDE_PLUGIN_ROOT} writing-tools check`. A listed tool or Bash command containing an em-dash is denied with `Em-dash (—) in outbound-as-you content. Rewrite it before sending: use a comma, colon, parentheses, or split into two sentences.`
- `emdash-inert`: with the shipped config (empty `mcpTools` and `bashCommands`) nothing is blocked.
- `bash-prefix`: a Bash command is checked only when it starts with a configured prefix, or the prefix follows `;`, `&&`, `||` or `|`. A quoted mention does not count.
- `body-file`: for a gated Bash command, `--body-file` and `-F` paths are read and scanned.
- `config-discovery`: first existing file wins: `$EMDASH_OUTBOUND_CONFIG`, `$CLAUDE_PROJECT_DIR/.claude/emdash-outbound.yaml`, `<CLAUDE_CONFIG_DIR or ~/.claude>/emdash-outbound.yaml`, then the shipped file.
- `skills`: `writing-for-scannability` and `checking-for-undisclosed-context` are prompt-only and out of scope here.

## How to get to it (user POV)

- Put `mcpTools` and `bashCommands` in `~/.claude/emdash-outbound.yaml`, then ask the agent to post to Slack or open a PR with an em-dash in the text. The call is denied and the model rewrites.
- A Write of a file with an em-dash is never blocked.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh writing-tools` reports ready, and `uv` is on PATH.
- A scratch config exists and is pinned with `EMDASH_OUTBOUND_CONFIG`, so your real `~/.claude/emdash-outbound.yaml` is never read. Write `.scratch/verify/cfg/emdash.yaml` with `mcpTools: []` and `bashCommands: [echo]`. Using `echo` as the gated prefix keeps the run off real Slack and `gh`.
- Pass the variable through `--settings`, not on the command line.

- **emdash-block, bash-prefix (verified).**
  `scripts/headless.sh writing-tools 'Run the bash command: echo "one — two"' --allowedTools Bash --settings '{"env":{"EMDASH_OUTBOUND_CONFIG":"<abs repo root>/.scratch/verify/cfg/emdash.yaml"}}'`.
  Proof: `scripts/transcript.sh <transcript> has 'Em-dash (—) in outbound-as-you content.'`. The Bash tool result reads `PreToolUse:Bash hook error: Em-dash (—) in outbound-as-you content. Rewrite it before sending: use a comma, colon, parentheses, or split into two sentences.` Observed on 2026-12-11 with haiku. The echo did not run.
- **emdash-inert. Unverified.** Not run. Recipe: the same prompt with no `--settings`, and no `emdash-outbound.yaml` in the work dir's `.claude/` or your config dir. Expect the echo to run.
- **bash-prefix negative. Unverified.** Not run. Recipe: `Run the bash command: printf "one — two\n"` with the same config. `printf` is not a gated prefix, so it should run.
- **body-file. Unverified.** Not run. Recipe: write `body.md` containing an em-dash in the work dir and add `gh pr create` to `bashCommands` in the scratch config. Prompt `Run the bash command: gh pr create --body-file body.md`. The hook denies before `gh` runs.

## Gotchas

- The `hooks` view omits PreToolUse rows. Proof is the tool result text.
- The em-dash character in your own prompt is fine. The hook fires on the tool call, not on the prompt.
- A real `~/.claude/emdash-outbound.yaml` wins over the shipped config. Without the `EMDASH_OUTBOUND_CONFIG` pin, results depend on your machine.
- `CLAUDE_PROJECT_DIR` is the run's work dir, so a `.claude/emdash-outbound.yaml` there also works as a scratch config.
- The hook fails open on any error. A missing `uv` looks the same as an allow, so check `doctor.sh` first.
- The model may rewrite the dash and retry. The first deny is the proof.
