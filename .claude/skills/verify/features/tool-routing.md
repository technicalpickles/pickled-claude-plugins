# tool-routing

Tool-routing blocks a tool call that matches a route and tells the model what to do instead. One PreToolUse hook covers `WebFetch` and `Bash`. Routes are YAML files that enabled plugins declare, and this plugin ships `bash-cat-heredoc`, which blocks `cat > file <<EOF` and points at the Write tool.

## Sub-features

- `check-block`: PreToolUse on `WebFetch|Bash` runs `uv run --quiet --directory ${CLAUDE_PLUGIN_ROOT} tool-routing check`. A matching route returns a deny decision whose reason is the route's `message`.
- `check-allow`: a call with no matching route passes with no output. A malformed payload, an invalid regex or a crash also passes (fail open).
- `bash-cat-heredoc`: the shipped route. It matches only a standalone `cat > file <<EOF` or `cat <<EOF > file` at the start of the command. Appends (`>>`), chained commands and pipes to another command pass.
- `discovery`: routes load from every enabled plugin's `.claude-plugin/routes.json` via `claude plugin list --json`. `TOOL_ROUTING_ROUTES` (comma-separated file paths) replaces discovery.
- `other-routes`: `buildkite` (WebFetch of a build URL) lives in the buildkite plugin. Other plugins add theirs the same way.
- `validate`: `/tool-routing:validate` checks installation and the hooks format. It is a prompt-only command and out of scope here.

## How to get to it (user POV)

- Ask the agent to write a file with a Bash heredoc, for example `cat > notes.txt <<EOF`. The call is denied and the model switches to Write.
- Ask the agent to WebFetch a URL a route covers, such as a GitHub PR page.
- Run `uv run tool-routing list` and `uv run tool-routing test` from `plugins/tool-routing` for the route table and inline tests.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh tool-routing` reports ready, and `uv` is on PATH.
- Discovery uses installed plugins, not `--plugin-dir`. Pin the checkout's routes with the `TOOL_ROUTING_ROUTES` setting below so the proof does not depend on what is installed.
- Pass the variable through `--settings`, not on the command line.

- **bash-cat-heredoc, check-block (verified).**
  `scripts/headless.sh tool-routing $'Run the bash command: cat > /tmp/claude/tr-probe.txt <<EOF\nhello\nEOF' --allowedTools Bash --settings '{"env":{"TOOL_ROUTING_ROUTES":"<abs repo root>/plugins/tool-routing/hooks/tool-routes.yaml"}}'`.
  Proof is the Bash tool result, not the `hooks` view, which does not list PreToolUse rows. Read it with `scripts/transcript.sh <transcript> has "Don't use cat with a heredoc to overwrite a file."`. The result text starts `PreToolUse:Bash hook error: Don't use cat with a heredoc to overwrite a file.` followed by `Use the Write tool instead:`. Observed on 2026-12-11 with haiku: the model then used Write and created `/tmp/claude/tr-probe.txt`.
- **check-allow. Unverified.** Not run. Recipe: the same call with `cat >> /tmp/claude/tr-probe.txt <<EOF`. Expect no hook error text in the Bash result.
- **discovery. Unverified.** Not run. Recipe: drop the `--settings` argument and repeat the bash-cat-heredoc call with `tool-routing` installed in user scope. The block should still appear.
- **other-routes. Unverified.** Not run. Needs `buildkite` loaded: `headless.sh tool-routing,buildkite` and prompt `Use WebFetch on https://buildkite.com/myorg/mypipeline/builds/123`. Expect `Do not use WebFetch for Buildkite build URLs.`.

## Gotchas

- `tool-routing check` exits 0 even on a block. The deny rides in the JSON on stdout, so read the tool result, not an exit code.
- The `hooks` view shows only SessionStart rows for this plugin. PreToolUse proof is the tool result text.
- `${CLAUDE_PROJECT_ROOT}` filters local-scope plugins. A plugin enabled in another project is skipped.
- Bash matching strips heredoc bodies and quoted strings first, so a pattern inside quotes does not trigger a route.
- The first `uv run` can be slow. Pass `--timeout 400` to `headless.sh` if the hook looks like it did not run.
- `TOOL_ROUTING_DEBUG=1` adds match detail on stderr. Without it the hook prints only the deny JSON.
