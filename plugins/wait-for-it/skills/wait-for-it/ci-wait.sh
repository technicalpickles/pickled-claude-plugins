#!/usr/bin/env bash
# Blocks until a GitHub PR's CI reaches a verdict, then exits. Run it with
# Bash(run_in_background) and the session is woken once, when there is
# something to do, at zero model cost in between.
#
#   ci-wait.sh <owner>/<repo> <pr-number>
#
# Exit: 0 green or merged, 1 red or closed, 3 gave up (no verdict yet).
# The last output line carries the verdict and the head commit it applies to,
# for `gh pr merge --match-head-commit`.
#
# The gap between reads grows from --interval to --max-interval so a slow
# pipeline costs few API calls, and --max-secs bounds it so a forgotten watch
# can't run forever. Green must still hold --confirm-secs later, so a check
# that registers late can't slip past.
set -uo pipefail

usage() {
  echo "usage: ci-wait.sh <owner>/<repo> <pr-number> [--interval S] [--max-interval S] [--max-secs S] [--confirm-secs S]" >&2
  exit 2
}

[ $# -ge 2 ] || usage
repo="$1"
num="$2"
shift 2

interval=30
max_interval=300
max_secs=3600
confirm_secs=30

while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || usage
  case "$1" in
    --interval) interval="$2" ;;
    --max-interval) max_interval="$2" ;;
    --max-secs) max_secs="$2" ;;
    --confirm-secs) confirm_secs="$2" ;;
    *) usage ;;
  esac
  shift 2
done

dir="$(cd "$(dirname "$0")" && pwd)"
probe="'$dir/probes/github-ci-state.sh' '$repo' '$num'"
label="$repo#$num"
verdict_re='^(green|red|merged|closed)'
start=$SECONDS

while true; do
  remaining=$((max_secs - (SECONDS - start)))
  [ "$remaining" -gt 0 ] || remaining=1

  last=''
  while IFS= read -r line; do
    printf '%s\n' "$line"
    last="$line"
  done < <("$dir/watch-loop.sh" --label "$label" --probe "$probe" \
    --interval "$interval" --max-interval "$max_interval" \
    --until "$verdict_re" --max-secs "$remaining")

  state="${last##*-> }"
  state="${state#"$label: armed, baseline="}"

  case "$state" in
    green*)
      sleep "$confirm_secs"
      again="$($dir/probes/github-ci-state.sh "$repo" "$num" 2>&1)"
      if [ "$again" = "$state" ]; then
        echo "$label: VERDICT $state"
        exit 0
      fi
      echo "$label: changed while confirming: $state -> $again"
      ;;
    merged*) echo "$label: VERDICT $state"; exit 0 ;;
    red* | closed*) echo "$label: VERDICT $state"; exit 1 ;;
    *)
      echo "$label: VERDICT none, gave up after ${max_secs}s. Last: $last"
      exit 3
      ;;
  esac

  if [ $((SECONDS - start)) -ge "$max_secs" ]; then
    echo "$label: VERDICT none, gave up after ${max_secs}s. Last: $state"
    exit 3
  fi
done
