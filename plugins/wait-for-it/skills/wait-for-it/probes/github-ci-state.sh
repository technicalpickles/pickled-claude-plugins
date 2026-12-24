#!/usr/bin/env bash
# Prints one line describing where a GitHub PR's CI stands:
#   pending: <names>      still running, or nothing has reported yet
#   green <sha>           every check and status on the head commit passed
#   red <sha>: <names>    everything finished and something failed
#   merged | closed       the PR is no longer open
# A probe for wait-for-it/watch-loop.sh; ci-wait.sh is the usual way in.
#
# Public repos are read with unauthenticated curl, so a long watch never touches
# a credential manager. Anything curl can't read (private repo, rate limit)
# falls back to one `gh pr view` call.
set -uo pipefail

if [ $# -ne 2 ]; then
  echo "github-ci-state.sh: usage: github-ci-state.sh <owner>/<repo> <pr-number>" >&2
  exit 2
fi

repo="$1"
num="$2"
api="https://api.github.com/repos/$repo"

get() {
  # The unique query skips GitHub's shared cache, which can answer with a copy
  # minutes old.
  curl -fsSL --max-time 20 -H 'Accept: application/vnd.github+json' "$1&_=$(date +%s)$RANDOM" 2>/dev/null
}

# Normalises either source to {state, sha, checks: [{name, result}]} where
# result is pending, pass or fail.
from_curl() {
  local pr sha runs statuses head
  # Anonymous reads are limited to 60 an hour, so a PR that is still pending
  # costs one request. A merge shows up once nothing is pending.
  head="$(get "$api/commits/refs%2Fpull%2F$num%2Fhead/check-runs?per_page=100")" || return 1
  if printf '%s' "$head" | jq -e 'any(.check_runs[]; .status != "completed")' >/dev/null; then
    printf '%s' "$head" | jq '{state: "open", sha: .check_runs[0].head_sha,
      checks: [.check_runs[] | select(.status != "completed") | {name, result: "pending"}]}'
    return
  fi
  pr="$(get "$api/pulls/$num?")" || return 1
  sha="$(printf '%s' "$pr" | jq -er '.head.sha')" || return 1
  runs="$(get "$api/commits/$sha/check-runs?per_page=100")" || return 1
  statuses="$(get "$api/commits/$sha/status?per_page=100")" || return 1
  printf '%s\n%s\n%s\n' "$pr" "$runs" "$statuses" | jq -es '
    .[0] as $pr | .[1] as $runs | .[2] as $st |
    {
      state: (if $pr.merged then "merged" else $pr.state end),
      sha: $pr.head.sha,
      checks: (
        [ $runs.check_runs[] | {name, result: (
            if .status != "completed" then "pending"
            elif (.conclusion | IN("success", "neutral", "skipped")) then "pass"
            else "fail" end)} ]
        + [ $st.statuses[] | {name: .context, result: (
            if .state == "pending" then "pending"
            elif .state == "success" then "pass"
            else "fail" end)} ]
      )
    }'
}

from_gh() {
  local pr
  pr="$(gh pr view "$num" --repo "$repo" --json state,headRefOid,statusCheckRollup)" || return 1
  printf '%s' "$pr" | jq -e '
    {
      state: (.state | ascii_downcase),
      sha: .headRefOid,
      checks: [ .statusCheckRollup[]? |
        if .__typename == "StatusContext" then
          {name: .context, result: (
            if (.state | IN("PENDING", "EXPECTED")) then "pending"
            elif .state == "SUCCESS" then "pass"
            else "fail" end)}
        else
          {name, result: (
            if .status != "COMPLETED" then "pending"
            elif (.conclusion | IN("SUCCESS", "NEUTRAL", "SKIPPED")) then "pass"
            else "fail" end)}
        end ]
    }'
}

if ! norm="$(from_curl)"; then
  if ! norm="$(from_gh 2>&1)"; then
    echo "github-ci-state.sh: could not read $repo#$num: $norm" >&2
    exit 1
  fi
fi

printf '%s' "$norm" | jq -r '
  def names(r): [.checks[] | select(.result == r) | .name] | unique | join(",");
  .sha[0:12] as $sha |
  if .state != "open" then .state
  elif (.checks | length) == 0 then "pending: (nothing reported yet)"
  elif names("pending") != "" then "pending: " + names("pending")
  elif names("fail") != "" then "red \($sha): " + names("fail")
  else "green \($sha)" end'
