#!/usr/bin/env bash
# Tests for scripts/check-suites-run-in-ci.py
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$REPO_ROOT/scripts/check-suites-run-in-ci.py"
fails=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# new_repo <suite path> <paths filter> <working directory> <run line>
new_repo() {
  rm -rf "$tmp/repo"
  mkdir -p "$tmp/repo/.github/workflows" "$tmp/repo/$(dirname "$1")"
  git -C "$tmp/repo" init -q
  echo "# a suite" > "$tmp/repo/$1"
  cat > "$tmp/repo/.github/workflows/tests.yml" <<EOF
on:
  pull_request:
    paths: ['$2']
jobs:
  test:
    strategy:
      matrix:
        plugin: [alpha, beta]
    defaults:
      run:
        working-directory: $3
    steps:
      - run: $4
EOF
}

# expect <pass|text the failure must contain> <label>
expect() {
  local out status=0
  out="$("$SCRIPT" "$tmp/repo" 2>&1)" || status=$?
  if [[ "$1" == pass && $status -eq 0 ]] || [[ "$1" != pass && $status -eq 1 && "$out" == *"$1"* ]]; then
    echo "  ✓ $2"
  else
    echo "  ✗ $2"; echo "$out" | sed 's/^/    /'; fails=$((fails+1))
  fi
}

echo "Test: suites CI never runs are rejected"
new_repo plugins/alpha/tests/a.bats 'plugins/**' plugins/beta 'bats tests/'
expect "No pull request workflow runs it" "no job for the plugin"
new_repo plugins/alpha/tests/a.bats 'plugins/beta/**' plugins/alpha 'bats tests/'
expect "add 'plugins/alpha/**' to \`paths\`" "job exists but paths skips the plugin"
new_repo plugins/alpha/hooks/tests/a.bats 'plugins/**' plugins/alpha 'bats tests/'
expect "No pull request workflow runs it" "bats runs a different directory"
new_repo plugins/alpha/tests/deep/a.bats 'plugins/**' plugins/alpha 'bats tests/'
expect "No pull request workflow runs it" "bats doesn't recurse without -r"
new_repo plugins/gamma/tests/test_a.py 'plugins/**' 'plugins/${{ matrix.plugin }}' 'uv run --with pytest python -m pytest -q'
expect "No pull request workflow runs it" "plugin missing from the matrix"
new_repo plugins/alpha/hooks/a.test.ts 'plugins/**' plugins/alpha 'bats tests/'
expect "No pull request workflow runs it" "mod test with no claude plugin test"

echo "Test: suites CI runs are accepted"
new_repo plugins/alpha/tests/a.bats 'plugins/alpha/**' plugins/alpha 'bats tests/'
expect pass "bats directory"
new_repo plugins/beta/tests/test_a.py 'plugins/**' 'plugins/${{ matrix.plugin }}' 'uv run --with pytest python -m pytest -q'
expect pass "pytest through the matrix"
new_repo plugins/alpha/tests/test_a.py 'plugins/**' plugins/alpha 'python3 -m unittest discover -s tests -v'
expect pass "unittest discover"
new_repo plugins/alpha/hooks/a.test.ts 'plugins/**' plugins/alpha 'claude plugin test .'
expect pass "claude plugin test"
new_repo tests/scenarios/test-a.sh 'tests/**' . './tests/scenarios/test-a.sh'
expect pass "script run by path"

echo "Test: exemptions need a reason"
new_repo plugins/alpha/tests/a.bats 'plugins/**' plugins/beta 'bats tests/'
echo "# not-in-ci: needs a Mac" > "$tmp/repo/plugins/alpha/tests/a.bats"
expect pass "with a reason"
printf "# not-in-ci:\nsetup() { :; }\n" > "$tmp/repo/plugins/alpha/tests/a.bats"
expect "No pull request workflow runs it" "without a reason"

echo
if [[ $fails -gt 0 ]]; then echo "$fails assertion(s) failed"; exit 1; fi
echo "All assertions passed"
