#!/usr/bin/env bash
# Stop and PreToolUse (Agent, SendMessage) hook: when a reply or a brief to another agent treats a
# bug as a secret or an emergency, block until it says who the project defends against.

set -u

command -v jq >/dev/null 2>&1 || exit 0
[ "${PICKLESTACK_SECURITY_GUARD:-on}" = "off" ] && exit 0

input="$(cat 2>/dev/null)" || exit 0
[ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false' 2>/dev/null)" = "true" ] && exit 0
event="$(printf '%s' "$input" | jq -r '.hook_event_name // empty' 2>/dev/null)"
text="$(printf '%s' "$input" | jq -r '.last_assistant_message // .tool_input.prompt // (.tool_input.message | strings) // empty' 2>/dev/null)"
[ -n "$text" ] || exit 0

# In a reply, tables, blockquotes and fenced blocks hold drafts and quotes. In a brief they are
# still instructions, so only a reply drops them.
if [ "$event" = "Stop" ]; then
  text="$(printf '%s\n' "$text" | LC_ALL=C awk '/^[[:space:]]*(```|~~~)/ {fence = !fence; next} !fence && !/^[[:space:]]*[|>]/')"
fi
lower="$(printf '%s' "$text" | LC_ALL=C tr '[:upper:]' '[:lower:]' | LC_ALL=C sed "s/’/'/g")"

# The line has to name the project's own statement. A quote from a runbook or plan of ours passed
# here and set the bar above what the project defends against.
printf '%s' "$lower" | grep -Eq 'threat model:.*(security\.md|(^|[^a-z])adrs?([^a-z]|$)|states? none|no (stated )?threat model)' && exit 0

secret='private vulnerability report|(private|draft|github) security advisor|undisclosed (security|vulnerab|bug|problem|hole|leak|issue)|(responsible|coordinated) (disclosure|release)|(private|unpushed) security (fix|patch|report)|embargo'
withhold="publicly (describ|explain|disclos|reveal)|(shouldn't|should not|can't|don't|do not|not) be disclosed|disclos[a-z]* (it )?publicly|(release|publish|disclose) the security (fix|patch|bug)|security (fix|patch|bug)[^.]*(kept|keep|held|hold|stays?|left)[^.]*(off github|local|unpushed|private|out of)"
# Advice to a project's users. Rotating your own keys is ordinary work.
alarm='rotate their ([a-z]+ )?(credential|key|token|secret)'

hit="$(printf '%s\n' "$lower" | grep -E "$secret|$withhold|$alarm" | head -1 | cut -c1-160)"
[ -n "$hit" ] || exit 0

rule="This treats a bug as a secret or an emergency. The rule is principle-work-in-the-open. First, size it. Read what the project says it defends against (SECURITY.md, or ADRs on trust or sandboxing). Then say who can do what, what they need first, and the worst that happens.

The default for the user's own projects and small, early ones: fix it in the open like any other bug, and describe it plainly. Holding back a fix, private reports, advisories, waiting to release two fixes together, and telling people to rotate credentials all need an attacker the project means to stop, and the user's decision. Recommend one if it fits, with the reason. Still flag a real leaked credential right away, and follow the reporting policy of someone else's project.

Rewrite it to that, and include one line starting with \"Threat model:\" that quotes the project's SECURITY.md or ADR and names it, or says it states none. A runbook or plan of ours isn't the source. That line also lets the text through when the alarm is right. In a reply to the user, write for someone who has not seen this message and never mention a hook.

Matched: $hit"

if [ "$event" = "PreToolUse" ]; then
  jq -n --arg r "$rule" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}' 2>/dev/null || true
else
  jq -n --arg r "$rule" '{decision: "block", reason: $r}' 2>/dev/null || true
fi
exit 0
