#!/usr/bin/env bash
# Tests for scripts/check-skill-references.py
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$REPO_ROOT/scripts/check-skill-references.py"
fails=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

plugin="$tmp/plugins/demo"
mkdir -p "$plugin/commands" "$plugin/templates" "$plugin/skills/route" "$plugin/skills/shared/references"
touch "$plugin/skills/shared/references/pipeline.md" "$plugin/templates/vault.md"

# expect <pass|text the failure must contain> <label> <file under the plugin> <line of markdown>
expect() {
  local out status=0
  printf '%s\n' "$4" > "$plugin/$3"
  out="$("$SCRIPT" "$tmp" 2>&1)" || status=$?
  rm "$plugin/$3"
  if [[ "$1" == pass && $status -eq 0 ]] || [[ "$1" != pass && $status -eq 1 && "$out" == *"$1"* ]]; then
    echo "  ✓ $2"
  else
    echo "  ✗ $2"; echo "$out" | sed 's/^/    /'; fails=$((fails+1))
  fi
}

skill=skills/route/SKILL.md
command=commands/route.md

echo "Test: paths that don't resolve are rejected, with the one that does"
expect 'use `../shared/references/pipeline.md`' "sibling skill's file from a skill" $skill 'See `references/pipeline.md` for stages.'
expect 'use `../skills/shared/references/pipeline.md`' "skill's file from a command" $command '- `references/pipeline.md` for stages'
expect 'use `../../templates/vault.md`' "plugin root file from a skill" $skill 'See `templates/vault.md`.'
expect 'Add the file or drop the reference' "file that never existed" $skill 'See `references/go/cobra.md`.'
expect 'references/pipeline.md' "link target" $skill 'See [stages](references/pipeline.md).'

echo "Test: paths that resolve are accepted"
expect pass "relative path to a sibling" $skill 'See `../shared/references/pipeline.md`.'
expect pass "short label on a correct link" $command 'See [references/pipeline.md](../skills/shared/references/pipeline.md).'
expect pass "path outside the plugin" $skill 'Run `<repo>/scripts/build.sh` or `$DIR/scripts/build.sh`.'
expect pass "plugin root variable" $skill 'Run `${CLAUDE_PLUGIN_ROOT}/scripts/build.sh`.'

echo
if [[ $fails -gt 0 ]]; then echo "$fails assertion(s) failed"; exit 1; fi
echo "All assertions passed"
