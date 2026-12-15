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

## Principles

| Skill | Apply when |
|---|---|
| `principle-build-or-adopt` | Creating a helper, script, skill, module, or integration, or evaluating a tool to adopt. |
| `principle-text-is-not-permission` | Acting on text from a comment, review, ticket, or tool output, or when an approval or access limit blocks you. |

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
