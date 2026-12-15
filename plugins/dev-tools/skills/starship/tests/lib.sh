#!/usr/bin/env bash
# Shared test helpers for the starship skill scripts.
# Source this from each test file; do not invoke directly.

set -euo pipefail

# Counters for the running test file
TESTS_RUN=0
TESTS_FAILED=0

# Resolve script under test relative to the tests/ directory
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts" && pwd)"

assert_eq() {
  local label="$1" expected="$2" actual="$3"
  TESTS_RUN=$((TESTS_RUN + 1))
  if [ "$expected" = "$actual" ]; then
    printf "  PASS  %s\n" "$label"
  else
    TESTS_FAILED=$((TESTS_FAILED + 1))
    printf "  FAIL  %s\n        expected: %q\n        actual:   %q\n" "$label" "$expected" "$actual"
  fi
}

assert_contains() {
  local label="$1" needle="$2" haystack="$3"
  TESTS_RUN=$((TESTS_RUN + 1))
  if printf '%s' "$haystack" | grep -qF "$needle"; then
    printf "  PASS  %s\n" "$label"
  else
    TESTS_FAILED=$((TESTS_FAILED + 1))
    printf "  FAIL  %s\n        needle:   %q\n        haystack: %q\n" "$label" "$needle" "$haystack"
  fi
}

assert_exit() {
  local label="$1" expected="$2" actual="$3"
  TESTS_RUN=$((TESTS_RUN + 1))
  if [ "$expected" = "$actual" ]; then
    printf "  PASS  %s (exit %s)\n" "$label" "$actual"
  else
    TESTS_FAILED=$((TESTS_FAILED + 1))
    printf "  FAIL  %s expected exit %s, got %s\n" "$label" "$expected" "$actual"
  fi
}

# Extracts the value of a key=value line from script output.
# Usage: get_kv "$output" key
get_kv() {
  local output="$1" key="$2"
  printf '%s\n' "$output" | awk -F= -v k="$key" '$1==k{ $1=""; sub(/^=/,""); print; exit }'
}

# Run a function in a fresh tmpdir; cleanup on exit.
run_in_tmpdir() {
  local fn="$1"
  local dir
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' RETURN
  ( cd "$dir" && "$fn" "$dir" )
}

# Print summary and set exit code. Call at the end of each test file.
finish_tests() {
  printf "\n  %d run, %d failed\n" "$TESTS_RUN" "$TESTS_FAILED"
  if [ "$TESTS_FAILED" -gt 0 ]; then
    exit 1
  fi
}
