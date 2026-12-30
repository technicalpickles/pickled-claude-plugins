#!/usr/bin/env bats
# Runs film.mjs against a small page with planted bugs, in a real headless browser.

setup() {
  FILM="$BATS_TEST_DIRNAME/../skills/check-animation/scripts/film.mjs"
  PAGE="$BATS_TEST_DIRNAME/fixtures/courier.html"
  OUT="$BATS_TEST_TMPDIR/film.png"
}

# Bats shows this only when a test fails.
teardown() {
  echo "exit $status: $output"
}

@test "films a play-through with real clicks" {
  run node "$FILM" "$PAGE" --click '#start' --click-when '#next' --for 5000 --out "$OUT"
  [ "$status" -eq 0 ]
  [ -s "$OUT" ]
  [[ "$output" != *PROBLEM* ]]
}

@test "reports a control that is covered at phone size" {
  run node "$FILM" "$PAGE" --size 390x700 --click '#start' --click '#pause' --for 500 --out "$OUT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not click #pause: covered by <div id=cap>"* ]]
}

@test "reports a --click-when control that never shows up" {
  run node "$FILM" "$PAGE" --click-when '#next' --for 500 --out "$OUT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"never clicked #next"* ]]
}

@test "takes one still per freeze link" {
  run node "$FILM" "$PAGE?t=1.8" "$PAGE?t=2.2" --out "$OUT"
  [ "$status" -eq 0 ]
  [[ "$output" == "2 frames"* ]]
}

@test "reports script errors and sideways scrolling" {
  echo '<script>setTimeout(()=>nope(),50)</script><div style="width:3000px">x</div>' > "$BATS_TEST_TMPDIR/bad.html"
  run node "$FILM" "$BATS_TEST_TMPDIR/bad.html" --for 500 --out "$OUT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"script error: ReferenceError: nope is not defined"* ]]
  [[ "$output" == *"page scrolls sideways"* ]]
}

@test "bad arguments exit 2 without starting a browser" {
  run node "$FILM" /no/such/page.html
  [ "$status" -eq 2 ]
  run node "$FILM" "$PAGE" --size big
  [ "$status" -eq 2 ]
}
