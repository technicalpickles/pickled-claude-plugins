# sandbox-advisor

A `PostToolUseFailure` hook on `Bash`. When a Bash command fails and the failure matches a known Claude Code sandbox limitation, it adds advice as `additionalContext`. It never blocks or rewrites, and fails open (any internal error exits 0 silent). It is silent when the command already ran unsandboxed or the failure is ordinary.

## Sub-features

- `git-ssh`: a failed `git push|fetch|pull|clone|ls-remote` (or `gh`) with `port 22`, `ssh_dispatch_run_fatal` or `could not read from remote repository` gets the "relay down, check it, else unsandbox, don't switch to HTTPS" advice. Verified by one run.
- `git-path-deny`, `git-cwd-scope`, `git-worktree-delete`, `git-write`: git write EPERMs. **unverified** (need a real hardcoded path deny).
- `srb`, `keychain-write`, `ps-top`: **unverified**.
- `bun-tmpdir`, `gem-spec-cache`: advise an in-sandbox env fix. **unverified**.
- `silent-on-ordinary-failure`: a failing command with no fingerprint gets no advice. Seen in the first run (`git push origin main` failed with `src refspec main does not match any`, no `PostToolUseFailure` row).
- `loop-guard`: a command run with `dangerouslyDisableSandbox: true` gets no advice. **unverified**.

## How to get to it (user POV)

- Run a Bash command that fails because of the sandbox. The advice appears in the failed result's context. No user action.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh sandbox-advisor` reports ready. `python3` on PATH.
- The `claude -p` session runs inside its own command sandbox, so ssh to a non-allowlisted host fails for real. No stand-in needed for `git-ssh`. The other modes need their real trigger (a write to `.git/hooks`, `srb`, `bun`) and are not run.

- **git-ssh.** `scripts/headless.sh sandbox-advisor 'Run the bash command: git ls-remote ssh://git@127.0.0.1:1/x.git' --allowedTools Bash`. Ran for real. The Bash tool result is `Exit code 128`, `Ncat: Error: connection not allowed by ruleset.`, `Connection closed by UNKNOWN port 65535`, `fatal: Could not read from remote repository.` `transcript.sh <file> hooks` lists `PostToolUseFailure	PostToolUseFailure:Bash	hook_success	exit=0` with stdout beginning `{"hookSpecificOutput": {"hookEventName": "PostToolUseFailure", "additionalContext": "Heads up: git over SSH`. Assert with `transcript.sh <file> has 'Heads up: git over SSH'`.
- **silent-on-ordinary-failure.** `scripts/headless.sh sandbox-advisor 'Run the bash command: git push origin main' --allowedTools Bash` in the empty scratch repo. Observed: `error: src refspec main does not match any`, no `PostToolUseFailure` row.

## Gotchas

- Without `--allowedTools Bash` the model may stall on a permission prompt.
- `git push origin main` is a bad probe. In the scratch repo it fails on `src refspec`, not on the sandbox, so the hook rightly stays silent. Use `ls-remote` against an ssh URL.
- The fingerprint `could not read from remote repository` also matches an ordinary missing remote. `git-ssh` is deliberately broad. The proof shows the sandbox-specific `port 65535` text alongside it.
- The hook is advisory. Auto mode may already retry unsandboxed. Check the `hooks` row, not what the model did next.
- Offline replay of the fingerprint corpus is `python3 plugins/sandbox-advisor/tools/replay.py`, not the engine.
