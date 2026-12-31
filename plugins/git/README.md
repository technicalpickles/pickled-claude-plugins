# git Plugin

Git workflow tools: commits, PRs, review inbox, checkout, and work triage.

## Skills

### git:commit

Best practices for creating git commits, handling pre-commit hooks, and managing commit signing.

**Key guidelines:**
- Always use `git add` with specific files, never `git add .` or `git add -A`
- Write commit messages to `.scratch/` directory first
- Handle pre-commit hook failures with auto-fix when possible
- Respect commit signing configuration

### git:pull-request

Create, update, and comment on GitHub pull requests with focus on material impact, safety, and human reviewability.

**Key principles:**
- One flow for create and update: the title and body say what the branch does now
- No approval stop for the user's own PRs; comments and other people's PRs still ask
- Material impact: Focus on why changes matter, not metrics or file counts
- Updates edit the live body in place, so hand edits survive; only when something is stale
- Human-friendly: Concise, warm tone; assume busy reviewer

### git:inbox

Show PRs awaiting your review across repositories.

**Use when:**
- Starting your day - "what needs my attention?"
- Checking your review queue
- Looking for PRs waiting on you

### git:checkout

Check out a PR, branch, or ref into an isolated worktree with relevant context.

**Use when:**
- Reviewing a PR locally
- Working on a branch in isolation
- Following up from `git:inbox`

**Supports:**
- PR URLs, numbers, or short references
- Branch names
- Commit SHAs or tags

### git:triage

Full inventory of git work state with context for decision-making.

**Use when:**
- Starting your day - "what was I working on?"
- Cleaning up old worktrees, stashes, or branches
- Getting an overview of work in progress

**Shows:**
- Worktrees with PR status, uncommitted changes, and plans
- Stashes with age and source branch status
- Branches with merge status and PR links

### git:update

Update your branch with upstream changes, intelligently resolving conflicts.

**Use when:**
- PR has merge conflicts
- Branch is behind main/master
- User says "update", "sync", or "pull in latest"

**Key features:**
- Auto-detects upstream from tracking branch or PR base
- Merges (not rebases) to preserve history
- Analyzes conflicts using git history for context
- Resolves autonomously, presents for approval

### git:git-worktrees

Create and remove git worktrees, and clean them up once their PR merges. Tool-neutral, with notes for plain git, [worktrunk](https://github.com/max-sixty/worktrunk) (`wt`), and `EnterWorktree`.

**Use when:**
- Creating a worktree
- A PR whose branch has a worktree checked out has merged
- Removal says "Branch unmerged", or a worktree hits `Operation not permitted` under the sandbox

## Hooks

### Post-merge worktree cleanup

`PostToolUse` on Bash. After a `gh pr merge`, the hook asks `gh pr view` whether the PR is merged. If it is, and the head branch still has a worktree under `.claude/worktrees/`, it tells the agent to remove that worktree now. A queued `--auto` merge, a branch with no worktree, or any other Bash call stays silent, and only `gh pr merge` commands make a network call.

### Primary-checkout guard

`PreToolUse` on Bash. Denies `git commit`, `pull`, `merge`, `rebase`, `reset`, `checkout`, `switch`, `cherry-pick`, `revert`, `am`, `stash` and `restore` when they would run in a primary checkout (the repo's own working tree, not a linked worktree), and tells the agent to make a worktree first with `wt switch --create <branch>` or `git worktree add -b <branch> <path> origin/<default>`. `git stash` is denied in every form that changes the working tree (bare, `push`, `save`, `pop`, `apply`, `branch`), since it can sweep up another session's uncommitted work; `list`, `show`, `drop`, `clear`, `create` and `store` pass. `git restore --staged` passes because, like `git add`, it only touches the index; any other `restore` is denied, unless it names files whose contents on disk are byte for byte what `origin/<default>` has. That happens when an edit made in this checkout has since been merged. It takes file paths only (no directories, globs or variables), no flags beyond `-q`/`--quiet` and `-W`/`--worktree`, and the default branch checked out with nothing staged for those files and no local commits. When such edits are all that blocks a pull, the message gives the exact `git restore` to run first. One more allowance, which deploys and post-merge catch-ups need: `git pull --ff-only`, or `git merge --ff-only origin/<default>`, on the default branch, with no uncommitted changes to tracked files, no other remote or branch named and no flags beyond `--ff-only`, `-q`/`--quiet`, `-v`/`--verbose`, `--[no-]progress`, `--[no-]stat`/`-n`, `--no-edit`, `-p`/`--prune`, `--[no-]tags`, `--no-rebase`/`--rebase=false`, `--no-autostash` and `--no-recurse-submodules`. With no branch named, the default branch must track `origin/<default>`. It is a list of what passes, because git accepts abbreviations such as `--squ` for flags that stage or merge instead of fast-forwarding. Untracked files don't block it, because git itself refuses a fast-forward that would overwrite one. Ignored files are the exception: git overwrites those without asking, and the guard doesn't check for it. When a pull or a `merge --ff-only` of the default branch is denied, the message says which condition failed and lists the first few changed files. The directory it checks is the `git -C` path, else the target of a preceding `cd <dir> &&`, else the session's cwd. A bare repo, a submodule checkout and anything that isn't a git repo pass through.

The hook is on for everyone who installs this plugin. Set `PICKLED_GIT_PRIMARY_GUARD=off` in the environment to turn it off, for example for repos you deliberately work in directly.

When you want the work done in the primary checkout, the agent can rerun a denied command as `git -c pickled.primaryCheckout=ask <command>`, which raises a permission prompt. The marker only asks, and never allows anything by itself. If the same line has another command the guard denies, the whole line is denied. In `bypassPermissions` and `dontAsk` modes the marker does nothing, and you run the command in your own terminal. A headless `claude -p` run has nobody to ask, so Claude Code refuses the command.

Command parsing is a quote-aware split on `&&`, `||`, `;`, `|`, `&` and newlines, so a commit message containing `&&` or the words `git commit`, and heredoc message bodies, don't trip it. It does not look inside subshells `( ... )`, `bash -c '...'`, `$(...)`, backticks, `xargs`, shell functions or aliases, so `bash -c "git commit"` passes. A `<<WORD` inside quotes is read as a heredoc and drops the lines after it, and `cd` is tracked as if every segment ran in one shell. Anything it can't parse or resolve (no `jq`, a missing directory, a git failure) is allowed. It is a guard against forgetting, not a security boundary.

## Installation

Requires the [pickled-claude-plugins marketplace](../../README.md#installation). Then:

```bash
/plugin install git@pickled-claude-plugins
```
