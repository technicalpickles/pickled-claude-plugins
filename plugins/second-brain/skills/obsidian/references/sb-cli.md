# sb CLI Reference

The second-brain plugin uses `sb` for vault data operations (note creation, moving, config, structure discovery). This file defines how to invoke it.

## Invocation

```bash
${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh <command> [options]
```

All sb commands output JSON for structured parsing.

`sb-run.sh` runs the `sb` binary on PATH when there is one (install:
`mise use -g npm:@techpickles/sb` or `npm i -g @techpickles/sb`), else
`npx @techpickles/sb`. Always call it through the script: don't check for `sb`
yourself or call `sb` or `npx` directly. In the commands below, `sb-run.sh`
stands for `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh`.

## Don't Preflight-Check Availability

Don't run `sb --version` (or similar) before the "real" sb call in a flow just to
confirm sb is there. Call the command you actually need; sb-run.sh resolves it. Spending a turn on a speculative availability check on every flow, on the
overwhelming-common happy path, is wasted work.

The sb-dependent skills/commands in this plugin declare a `PreToolUse:Bash`
hook in their own frontmatter (`hooks/check-sb-before-call.py`) that runs
automatically in front of the first `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh` call and stays
silent when sb is healthy - no model turn spent either way. It only speaks up
(via `additionalContext`, still allowing the call through) when
`scripts/diagnose-sb.sh` actually finds a problem. New sb-dependent
skills/commands should copy that same `hooks:` frontmatter block rather than
adding a manual preflight step.

If an sb call fails anyway (e.g. something broke between the hook's check and
the call), run the bundled diagnostic in one shot instead of re-deriving the
checks by hand:

```bash
${CLAUDE_PLUGIN_ROOT}/scripts/diagnose-sb.sh
```

It reports whether sb is missing, whether npx is misdispatching to npm (a known but
long-dormant bin-dispatch quirk), and the working fallback invocation if so. Show its
output to the user rather than re-implementing the same checks inline.

## Commands

### Configuration
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh config vaults` - list configured vaults as JSON
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh config default` - get default vault name
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh config qmd-collection` - qmd collection name for semantic search

### Vault
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh vault info` - vault metadata
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh vault obsidian` - parse .obsidian config as JSON
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh vault structure` - discover routable destinations (PARA and/or Johnny Decimal) as JSON, each tagged with a `type`

### Notes
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh note create --source auto --title "..."` - create note scaffold in inbox (frontmatter + heading, returns path as JSON)
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh note create --source auto --title "..." --content "..."` - create note with body (use for short content only)
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh note create --source auto --title "..." --dry-run` - preview without writing
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh note read --note "path/to/note.md"` - parse note as structured JSON
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh note context --note "path/to/note.md"` - routing context (keywords, category, related notes)
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh note move --from "inbox/note.md" --to "Areas/topic/"` - move note to destination

### Daily Notes
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh daily path` - today's daily note path
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh daily append --section "Links" --content "- [[note]]"` - append to daily note section

### Inbox
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh inbox list` - list inbox notes (lightweight: filename, timestamp, title)
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh inbox list --detail` - with parsed frontmatter

### Setup
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh init --name "..." --path "..."` - initialize vault configuration
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh init --name "..." --path "..." --scaffold` - also create vault CLAUDE.md
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh permissions` - generate Claude Code permission entries for vault
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh permissions --vault "name"` - for a specific vault

### Context
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh provenance` - git context (repo, branch, commit) as JSON
- `${CLAUDE_PLUGIN_ROOT}/scripts/sb-run.sh describe <command>` - runtime schema introspection
