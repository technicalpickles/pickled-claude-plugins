#!/usr/bin/env bats
# ci-wait.sh and its probe, with curl and gh stubbed. No network.
#
# The fake curl answers from $WORK/state, one word per probe read: pending,
# pass, skipped, fail, none, merged. The last word repeats. A read starts with
# the check-runs of the PR's head ref, so that request moves to the next word.

setup() {
  DIR="$BATS_TEST_DIRNAME/../skills/wait-for-it"
  WAIT="$DIR/ci-wait.sh"
  STATE="$DIR/probes/github-ci-state.sh"
  export WORK="$BATS_TEST_TMPDIR"
  mkdir -p "$WORK/bin"
  export PATH="$WORK/bin:$PATH"

  cat > "$WORK/bin/curl" <<'EOS'
#!/usr/bin/env bash
url="${@: -1}"
echo "$url" >> "$WORK/urls"
case "$url" in
  */commits/refs%2Fpull%2F1%2Fhead/check-runs*)
    word="$(head -n1 "$WORK/state")"
    if [ "$(wc -l < "$WORK/state")" -gt 1 ]; then sed -i.bak 1d "$WORK/state"; fi
    echo "$word" > "$WORK/now"
    ;;
esac
word="$(cat "$WORK/now")"
case "$url" in
  */pulls/*)
    merged=false; [ "$word" = merged ] && merged=true
    echo "{\"state\":\"open\",\"merged\":$merged,\"head\":{\"sha\":\"abcdef0123456789\"}}"
    ;;
  */check-runs*)
    case "$word" in
      pending) echo '{"check_runs":[{"name":"check","status":"in_progress","conclusion":null}]}' ;;
      pass)    echo '{"check_runs":[{"name":"check","status":"completed","conclusion":"success"},{"name":"publish","status":"completed","conclusion":"skipped"}]}' ;;
      skipped) echo '{"check_runs":[{"name":"proof","status":"completed","conclusion":"skipped"}]}' ;;
      fail)    echo '{"check_runs":[{"name":"check","status":"completed","conclusion":"failure"}]}' ;;
      *)       echo '{"check_runs":[]}' ;;
    esac
    ;;
  */status*) echo '{"statuses":[]}' ;;
esac
EOS
  cat > "$WORK/bin/gh" <<'EOS'
#!/usr/bin/env bash
echo "$@" >> "$WORK/gh-calls"
echo "gh was not expected" >&2
exit 4
EOS
  chmod +x "$WORK/bin/curl" "$WORK/bin/gh"
}

states() { printf '%s\n' "$@" > "$WORK/state"; }

fast() { "$WAIT" o/r 1 --interval 0 --max-interval 0 --confirm-secs 0 "$@"; }

# Makes every sleep instant and logs how long it would have been.
log_sleeps() {
  printf '#!/usr/bin/env bash\necho "$1" >> "$WORK/sleeps"\n' > "$WORK/bin/sleep"
  chmod +x "$WORK/bin/sleep"
}

@test "waits through pending and exits 0 on green, without touching gh" {
  states pending pending pass
  run fast
  [ "$status" -eq 0 ]
  [[ "$output" == *"o/r#1: VERDICT green abcdef012345"* ]]
  [ ! -e "$WORK/gh-calls" ]
}

@test "exits 1 and names the failed check" {
  states pending fail
  run fast
  [ "$status" -eq 1 ]
  [[ "$output" == *"VERDICT red abcdef012345: check"* ]]
}

@test "exits straight away when the checks already passed" {
  states pass
  run fast
  [ "$status" -eq 0 ]
}

@test "a PR with nothing reported yet is pending, not green" {
  states none
  run "$STATE" o/r 1
  [ "$output" = "pending: (nothing reported yet)" ]
}

@test "a check that registers after the first green is waited for" {
  states pass pending pending fail
  run fast
  [ "$status" -eq 1 ]
  [[ "$output" == *"changed while confirming"* ]]
}

@test "gives up with exit 3 at the deadline" {
  states pending
  run fast --max-secs 1
  [ "$status" -eq 3 ]
  [[ "$output" == *"VERDICT none, gave up"* ]]
}

@test "a PR where no check ever registers exits 4 without waiting out the deadline" {
  states none
  run fast --no-checks-secs 1 --max-secs 60
  [ "$status" -eq 4 ]
  [[ "$output" == *"VERDICT no-checks"* ]]
}

@test "a check that registers late is waited for to its verdict" {
  states none none pending pass
  run fast --no-checks-secs 60
  [ "$status" -eq 0 ]
  [[ "$output" == *"VERDICT green abcdef012345"* ]]
}

@test "a merged PR ends the watch" {
  states pending merged
  run fast
  [ "$status" -eq 0 ]
  [[ "$output" == *"VERDICT merged"* ]]
}

@test "falls back to gh when curl cannot read the repo" {
  printf '#!/usr/bin/env bash\nexit 22\n' > "$WORK/bin/curl"
  cat > "$WORK/bin/gh" <<'EOS'
#!/usr/bin/env bash
echo '{"state":"OPEN","headRefOid":"1234567890abcdef","statusCheckRollup":[
  {"__typename":"CheckRun","name":"test","status":"COMPLETED","conclusion":"SUCCESS"},
  {"__typename":"StatusContext","context":"ci/woodpecker","state":"SUCCESS"}]}'
EOS
  run "$STATE" o/r 1
  [ "$output" = "green 1234567890ab" ]
}

@test "refuses to arm when neither curl nor gh can read the PR" {
  printf '#!/usr/bin/env bash\nexit 22\n' > "$WORK/bin/curl"
  run fast
  [ "$status" -eq 3 ]
  [[ "$output" == *"probe failed on arming"* ]]
}

@test "a read that finds something pending makes one request" {
  states pending
  run "$STATE" o/r 1
  [ "$output" = "pending: check" ]
  [ "$(wc -l < "$WORK/urls")" -eq 1 ]
}

@test "no URL is requested twice, so a shared cache can't answer" {
  states pending pending pass
  run fast
  [ "$status" -eq 0 ]
  [ -z "$(sort "$WORK/urls" | uniq -d)" ]
}

@test "green is confirmed sooner once a check has been seen running" {
  log_sleeps
  states pending pass
  run "$WAIT" o/r 1
  [ "$status" -eq 0 ]
  [ "$(tail -n1 "$WORK/sleeps")" -eq 15 ]
}

@test "green with no check ever seen running gets the full confirm wait" {
  log_sleeps
  states skipped
  run "$WAIT" o/r 1
  [ "$status" -eq 0 ]
  [ "$(cat "$WORK/sleeps")" -eq 30 ]
}

@test "a skipped-only green does not hide the checks that follow it" {
  log_sleeps
  states skipped pending fail
  run "$WAIT" o/r 1
  [ "$status" -eq 1 ]
  [[ "$output" == *"changed while confirming"* ]]
}

@test "a shorter --confirm-secs still wins" {
  log_sleeps
  states pending pass
  run "$WAIT" o/r 1 --confirm-secs 5
  [ "$(tail -n1 "$WORK/sleeps")" -eq 5 ]
}
