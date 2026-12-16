#!/usr/bin/env bash
# A local sb binary skips the npx registry round trip and doesn't depend on npm auth.
if command -v sb >/dev/null 2>&1; then
  exec sb "$@"
fi
exec npx @techpickles/sb "$@"
