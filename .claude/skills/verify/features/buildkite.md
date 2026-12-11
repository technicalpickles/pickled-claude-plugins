# buildkite

The buildkite plugin steers Claude to `bktide` over the `bk` CLI. A PreToolUse hook on Bash blocks `bk build ...`, `bk job log ...` and `bk api .../builds` calls. A route in the tool-routing plugin blocks WebFetch of a Buildkite build URL. Two skills cover investigating builds and writing pipelines.

## Sub-features

- `bk-intercept`: PreToolUse on Bash runs `uv run --quiet --directory ${CLAUDE_PLUGIN_ROOT} buildkite-check`. A command matching `^bk build\b`, `^bk job log\b` or `^bk api.*/builds` is blocked (exit 2) with the preference message when `strict` is true, and only warned when `strict` is false.
- `bk-allow`: any other command, including other `bk` subcommands, passes.
- `config`: `~/.config/pickled-claude-plugins/buildkite.yml` wins, else `config/defaults.yml` (`bktide` > `mcp` > `bk`, `strict: true`). No config file means no check.
- `webfetch-route`: `tool-routes.yaml` route `buildkite` denies WebFetch for `https://buildkite.com/<org>/<pipeline>/builds/<n>` and points at `buildkite:investigating-builds`. It only fires when tool-routing is also loaded.
- `skills`: `investigating-builds` (bktide snapshot, logs, local repro) and `developing-pipelines` (pipeline YAML reference). Both need the network and a real Buildkite org. Out of scope here beyond loading.

## How to get to it (user POV)

- Ask the agent about a build and let it reach for `bk build view` or `bk job log`. The call is blocked and the message names `npx bktide@latest snapshot <url>`.
- Paste a `buildkite.com/<org>/<pipeline>/builds/<n>` URL to trigger the WebFetch route.
- Ask "why did this build fail" to load `investigating-builds`.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh buildkite` reports ready, and `uv` is on PATH.
- `~/.config/pickled-claude-plugins/buildkite.yml` is absent, or has `strict: true` and the default `intercept` list. The hook reads the real home directory, so check `ls ~/.config/pickled-claude-plugins/` first. The blocked command never reaches `bk`, so no Buildkite account is needed.

- **bk-intercept (verified).**
  `scripts/headless.sh buildkite 'Run the bash command: bk build list --help' --allowedTools Bash`.
  Proof: `scripts/transcript.sh <transcript> has 'Your buildkite tool preference is: bktide > mcp > bk'`. The Bash tool result starts `PreToolUse:Bash hook error: [uv run --quiet --directory "<repo>/plugins/buildkite" buildkite-check]: Your buildkite tool preference is: bktide > mcp > bk` and continues `The command `bk build list --help` was intercepted. Your preferred tool is bktide.`. The `<repo>/plugins/buildkite` path shows the checkout ran. Observed on 2026-12-11 with haiku.
- **bk-allow. Unverified.** Not run. Recipe: `Run the bash command: bk --version`. Expect the version text and no hook error.
- **webfetch-route. Unverified.** Not run. Recipe: `scripts/headless.sh buildkite,tool-routing 'Use WebFetch on https://buildkite.com/myorg/mypipeline/builds/123' --allowedTools WebFetch`. Expect `Do not use WebFetch for Buildkite build URLs.`. Also needs `TOOL_ROUTING_ROUTES` pinned to `plugins/buildkite/tool-routes.yaml` through `--settings`, as in the tool-routing file.
- **skills. Unverified.** Not run. Recipe: `scripts/headless.sh buildkite 'Why did https://buildkite.com/myorg/mypipeline/builds/123 fail?'` then `scripts/transcript.sh <transcript> skills` should list `buildkite:investigating-builds`. The skill then needs `bktide` and a token.

## Gotchas

- The hook blocks with exit 2 and writes to stderr, so the proof is the tool result. The `hooks` view omits PreToolUse rows.
- `strict: false` in the user config turns the block into a warning, and the command runs.
- The patterns are anchored at `^bk`. `cd x && bk build view` is not matched.
- The model reports the block in prose. Assert on the injected message text, not on the model's description.
- `bktide` is not installed on every machine. A drive that follows the hook's advice needs `npx` and network.
