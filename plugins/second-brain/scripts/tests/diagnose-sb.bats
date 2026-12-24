#!/usr/bin/env bats
# Tests for diagnose-sb.sh - stubs npx/npm on PATH so no real network or
# sb install is needed.

SCRIPT="$BATS_TEST_DIRNAME/../diagnose-sb.sh"

setup() {
  FAKE_BIN="$(mktemp -d)"
  # Strip any real sb from PATH so the npx-fallback tests are deterministic.
  PATH="$FAKE_BIN:$(echo "$PATH" | tr ':' '\n' | while read -r d; do [ -x "$d/sb" ] || printf '%s:' "$d"; done)"
}

teardown() {
  rm -rf "$FAKE_BIN"
}

write_fake() {
  # write_fake <name> <exit-code> <stdout>
  cat > "$FAKE_BIN/$1" <<SCRIPT_EOF
#!/usr/bin/env bash
echo "$3"
exit $2
SCRIPT_EOF
  chmod +x "$FAKE_BIN/$1"
}

@test "reports sb missing when npx fails outright" {
  write_fake npx 1 "npm error could not determine executable to run"
  write_fake npm 0 "11.9.0"

  run "$SCRIPT"

  [ "$status" -eq 1 ]
  [[ "$output" == *"sb CLI is not available"* ]]
  [[ "$output" == *"npm i -g @techpickles/sb"* ]]
  [[ "$output" == *"no 'sb' on PATH"* ]]
}

@test "detects npx misdispatching to npm itself" {
  write_fake npx 0 "11.9.0"
  write_fake npm 0 "11.9.0"

  run "$SCRIPT"

  [ "$status" -eq 1 ]
  [[ "$output" == *"misdispatching"* ]]
}

@test "reports healthy sb on the happy path" {
  write_fake npx 0 "0.8.0"
  write_fake npm 0 "11.9.0"

  run "$SCRIPT"

  [ "$status" -eq 0 ]
  [[ "$output" == *"looks fine"* ]]
  [[ "$output" == *"0.8.0"* ]]
}

@test "uses the sb binary on PATH when present" {
  write_fake sb 0 "0.8.0"
  write_fake npx 1 "npx should not be reached"

  run "$SCRIPT"

  [ "$status" -eq 0 ]
  [[ "$output" == *"binary on PATH"* ]]
  [[ "$output" == *"0.8.0"* ]]
}

@test "reports a broken sb binary on PATH" {
  write_fake sb 3 "boom"

  run "$SCRIPT"

  [ "$status" -eq 1 ]
  [[ "$output" == *"exited 3"* ]]
}

@test "flags an sb binary on PATH older than SB_MIN_VERSION" {
  write_fake sb 0 "0.1.0"

  run "$SCRIPT"

  [ "$status" -eq 1 ]
  [[ "$output" == *"older than the"* ]]
  [[ "$output" == *"mise upgrade"* ]]
}

@test "accepts an sb binary exactly at SB_MIN_VERSION" {
  write_fake sb 0 "$(tr -d '[:space:]' < "$BATS_TEST_DIRNAME/../../SB_MIN_VERSION")"

  run "$SCRIPT"

  [ "$status" -eq 0 ]
}

@test "flags an old sb reached through npx" {
  write_fake npx 0 "0.2.0"
  write_fake npm 0 "11.9.0"

  run "$SCRIPT"

  [ "$status" -eq 1 ]
  [[ "$output" == *"via npx"* ]]
}

@test "compares versions numerically, not as strings" {
  write_fake sb 0 "0.10.0"

  run "$SCRIPT"

  [ "$status" -eq 0 ]
}
