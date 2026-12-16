#!/usr/bin/env bats

# pbcopy and open are stubbed, so these never touch the real clipboard or browser.

setup() {
  DRAFT="$BATS_TEST_DIRNAME/../bin/discord-draft"
  STUBS="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$STUBS"
  export OUT="$BATS_TEST_TMPDIR"
  printf '#!/bin/sh\ncat > "$OUT/clipboard"\n' > "$STUBS/pbcopy"
  printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "$OUT/opened"\n' > "$STUBS/open"
  chmod +x "$STUBS"/*
  export PATH="$STUBS:$PATH"
}

@test "copies the draft exactly and opens the channel in Chrome" {
  printf 'hey `all`, $5 says "yes" 🎲\n\nsecond line\n' > "$OUT/draft"
  run "$DRAFT" 111 222 < "$OUT/draft"
  [ "$status" -eq 0 ]
  [ "$(cat "$OUT/clipboard")" = "$(cat "$OUT/draft")" ]
  [ "$(cat "$OUT/opened")" = "$(printf -- '-a\nGoogle Chrome\nhttps://discord.com/channels/111/222')" ]
}

@test "says the message has not been sent" {
  run "$DRAFT" 111 222 <<< "hi"
  [[ "$output" == *"Not sent"* ]]
}

@test "refuses names where IDs belong, touching nothing" {
  run "$DRAFT" 111 general <<< "hi"
  [ "$status" -eq 2 ]
  [ ! -e "$OUT/clipboard" ]
  [ ! -e "$OUT/opened" ]
}

@test "refuses a missing channel" {
  run "$DRAFT" 111 <<< "hi"
  [ "$status" -eq 2 ]
  [ ! -e "$OUT/clipboard" ]
}

@test "refuses a blank draft, so it can't wipe the clipboard" {
  run "$DRAFT" 111 222 <<< "   "
  [ "$status" -eq 2 ]
  [ ! -e "$OUT/clipboard" ]
  [ ! -e "$OUT/opened" ]
}

@test "warns when the draft is over Discord's 2000 characters" {
  head -c 2001 /dev/zero | tr '\0' 'a' > "$OUT/draft"
  run "$DRAFT" 111 222 < "$OUT/draft"
  [ "$status" -eq 0 ]
  [[ "$output" == *"2001 characters"* ]]
}

@test "does not open the channel when the copy fails" {
  printf '#!/bin/sh\nexit 1\n' > "$STUBS/pbcopy"
  run "$DRAFT" 111 222 <<< "hi"
  [ "$status" -ne 0 ]
  [ ! -e "$OUT/opened" ]
}
