#!/usr/bin/env bash
# UserPromptSubmit hook: inject an index of extra principle skills as additional context.
# Reads principles/INDEX.md from this plugin and from any other installed plugin, so a
# separate plugin can contribute entries. Prints nothing and exits 0 on any problem.

set -u

command -v jq >/dev/null 2>&1 || exit 0

# Drain stdin; the payload is not needed.
cat >/dev/null 2>&1 || true

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || exit 0
own_root="${CLAUDE_PLUGIN_ROOT:-$(dirname "$script_dir")}"

# Config dirs: CLAUDE_CONFIG_DIR (split on : or ,) or ~/.claude.
config_dirs="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
config_dirs="$(printf '%s' "$config_dirs" | tr ',' ':')"

index_files="$own_root/principles/INDEX.md"
old_ifs="$IFS"
IFS=':'
for dir in $config_dirs; do
  [ -n "$dir" ] || continue
  for f in "$dir"/plugins/cache/*/*/*/principles/INDEX.md; do
    [ -f "$f" ] && index_files="$index_files:$f"
  done
done
IFS="$old_ifs"

lines=""
old_ifs="$IFS"
IFS=':'
for f in $index_files; do
  [ -f "$f" ] || continue
  lines="$lines
$(grep '^- \*\*' "$f" 2>/dev/null)"
done
IFS="$old_ifs"

# Drop blanks and duplicates (own plugin also appears in the cache).
lines="$(printf '%s\n' "$lines" | awk 'NF && !seen[$0]++')"
[ -n "$lines" ] || exit 0

header="Additional principles (picklestack), read the named skill in full when the trigger applies:"
context="$header
$lines"

jq -n --arg ctx "$context" \
  '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $ctx}}' 2>/dev/null || true
exit 0
