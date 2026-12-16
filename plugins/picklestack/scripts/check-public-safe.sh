#!/usr/bin/env bash
# Fails if the plugin contains company, product, or coworker-identifying terms, or em-dashes.
# This repo is public. Run before committing changes to this plugin.

set -u

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
self="scripts/check-public-safe.sh"
terms='pinwheel|zenpayroll|cloudsmith|karafka|gusto|guideline|symmetry|mosey|slack|1:1'
emdash="$(printf '\xe2\x80\x94')"

fail=0
cd "$root" || exit 1

hits="$(grep -rniE --exclude-dir=.git -e "$terms" . | grep -v "^\./$self:")"
if [ -n "$hits" ]; then
  echo "Forbidden terms found:"
  echo "$hits"
  fail=1
fi

hits="$(grep -rn --exclude-dir=.git -e "$emdash" . | grep -v "^\./$self:")"
if [ -n "$hits" ]; then
  echo "Em-dashes found:"
  echo "$hits"
  fail=1
fi

[ "$fail" -eq 0 ] && echo "picklestack: public-safety check passed"
exit "$fail"
