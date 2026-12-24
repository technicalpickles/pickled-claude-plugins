#!/usr/bin/env bash
# Blocks until a GitHub PR's CI reaches a verdict, then exits. Run it with
# Bash(run_in_background) and the session is woken once, when there is
# something to do, at zero model cost in between.
#
#   ci-wait.sh <owner>/<repo> <pr-number>
#
# Exit: 0 green or merged, 1 red or closed, 3 gave up (no verdict yet),
# 4 no check ever registered within --no-checks-secs (probably no CI here).
# The last output line carries the verdict and the head commit it applies to,
# for `gh pr merge --match-head-commit`.
#
# The gap between reads grows from --interval to --max-interval so a slow
# pipeline costs few API calls, and --max-secs bounds it so a forgotten watch
# can't run forever. Green must still hold on a second read, so a check that
# registers late can't slip past: --confirm-secs later, or 15s if that is
# shorter and a check was seen running.
set -uo pipefail

usage() {
  echo "usage: ci-wait.sh <owner>/<repo> <pr-number> [--interval S] [--max-interval S] [--max-secs S] [--confirm-secs S] [--no-checks-secs S]" >&2
  exit 2
}

[ $# -ge 2 ] || usage
repo="$1"
num="$2"
shift 2

interval=10
max_interval=120
max_secs=3600
confirm_secs=30
settle_secs=15
seen_pending=0
no_checks_secs=300

while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || usage
  case "$1" in
    --interval) interval="$2" ;;
    --max-interval) max_interval="$2" ;;
    --max-secs) max_secs="$2" ;;
    --confirm-secs) confirm_secs="$2" ;;
    --no-checks-secs) no_checks_secs="$2" ;;
    *) usage ;;
  esac
  shift 2
done

dir="$(cd "$(dirname "$0")" && pwd)"
probe="'$dir/probes/github-ci-state.sh' '$repo' '$num'"
label="$repo#$num"
verdict_re='^(green|red|merged|closed)'
nothing='pending: (nothing reported yet)'
start=$SECONDS

# watch <until-regex> <max-secs>: relays watch-loop's lines and leaves the
# final one in $last and the state it carries in $state.
watch() {
  local line
  last=''
  while IFS= read -r line; do
    printf '%s\n' "$line"
    last="$line"
    case "$line" in *"pending: "[!\(]*) seen_pending=1 ;; esac
  done < <("$dir/watch-loop.sh" --label "$label" --probe "$probe" \
    --interval "$interval" --max-interval "$max_interval" \
    --until "$1" --max-secs "$2")
  state="${last##*-> }"
  state="${state#"$label: armed, baseline="}"
}

# Some repos have no CI, and some run it only on PRs into the default branch.
# Give checks a few minutes to register, not the full deadline.
if [ "$no_checks_secs" -gt "$max_secs" ]; then no_checks_secs="$max_secs"; fi
watch "$verdict_re|^pending: [^(]" "$no_checks_secs"
if [ "$state" = "$nothing" ]; then
  echo "$label: VERDICT no-checks, nothing registered in ${no_checks_secs}s"
  exit 4
fi

while true; do
  remaining=$((max_secs - (SECONDS - start)))
  [ "$remaining" -gt 0 ] || remaining=1
  [[ "$state" =~ $verdict_re ]] || watch "$verdict_re" "$remaining"

  case "$state" in
    green*)
      # Checks register seconds apart at the start of a run. Once one has been
      # seen running, only a follow-on job can still appear.
      if [ "$seen_pending" -eq 1 ] && [ "$settle_secs" -lt "$confirm_secs" ]; then
        sleep "$settle_secs"
      else
        sleep "$confirm_secs"
      fi
      again="$($dir/probes/github-ci-state.sh "$repo" "$num" 2>&1)"
      if [ "$again" = "$state" ]; then
        echo "$label: VERDICT $state"
        exit 0
      fi
      echo "$label: changed while confirming: $state -> $again"
      state="$again"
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
