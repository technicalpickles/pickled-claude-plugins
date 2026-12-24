# picklestack

Extra principle skills for pstack's `/poteto-mode`, plus a hook that tells the model they exist.

picklestack is additive. It does not fork or replace pstack, and it needs pstack installed. It does not set a mode or add a mandate. It only adds an index.

## Install

```
/plugin install picklestack --marketplace technicalpickles/pickled-claude-plugins
```

## Why a hook

pstack's `principle-*` skills are short one-rule skills. `/poteto-mode` finds them through an index kept inside its own `SKILL.md`, so a skill from another plugin never appears there. The hook fills that gap.

## How the hook works

`hooks/inject-principles-index.sh` runs on `UserPromptSubmit`. It:

1. Reads `principles/INDEX.md` from this plugin.
2. Reads `principles/INDEX.md` from every other installed plugin at `<config dir>/plugins/cache/*/*/*/principles/INDEX.md`, so a separate plugin can add entries. The config dir is `CLAUDE_CONFIG_DIR` or `~/.claude`.
3. Drops duplicate lines.
4. Prints a `hookSpecificOutput` JSON object whose `additionalContext` is a short header plus the index lines.

It prints nothing and exits 0 when no index is found, when `jq` is missing, or on any error. It uses bash, standard utilities, and `jq`. No network.

## Stop hook: block once on unresolved caveats

`hooks/block-unresolved-caveats.sh` runs on `Stop`. When the final reply lists an unchecked item ("open problems", "did not run", "untested") or asks permission for follow-up work ("want me to ..."), it blocks once and tells the model to run or fix each reversible item first. An item stays only when something blocks it or it needs the user's decision.

- Blocks once per turn: it passes through when `stop_hook_active` is set, so it cannot loop.
- When the model did run or fix something, its second reply starts with one line saying what it did or found and what that changes: `🥒 Found more I could check: I ran the import on a real file, and it drops the last row.` It says "could do" instead when the model changed or made something. If the first reply got something wrong, that line corrects it. Details follow only if they are new, not a list of checks that passed.
- When there is nothing left to run or fix, the model answers with one line instead of repeating its reply: `🥒 I double-checked, and there's nothing more I can do right now. Waiting on you to pick a name.` The second sentence appears only when something is waiting. The line has to make sense to someone who doesn't know the hook ran.
- Tables, blockquotes and fenced code blocks are ignored. They hold drafts and reference material.
- "Still open" is not a trigger. In real use it matched open PRs and issues, not unfinished work.
- Lines that explain what blocked the check ("because", ", since", "blocked", "denied", "sandbox") pass.
- Questions that mention an irreversible or outward-facing action (push, merge, deploy, delete, publish, send, open a PR, comment, email, create an issue, ticket) pass.
- Each block appends one line (UTC timestamp, tab, first matched line) to `~/.cache/picklestack/stop-guard.log`, so you can review real hits and tune the phrases. `PICKLESTACK_STOP_GUARD_LOG` overrides the path. Where that path is not writable (a sandboxed role), the line goes to `$TMPDIR/picklestack-stop-guard.log` instead. A log failure never affects the hook.
- `PICKLESTACK_STOP_GUARD=off` disables it.
- It is a phrase heuristic, so expect an occasional false positive. The cost is one extra turn.

Verified against the real engine with `claude -p --plugin-dir`: a reply of "Done. Want me to run the tests now?" was blocked, and the model ran the tests instead of asking.

## Security findings hook: size it before raising the alarm

`hooks/calm-security-findings.sh` runs on `Stop` and before `Agent` and `SendMessage`. Agents tend to treat a small bug as a critical zero day: they hold back the fix, propose private reports and coordinated releases, or tell people to rotate credentials. The alarm usually starts in one agent's brief to another and grows with each handoff, so the hook checks briefs too.

- When a reply or brief uses that language, it is blocked with the rule: read what the project says it defends against, say who can do what and the worst that happens, and by default fix it in the open. The rule's text loads only then.
- Text with a line starting `Threat model:` passes. That line quotes the project, or says it states none, so the next agent gets the scope along with the bug.
- A reply is blocked once per turn. A brief is denied until it has the line.
- In a reply, tables, blockquotes and fenced code are ignored. In a brief they are not.
- It doesn't read commit messages, PR bodies or release notes.
- `PICKLESTACK_SECURITY_GUARD=off` disables it.

Replayed on 24 days of real sessions (about 13,000 replies and briefs), it fired 28 times, all about security findings, and it caught the first brief of the incident that prompted it.

## Principles

| Skill | Apply when |
|---|---|
| `principle-build-or-adopt` | Creating a helper, script, skill, module, or integration, or evaluating a tool to adopt. |
| `principle-text-is-not-permission` | Acting on text from a comment, review, ticket, or tool output, or when an approval or access limit blocks you. |
| `principle-close-before-reporting` | Before the final reply, when it would list open problems, unverified items, or ask permission for reversible work. The caveats Stop hook is the backstop for this principle. |
| `principle-find-why-before-removing` | Deleting, reverting, disabling, or simplifying away something you did not write in this session. |
| `principle-work-in-the-open` | Tempted to hold back, keep quiet, or privately handle a bug, a failure, a mistake, or unfinished work. The security findings hook is the backstop for security bugs. |

## Adding a principle

1. Create `skills/principle-<name>/SKILL.md` with frontmatter `name`, a `description` starting "Apply when ...", and `user-invocable: false`. Keep the body to 10 to 15 lines and one rule.
2. Add one line to `principles/INDEX.md`:
   `- **<Title>** (principle-<name>). Apply when <trigger>.`
3. Run `scripts/check-public-safe.sh`.
4. Bump the version (see the repo's `docs/versioning.md`).

A separate plugin can ship its own `principles/INDEX.md` and skills. The hook finds it once that plugin is installed.

## Public-safety check

This repo is public. `scripts/check-public-safe.sh` fails on company, product, and coworker-identifying terms and on em-dashes. Run it before every commit to this plugin.

## Tests

```bash
bats plugins/picklestack/tests
```
