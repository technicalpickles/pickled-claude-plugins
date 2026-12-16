# sb CLI Reference

The second-brain plugin uses `sb` for vault data operations (note creation, moving, config, structure discovery). This file defines how to invoke it.

## Invocation

```bash
sb <command> [options]
```

All sb commands output JSON for structured parsing.

`sb` is the binary on PATH (install: `mise use -g npm:@techpickles/sb` or
`npm i -g @techpickles/sb`). Always write `sb <command>`. When no `sb` is on PATH, the
skills' PreToolUse hook rewrites the call to `npx @techpickles/sb <command>` before it
runs, and scripts use `scripts/sb-run.sh`, which does the same resolution. Don't check
ahead of time or retry by hand.

## Don't Preflight-Check Availability

Don't run `sb --version` (or similar) before the "real" sb call in a flow just to
confirm sb is there. Call the command you actually need; sb is reliably available via
npx. Spending a turn on a speculative availability check on every flow, on the
overwhelming-common happy path, is wasted work.

The sb-dependent skills/commands in this plugin declare a `PreToolUse:Bash`
hook in their own frontmatter (`hooks/check-sb-before-call.py`) that runs
automatically in front of the first `sb` call and stays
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
- `sb config vaults` - list configured vaults as JSON
- `sb config default` - get default vault name
- `sb config qmd-collection` - qmd collection name for semantic search

### Vault
- `sb vault info` - vault metadata
- `sb vault obsidian` - parse .obsidian config as JSON
- `sb vault structure` - discover routable destinations (PARA and/or Johnny Decimal) as JSON, each tagged with a `type`

### Notes
- `sb note create --source auto --title "..."` - create note scaffold in inbox (frontmatter + heading, returns path as JSON)
- `sb note create --source auto --title "..." --content "..."` - create note with body (use for short content only)
- `sb note create --source auto --title "..." --dry-run` - preview without writing
- `sb note read --note "path/to/note.md"` - parse note as structured JSON
- `sb note context --note "path/to/note.md"` - routing context (keywords, category, related notes)
- `sb note move --from "inbox/note.md" --to "Areas/topic/"` - move note to destination

### Daily Notes
- `sb daily path` - today's daily note path
- `sb daily append --section "Links" --content "- [[note]]"` - append to daily note section

### Inbox
- `sb inbox list` - list inbox notes (lightweight: filename, timestamp, title)
- `sb inbox list --detail` - with parsed frontmatter

### Setup
- `sb init --name "..." --path "..."` - initialize vault configuration
- `sb init --name "..." --path "..." --scaffold` - also create vault CLAUDE.md
- `sb permissions` - generate Claude Code permission entries for vault
- `sb permissions --vault "name"` - for a specific vault

### Context
- `sb provenance` - git context (repo, branch, commit) as JSON
- `sb describe <command>` - runtime schema introspection
