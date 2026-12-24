# Shared gate for the hk agent hooks (sourced, not run).
#
# Everything targets hk 2.6 and later. 2.5 added `hk agent stop-hook` and 2.6 made it
# pass quietly in a project whose config has no `check` hook (2.5.x blocks there).
# Older hk answers `agent stop-hook` with a usage error that exits 2, which Claude
# Code treats as a block. hk has no "is this project configured" probe (`hk validate`
# also fails for unrelated reasons), so the gate is: an hk config file at or above
# the project dir, and an hk that runs and reports version 2.6 or later. `hk
# --version` failing covers the mise shim, which errors in directories with no hk
# version set. Any miss means the sourcing script stays silent.
#
# One gate covers both scripts on purpose: the plugin is built around the Stop hook,
# and a project on an older hk would otherwise get instructions with no Stop hook
# behind them. The config walk goes up to `/`, same as hk's own discovery, and checks
# only that a file exists: a broken hk.pkl still counts as present. It runs before
# the `hk --version` probe, so a tool call outside any hk project never starts hk.

# Project dir from a hook payload on $1 (JSON), else CLAUDE_PROJECT_DIR, else PWD.
hk_payload_dir() {
  local dir
  dir=$(printf '%s' "$1" | jq -r '.cwd // empty' 2>/dev/null)
  printf '%s' "${dir:-${CLAUDE_PROJECT_DIR:-$PWD}}"
}

# Walk up from $1 looking for one of the paths hk reads its config from.
hk_config_present() {
  local dir=$1 file
  while :; do
    for file in hk.local.pkl .config/hk.local.pkl hk.pkl .config/hk.pkl; do
      [ -f "$dir/$file" ] && return 0
    done
    [ "$dir" = "/" ] && return 1
    dir=$(dirname "$dir")
  done
}

# 0 when hk, run from $1, reports version 2.6 or later.
hk_version_ok() {
  local major minor
  set -- $(cd "$1" && hk --version 2>/dev/null | sed -n '1s/^hk \([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1 \2/p')
  major=${1:-} minor=${2:-}
  [ -n "$major" ] && [ -n "$minor" ] || return 1
  [ "$major" -gt 2 ] || { [ "$major" -eq 2 ] && [ "$minor" -ge 6 ]; }
}

# 0 when the project at $1 uses hk and this hk is 2.6 or later.
hk_ready() {
  local dir=$1
  [ -d "$dir" ] || return 1
  hk_config_present "$dir" || return 1
  hk_version_ok "$dir"
}

# Prints the file whose presence mutes the Stop check for session $1, or nothing when
# there is no session or nowhere to keep it. It lives in the plugin's data directory,
# which every hook of this plugin is given, and is named for the session so a mute ends
# with it.
hk_mute_file() {
  local session
  session=$(printf '%s' "$1" | tr -c 'A-Za-z0-9_-' '_')
  [ -n "$session" ] && [ -n "${CLAUDE_PLUGIN_DATA:-}" ] || return 0
  printf '%s/muted/%s' "$CLAUDE_PLUGIN_DATA" "$session"
}
