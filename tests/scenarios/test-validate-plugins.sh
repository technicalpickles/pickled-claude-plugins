#!/usr/bin/env bash
# Tests for the command/skill name check in scripts/validate-plugin-versions.sh
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fails=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# expect <pass|text the failure must contain> <label> <plugin> <command name> <skill name>
# The script finds the repo from its own location, so it runs as a copy inside the fixture.
expect() {
  local out status=0
  rm -rf "$tmp/repo"
  mkdir -p "$tmp/repo/scripts" "$tmp/repo/.claude-plugin" "$tmp/repo/plugins/$3/.claude-plugin" \
    "$tmp/repo/plugins/$3/commands" "$tmp/repo/plugins/$3/skills/$5"
  cp "$REPO_ROOT/scripts/validate-plugin-versions.sh" "$tmp/repo/scripts/"
  echo "{\"plugins\":[{\"name\":\"$3\",\"source\":\"./plugins/$3\"}]}" > "$tmp/repo/.claude-plugin/marketplace.json"
  echo "{\"name\":\"$3\"}" > "$tmp/repo/plugins/$3/.claude-plugin/plugin.json"
  touch "$tmp/repo/plugins/$3/commands/$4.md" "$tmp/repo/plugins/$3/skills/$5/SKILL.md"
  out="$("$tmp/repo/scripts/validate-plugin-versions.sh" 2>&1)" || status=$?
  if [[ "$1" == pass && $status -eq 0 ]] || [[ "$1" != pass && $status -eq 1 && "$out" == *"$1"* ]]; then
    echo "  ✓ $2"
  else
    echo "  ✗ $2"; echo "$out" | sed 's/^/    /'; fails=$((fails+1))
  fi
}

echo "Test: a command can't hide a skill"
expect "commands/park.md hides plugins/demo/skills/park/SKILL.md" "same name in one plugin is rejected" demo park park
expect "commands/park.md hides" "a known exception covers its own names only" second-brain park park
expect "commands/route.md hides" "a known exception covers its own plugin only" demo route route
expect pass "different names are accepted" demo park-now park
expect pass "known exception is accepted" second-brain route route

echo
if [[ $fails -gt 0 ]]; then echo "$fails assertion(s) failed"; exit 1; fi
echo "All assertions passed"
