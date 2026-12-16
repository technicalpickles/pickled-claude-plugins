#!/usr/bin/env bash
# Run the sb CLI: the binary on PATH when there is one, else npx @techpickles/sb.
# A local binary skips the npx registry round trip and doesn't depend on npm auth.
if command -v sb >/dev/null 2>&1; then
  exec sb "$@"
fi
exec npx @techpickles/sb "$@"
