#!/usr/bin/env bash
# Diagnose sb CLI failures (a `sb` binary on PATH, or the `npx @techpickles/sb` fallback). Run this ONLY after an actual sb call has
# failed - it is not a preflight check to run before every command.
#
# Historically skills ran `sb --version` (and friends) before every flow to guard
# against an npx bin-dispatch quirk where `npx @techpickles/sb --version` silently
# resolves to npm itself. That quirk hasn't reproduced in a long time, so the checks
# were pure overhead on the happy path. This script bundles the same diagnosis into
# one call for the rare case sb actually breaks.
#
# Pass --bare when the failing call was `sb ...` (not `npx @techpickles/sb ...`): with no
# binary on PATH that call can't work, so a working npx fallback is still reported (exit 1).
set -uo pipefail

bare=0
[[ "${1:-}" == "--bare" ]] && bare=1

if command -v sb >/dev/null 2>&1; then
  version_output=$(sb --version 2>&1)
  sb_status=$?
  if [[ $sb_status -ne 0 ]]; then
    echo "sb is on PATH ($(command -v sb)) but 'sb --version' exited $sb_status:"
    echo "$version_output"
    exit 1
  fi
  echo "sb CLI looks fine (version: $version_output, binary on PATH)."
  exit 0
fi

# No binary on PATH: sb commands run as `sb ...` will fail with "command not found".
# Fall back to npx.
version_output=$(npx @techpickles/sb --version 2>&1)
sb_status=$?
npm_version=$(npm --version 2>&1)

if [[ $sb_status -ne 0 ]]; then
  echo "sb CLI is not available: no 'sb' on PATH, and npx exited $sb_status."
  echo "Install it with mise (mise use -g npm:@techpickles/sb) or npm i -g @techpickles/sb,"
  echo "or fix whatever made npx fail (npm registry auth, network), then try again."
  exit 1
fi

if [[ $bare -eq 1 ]]; then
  echo "No 'sb' binary on PATH, but the npx fallback works (version: $version_output)."
  echo "Run it as 'npx @techpickles/sb <command>' instead of 'sb <command>'."
  exit 1
fi

if [[ "$version_output" == "$npm_version" ]]; then
  echo "npx is misdispatching 'sb' to npm itself (known npx bin-dispatch quirk)."
  sb_path=$(ls ~/.npm/_npx/*/node_modules/@techpickles/sb/dist/index.js 2>/dev/null | head -1)
  if [[ -n "$sb_path" ]]; then
    echo "Direct invocation available: node \"$sb_path\" <subcommand>"
  else
    echo "Could not locate a cached sb install under ~/.npm/_npx."
    echo "Try: npm i -g @techpickles/sb"
  fi
  exit 1
fi

echo "sb CLI looks fine (version: $version_output, via npx)."
echo "The failure you hit is something else - check that command's own error output."
