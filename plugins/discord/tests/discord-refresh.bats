#!/usr/bin/env bats

# HOME is a temp dir, and open, discrawl, lsappinfo, pgrep and sleep are stubbed, so these
# never touch the real Discord app or archive. The open stub plays Discord: it
# writes $DOWNLOADS (a request URL) into the cache and takes focus.

setup() {
  REFRESH="$BATS_TEST_DIRNAME/../bin/discord-refresh"
  STUBS="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$STUBS"
  export OUT="$BATS_TEST_TMPDIR"
  export HOME="$BATS_TEST_TMPDIR/home"
  export CACHE="$HOME/Library/Application Support/discord/Cache/Cache_Data"
  export DOWNLOADS=""
  mkdir -p "$CACHE"

  cat > "$STUBS/open" << 'EOF'
#!/bin/sh
echo "$*" >> "$OUT/opened"
if [ "$1" = -b ]; then echo "$2" > "$OUT/front"; exit 0; fi
echo com.hnc.Discord > "$OUT/front"
[ -z "$DOWNLOADS" ] || printf 'header\001/0/https://discord.com/api/v9%s\001body' "$DOWNLOADS" > "$CACHE/new_0"
EOF
  cat > "$STUBS/discrawl" << 'EOF'
#!/bin/sh
case "$1" in
  wiretap) [ -z "$WIRETAP_FAILS" ] || exit 1; touch "$OUT/imported" ;;
  sql)
    echo "newest"
    if [ -e "$OUT/imported" ]; then echo 2026-01-05T00:00:00Z; else echo 2026-01-01T00:00:00Z; fi ;;
esac
EOF
  cat > "$STUBS/lsappinfo" << 'EOF'
#!/bin/sh
if [ "$1" = front ]; then echo ASN:0x0-0x1:; else echo "\"CFBundleIdentifier\"=\"$(cat "$OUT/front")\""; fi
EOF
  echo com.example.Editor > "$OUT/front"
  printf '#!/bin/sh\nexit 0\n' > "$STUBS/pgrep"
  printf '#!/bin/sh\nexit 0\n' > "$STUBS/sleep"
  chmod +x "$STUBS"/*
  export PATH="$STUBS:$PATH"
}

old_download() {
  printf 'header1/0/https://discord.com/api/v9%s\001body' "$1" > "$CACHE/old_0"
  touch -t 202601020304 "$CACHE/old_0"
}

@test "opens the channel in Discord and gives focus back to the user's app" {
  DOWNLOADS="/channels/222/messages?limit=10" run "$REFRESH" 111 222
  [ "$(head -n 1 "$OUT/opened")" = "-g discord://-/channels/111/222" ]
  [ "$(cat "$OUT/front")" = com.example.Editor ]
}

@test "gives focus back when Discord has to launch and takes focus late" {
  printf '#!/bin/sh\nexit 1\n' > "$STUBS/pgrep"
  # Discord comes to the front only on the 100th sleep, about 10 seconds in.
  cat > "$STUBS/open" << 'EOF'
#!/bin/sh
[ "$1" != -b ] || echo "$2" > "$OUT/front"
EOF
  cat > "$STUBS/sleep" << 'EOF'
#!/bin/sh
echo >> "$OUT/sleeps"
[ "$(wc -l < "$OUT/sleeps")" -ne 100 ] || { echo com.hnc.Discord > "$OUT/front"; touch "$OUT/took-focus"; }
EOF
  run "$REFRESH" 111 222
  [ -e "$OUT/took-focus" ]
  [ "$(cat "$OUT/front")" = com.example.Editor ]
}

@test "gives focus back to the app the user moved to while waiting" {
  printf '#!/bin/sh\nexit 1\n' > "$STUBS/pgrep"
  cat > "$STUBS/open" << 'EOF'
#!/bin/sh
[ "$1" != -b ] || echo "$2" > "$OUT/front"
EOF
  cat > "$STUBS/sleep" << 'EOF'
#!/bin/sh
echo >> "$OUT/sleeps"
case "$(wc -l < "$OUT/sleeps" | tr -d ' ')" in
  20) echo com.example.Browser > "$OUT/front" ;;
  40) echo com.hnc.Discord > "$OUT/front" ;;
esac
EOF
  run "$REFRESH" 111 222
  [ "$(cat "$OUT/front")" = com.example.Browser ]
}

@test "stops waiting soon after the download when Discord never takes focus" {
  printf '#!/bin/sh\nexit 1\n' > "$STUBS/pgrep"
  sed -i.bak '/com.hnc.Discord/d' "$STUBS/open"
  printf '#!/bin/sh\necho "$1" >> "$OUT/sleeps"\n' > "$STUBS/sleep"
  DOWNLOADS="/channels/222/messages?limit=10" run "$REFRESH" 111 222
  [ "$status" -eq 0 ]
  [ "$(awk '{ total += $1 } END { print (total <= 5) }' "$OUT/sleeps")" = 1 ]
}

@test "leaves Discord in front when the user was already in it" {
  echo com.hnc.Discord > "$OUT/front"
  DOWNLOADS="/channels/222/messages?limit=10" run "$REFRESH" 111 222
  [ "$status" -eq 0 ]
  [ "$(cat "$OUT/front")" = com.hnc.Discord ]
}

@test "says current when Discord downloads the channel, and shows the archive moved" {
  DOWNLOADS="/channels/222/messages?limit=10" run "$REFRESH" 111 222
  [ "$status" -eq 0 ]
  [[ "$output" == *"Current:"* ]]
  [[ "$output" != *"NOT CURRENT"* ]]
  [[ "$output" == *"2026-01-05T00:00:00Z (before this refresh: 2026-01-01T00:00:00Z)"* ]]
}

@test "says not current, and since when, when Discord doesn't download again" {
  old_download "/channels/222/messages?limit=10"
  run "$REFRESH" 111 222
  [ "$status" -eq 3 ]
  [[ "$output" == *"NOT CURRENT"*"2026-01-02 03:04"* ]]
}

@test "still imports the cache when the channel is not current" {
  run "$REFRESH" 111 222
  [ "$status" -eq 3 ]
  [ -e "$OUT/imported" ]
}

@test "a download of another channel doesn't count" {
  DOWNLOADS="/channels/2222/messages?limit=10" run "$REFRESH" 111 222
  [ "$status" -eq 3 ]
  [[ "$output" == *"no download"* ]]
}

@test "loading an older part of the history doesn't count" {
  DOWNLOADS="/channels/222/messages?limit=30&around=5" run "$REFRESH" 111 222
  [ "$status" -eq 3 ]
  DOWNLOADS="/channels/222/messages?before=5&limit=20" run "$REFRESH" 111 222
  [ "$status" -eq 3 ]
}

@test "a failed import is an error, not a stale result" {
  WIRETAP_FAILS=1 DOWNLOADS="/channels/222/messages?limit=10" run "$REFRESH" 111 222
  [ "$status" -eq 1 ]
  [[ "$output" != *"Current:"* ]]
}

@test "refuses names where IDs belong, opening nothing" {
  run "$REFRESH" 111 general
  [ "$status" -eq 2 ]
  [ ! -e "$OUT/opened" ]
}

@test "refuses a missing channel" {
  run "$REFRESH" 111
  [ "$status" -eq 2 ]
  [ ! -e "$OUT/opened" ]
}
