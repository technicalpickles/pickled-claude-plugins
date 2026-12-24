---
name: pull-request
description: Invoke this skill BEFORE running any gh pr create, gh pr edit, or gh pr comment command, or any task that will produce or modify a GitHub pull request. This is the skill for authoring outbound PR communication: creating, drafting, opening, filing, or starting a PR; updating a PR body or description; posting a comment or reply to review feedback. Trigger on short and casual phrasings, not only the literal word "create". Example triggers: "create a PR", "draft a PR", "open a PR", "file a PR", "push and PR it", "push up a draft PR", "PR this branch", "PR it", "time to PR this", "let's start a PR", "commit these and push a PR", "update the PR body", "rewrite the PR description", "retitle the PR", "comment on the PR", "reply to the review comments", "reply to copilot". Also use after pushing commits that change what an open PR does, so its title and body keep up. Do NOT use for reviewing someone else's PR, merging, checking CI/build status, listing review requests, checking out PRs locally, or cleaning up merged branches. Those are separate skills.
---

## Overview

A PR's title and body describe what the branch does now. Creating and updating are the same job: work out what they should say, compare with what's there, and publish the difference.

Being asked to open, push to or change a PR covers its title and body. Don't ask whether to update them, and don't show a draft for approval. Publish, then say in one line what changed. GitHub keeps every earlier version of a body, so a bad edit is recoverable.

Stop and ask only when:

- the PR's author isn't the user (`gh pr view <number> --json author`)
- the user's instructions want a draft first in this repo
- the branch has no commits ahead of its base
- you can't tell what the change is for, even from the commits and the conversation
- it's a comment (see below)

## Publish: create or update

1. **Find the PR.** `gh pr list --head <branch> --state open --json number,title,url,author`. None means create. More than one (rare) means ask which.
2. **Read what's true now.** `git log <base>..HEAD` and `git diff <base>...HEAD --stat`, plus the PR template and `CONTRIBUTING.md`. For an existing PR, also `gh pr view <number> --json title,body,reviews,comments`.
3. **Write the body** to `.scratch/pr-bodies/<branch-slug>.md`, following the content principles.
   - New PR: write it from scratch.
   - Existing PR: save the live body to that file and edit it. Change what's stale or missing and leave every other line alone. That keeps anything the user or a reviewer added, with no need to check for hand edits.
4. **Check the title.** It should still name the main change, in the repo's title style. Squash merges use it as the commit subject.
5. **Publish.**
   - New: `gh pr create --title "..." --body-file <file>`, with `--draft` only if the user asked for a draft.
   - Existing: `gh pr edit <number> --body-file <file>`, with `--title "..."` when the title changed. If nothing is stale, skip this.
6. **Watch it.** CI and review come after every PR, so pending checks aren't news. If the `wait-for-it` skill is available, load it and run its `ci-wait.sh <owner>/<repo> <number>` with `Bash` and `run_in_background: true`; otherwise run `gh pr checks <number> --watch` the same way. Skip it if a watch is already running for this head commit, or if only the title or body changed. End the turn with the PR link, what you changed in the title or body, and "watching CI", not a merge verdict.
7. **When the watch wakes you**, read the PR's reviews and comments (`gh pr view <number> --json reviews,comments`) and act on the result. Red: fix it, push, and start again at step 2. Green: report it with the head SHA and anything a reviewer raised. No checks registered: say this PR has no CI. Merge only if the user asked for a merge.

### When a push makes the body stale

After pushing to a branch with an open PR, pick up at step 2. The title and body need an update when the push adds, drops or changes behavior the body describes, finishes something listed as not done, or makes a test plan or caveat wrong. Leave them alone for review fixes, lint and merges from the base branch.

Before a merge, check once more: the body and title become the record.

## Comment

Comments notify people, so show the draft and confirm before posting, unless the user's instructions say to post without asking or they already approved the wording.

Use one to answer review feedback or tell watchers about a significant change. Otherwise update the body, which notifies nobody. Write it to `.scratch/pr-bodies/<branch-slug>-comment.md` and post with `gh pr comment <number> --body-file <file>`.

## Content principles

Always pass `--body-file`, never an inline `--body` (shell escaping).

### Follow repo conventions first

Check for a PR template (`.github/pull_request_template.md`, `.github/PULL_REQUEST_TEMPLATE.md`, `.github/PULL_REQUEST_TEMPLATE/*.md`) and `CONTRIBUTING.md` (also `.github/CONTRIBUTING.md`, `docs/CONTRIBUTING.md`). If a template exists, follow it exactly.

### Default body structure (no template)

```markdown
## Summary

- Material impact point 1
- Material impact point 2 (2-4 bullets total)

## Test plan

- How to verify (only if non-obvious)

<attribution footer, if your environment requires one>
```

Optional sections based on context: `## Breaking changes`, `## Migration notes`, `## Follow-up work`.

If your instructions require an attribution footer on PR bodies (for example a "Generated with ..." line), append it as the last line of the body. It isn't a section; don't give it a heading.

### Voice and style

If a voice or writing-style skill is available for prose written under the user's name, load it and follow it for the body and comments. No em-dashes in titles, bodies, or comments: outbound em-dash checks reject them at send time, so fix the draft before running `gh`.

### What goes in the body

Lead with material impact and why it matters. **If a reviewer can see it in the diff or CI output, leave it out unless it is the central focus**: metrics (test counts, files changed, coverage), implementation narration ("created a new `Foo` class", "added error handling"), technology lists, and "following best practices". No H1 (GitHub shows the title).
