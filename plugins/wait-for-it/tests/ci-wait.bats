#!/usr/bin/env bats
# ci-wait.sh and its probe, with curl and gh stubbed. No network.
#
# The fake curl answers from $WORK/state, one word per read of the pull
# request: pending, pass, fail, none, merged. The last word repeats.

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
case "$url" in
  */pulls/*)
    word="$(head -n1 "$WORK/state")"
    if [ "$(wc -l < "$WORK/state")" -gt 1 ]; then sed -i.bak 1d "$WORK/state"; fi
    echo "$word" > "$WORK/now"
    merged=false; [ "$word" = merged ] && merged=true
    echo "{\"state\":\"open\",\"merged\":$merged,\"head\":{\"sha\":\"abcdef0123456789\"}}"
    ;;
  */check-runs*)
    case "$(cat "$WORK/now")" in
      pending) echo '{"check_runs":[{"name":"check","status":"in_progress","conclusion":null}]}' ;;
      pass)    echo '{"check_runs":[{"name":"check","status":"completed","conclusion":"success"},{"name":"publish","status":"completed","conclusion":"skipped"}]}' ;;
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
