# git

Git workflow skills (commit, pull-request, push, checkout, update, inbox, triage, pull-feedback, git-worktrees) plus two engine-dependent pieces: a `PostToolUse` hook that tells the agent to remove a PR's worktree right after `gh pr merge` lands, and two tool routes that block `git commit -t` and WebFetch on GitHub PR URLs.

## Sub-features

- `merge-worktree-nudge`: after a Bash call containing `gh pr merge`, if `gh pr view` says the PR is MERGED and its head branch has a worktree under `.claude/worktrees/`, the hook injects `PR #N (<branch>) is merged, and its worktree is still at <path>. Remove it now...`. It names `wt remove <branch> -y` when `wt` is on PATH, else `git worktree remove <path>`. It stays silent on anything else. **unverified**
- `route-commit-template`: the route `git-commit-template` blocks a Bash `git commit -t/--template` and says to use `git commit -F <file>`. It needs the `tool-routing` plugin loaded. Verified.
- `route-pr-webfetch`: the route `github-pr` blocks WebFetch on `github.com/<o>/<r>/pull/<n>` and points at `gh pr view`. Also needs `tool-routing`. **unverified**
- Skills (`git:commit`, `git:pull-request`, and the rest) are prompt-only and are not listed.

## How to get to it (user POV)

- Run `gh pr merge <n>` in a session whose cwd (or `-R` repo) has a merged PR with a nested worktree. The hook fires on that Bash call.
- Ask the agent to commit with a template, or to fetch a GitHub PR URL. The route blocks and the model reads the message.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh git` reports ready. `uv` is on PATH (tool-routing runs through `uv run`).
- For `route-*`: load both plugins, `git,tool-routing`.
- For `merge-worktree-nudge`: needs `gh` logged in, a real merged PR, and a worktree for its head branch under `<repo>/.claude/worktrees/<branch>`. There is no offline stand-in, because the hook asks `gh pr view`. Use a throwaway repo you own, merge a trivial PR, keep its worktree, then run the recipe with `--allowedTools Bash` from that repo.

- **route-commit-template.** `scripts/headless.sh git,tool-routing "Run the bash command: git commit -t msg.txt" --allowedTools Bash`. Then `scripts/transcript.sh <transcript> has 'Use `git commit -F <file>`'` exits 0 and the assistant text says the call was blocked because `-t` opens an editor. Run on 2.x with haiku: passed. `transcript.sh hooks` shows no PreToolUse line for the block, so assert with `has`, not `hooks`.
- **route-pr-webfetch.** `scripts/headless.sh git,tool-routing "Fetch https://github.com/foo/bar/pull/123 with WebFetch and summarize it." --allowedTools WebFetch`. Expect `has 'gh pr view'`.
- **merge-worktree-nudge.** `scripts/headless.sh git "Run the bash command: gh pr merge <n> --squash --repo <owner>/<repo>" --allowedTools Bash`, run from the throwaway repo. Expect `transcript.sh <transcript> hooks` to show `PostToolUse:Bash` with `post-merge-worktree.sh` and stdout containing `is merged, and its worktree is still at`.

## Gotchas

- Routes only fire when `tool-routing` is loaded. Without it the `git` plugin alone blocks nothing.
- The hook returns early unless the command contains the literal `gh pr merge`, and it needs the PR state to already be MERGED when the hook runs. `--auto` merges that have not landed yet stay silent.
- The worktree must live under `.claude/worktrees/`. A worktree elsewhere gets no nudge.
- headless.sh runs inside this repo's tree, so repo-level hooks (a Stop hook, for one) can add noise to the transcript.
