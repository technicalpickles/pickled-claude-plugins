# actually-lsp

A `SessionStart` hook detects the project's ecosystems (TypeScript via `package.json` plus a `.ts`/`.tsx` file, Rust via `Cargo.toml`, Ruby via `Gemfile`) and injects a nudge or activation context so Claude uses LSP tools instead of grep. It also writes `.claude/actually-lsp.json` in the project. Two skills, `/actually-lsp-doctor` and `/actually-lsp-ignore`, fix or silence a nudge.

## Sub-features

- `nudge-no-plugin`: ecosystem detected, the official LSP plugin (`typescript-lsp`, `rust-analyzer-lsp`, `ruby-lsp` from `claude-plugins-official`) not enabled. Injects `[actually-lsp] Detected typescript. Recommended LSP plugin: typescript-lsp@claude-plugins-official.` and a line pointing at `/actually-lsp-doctor` and `/actually-lsp-ignore typescript`.
- `nudge-not-runnable`: plugin enabled but the server binary is missing or fails the `documentSymbol` probe. Injects `[actually-lsp] <eco> LSP plugin installed but env not ready ...`.
- `activate-ready`: plugin enabled, binary present, probe passes. Injects the matching `activation/<eco>.md`.
- `dismissed`: after `/actually-lsp-ignore <eco>` the hook injects nothing for it.
- `state-file`: every run writes `<project>/.claude/actually-lsp.json` with `state` and `readiness_source`.
- `no-ecosystem`: a project with no marker produces no output and no state file.
- `doctor` and `ignore` skills: they read and write the state file. Not covered here.

## How to get to it (user POV)

- Open Claude Code in a project that has `package.json` and a `.ts` file, `Cargo.toml`, or a `Gemfile`. The nudge arrives with the session start context.
- `/actually-lsp-doctor [fix] [rust|typescript|ruby]` and `/actually-lsp-ignore [ecosystem]`.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh actually-lsp` reports ready.
- The hook reads `CLAUDE_PROJECT_DIR`, which the engine sets to the launch directory. A default `headless.sh` run launches in an empty scratch dir, so no ecosystem is detected and the hook exits silent. Pass `--work <fixture>` so the launch directory holds the ecosystem markers. The engine ignores a `CLAUDE_PROJECT_DIR` set in the caller's environment.
- Fixture (scratch, no real data):

```bash
F=$PWD/.scratch/verify/fixtures/lsp-ts
mkdir -p $F
echo '{"name":"scratch","version":"0.0.0"}' > $F/package.json
echo 'export const x: number = 1;' > $F/index.ts
echo '{}' > $F/tsconfig.json
```

- `typescript-lsp@claude-plugins-official` must not be enabled for `nudge-no-plugin` (check `claude plugin list --json`). It is not enabled on the machine this was written on. For `activate-ready` it must be enabled and `typescript-language-server` on PATH. Neither was available here.

- **nudge-no-plugin. Verified 2026-12-11 (headless, Claude Code 2.1.346).** `(cd $F && git init -q .)`, then `scripts/headless.sh --work $F actually-lsp 'Reply with the single word OK.'`. `scripts/transcript.sh <TRANSCRIPT> hooks session-start.sh` shows a `SessionStart:startup` `hook_success` row, exit 0, with `[actually-lsp] Detected typescript. Recommended LSP plugin: typescript-lsp@claude-plugins-official. Run /actually-lsp-doctor to set up...`. `$F/.claude/actually-lsp.json` holds `"state": "no-lsp-plugin"` for `typescript`.
- **Script-level check (not the engine).** Running the hook directly against a copy of the fixture, `echo '{}' | CLAUDE_PROJECT_DIR=<copy> CLAUDE_PLUGIN_ROOT=$PWD/plugins/actually-lsp plugins/actually-lsp/hooks/session-start.sh`, printed the two nudge lines above and wrote `state: no-lsp-plugin` with `readiness_source: ""`. This shows the logic works. It does not show the engine delivers it.
- **no-ecosystem.** `scripts/headless.sh actually-lsp 'Reply with the single word OK.'` produces no `actually-lsp` row in `hooks` and no `.claude/actually-lsp.json` in `WORK`. Observed: both true.
- **activate-ready, nudge-not-runnable, dismissed.** Not run. They need the official LSP plugin enabled and a server binary, or a prior `/actually-lsp-ignore typescript`. `ACTUALLY_LSP_SKIP_BINARY_CHECK=1` and `ACTUALLY_LSP_SKIP_PROBE=1` skip the binary and probe checks, but the engine passes its own environment, so set them only in a script-level run.

## Gotchas

- A silent hook leaves no transcript row. "No row" is only meaningful when the project has a marker file.
- TypeScript needs a `.ts` or `.tsx` file within 4 levels, not just `package.json`. A plain JS project is not detected.
- The hook calls `claude plugin list --json` with a 5s timeout. A slow list can read as `no-lsp-plugin`.
- `stat`, `sha256sum` and `timeout` are required. On macOS they come from coreutils. If the hook dies it prints nothing, so check `err.txt` in the run dir.
- The state file lives in the project, not the plugin. Delete the fixture's `.claude/actually-lsp.json` between runs.
