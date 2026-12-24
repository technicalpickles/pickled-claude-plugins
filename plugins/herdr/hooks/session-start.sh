#!/usr/bin/env bash
# Tell Claude that Herdr's CLIs exist, only when the session runs in a Herdr
# terminal. Anywhere else (Claude Desktop, a plain terminal) this is silent.
#
# The wording comes from herdr-core's skills/herdr-core/SKILL.md, without its
# "prefer hc over your own tools" policy.
[ -n "${HC_TERMINAL_ID:-}" ] || exit 0

cat <<EOF
This session runs in a Herdr terminal (address ${HC_TERMINAL_ID}). Herdr's CLI is \`hc\`, not \`herdr\`.
Use it when the user asks for Herdr, or for an agent or command they can watch: run \`hc --skill\` first and follow it.
For a side session, use the herdr-side skill.
For the Herdr window (tabs, panes, layout, mods, what's shown), run \`herdr-app --skill\`.
Otherwise use your usual tools.
EOF
