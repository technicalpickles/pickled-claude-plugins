#!/usr/bin/env bash
# Stop hook: blocks a turn that ends by handing CI watching back to the user
# ("ping me when it's green and I'll merge") when no watch is running, and
# names the command to run instead. Blocks once; a second stop goes through.
#
# It reads wording, so it catches the phrasings seen in real sessions and can
# miss a new one. tests/hooks-ci-handback-stop.bats holds the examples.
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

root="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"

jq -c --arg wait "$root/skills/wait-for-it/ci-wait.sh" '
  # Something is already watching. Shell tasks carry their command line.
  def watching:
    [ .background_tasks[]?
      | select((.status // "running") == "running")
      | select((.type // "") == "monitor"
               or ((.command // "") | test("ci-wait|watch-loop|gh (run watch|pr checks[^|;&]*--watch)"))) ]
    | length > 0;

  # Drop quoted text, so reporting what was said earlier is not a hand-back.
  # A single word in backticks stays: `check` is often the job name.
  def unquoted:
    gsub("(?s)```.*?```"; " ")
    | gsub("`(?<w>[^`\\s]+)`"; .w)
    | gsub("`[^`\n]*`"; " X ")
    | gsub("\"[^\"\n]*\"|“[^”\n]*”"; " X ")
    | gsub("(?m)^\\s*>.*$"; " ");

  # Words that mean CI. "check" alone is left out: it is usually a verb.
  def ci: "\\bCI\\b|\\bchecks\\b|\\b(the|last|a) check\\b|\\bcheck (job|run)\\b|\\bpipelines?\\b|\\bgreen\\b|\\bworkflow\\b";

  # The thing being waited for: the "when/once/after ..." clause, cut off
  # before "and I ...". Empty when there is none, or it is only a time.
  def waited_for:
    ((match("\\b(when|once|after)\\b(.*)"; "i").captures[1].string) // "")
    | sub("(,| and I\\b).*"; "")
    | if test("^ +(about |around |a |[0-9])") then "" else . end;

  # $near is this sentence and the two before it.
  def handback:
    unquoted
    | [ splits("(?<=[.!?])\\s+|\n+") ] as $all
    | any(range($all | length);
        . as $i
        | $all[$i] as $s
        | ($all[([$i - 2, 0] | max):($i + 1)] | join(" ")) as $near
        | ($s | waited_for) as $for
        | (
            # "ping me once both are green", "nudge me in a few minutes"
            (($s | test("\\b(nudge|ping|poke) me\\b(?! if\\b)"; "i"))
              and (if $for == "" then ($near | test(ci; "i")) else ($for | test(ci; "i")) end))
            # "tell me once CI is green"
            or (($s | test("(?<!will )\\b(tell|let) me (know )?(when|once|after)\\b"; "i"))
              and ($for | test(ci; "i")))
            # "merge when you nudge me", "I cannot watch it from here",
            # "nothing wakes me when it finishes"
            or (($s | test("\\bwhen you (nudge|ping|poke)\\b|\\bI (can.?t|cannot) (wait|watch)\\b|\\bnothing (will )?wakes? me\\b"; "i"))
              and ($near | test(ci; "i")))
          ));

  if .stop_hook_active == true then empty
  elif watching then empty
  elif ((.last_assistant_message // "") | handback) then
    { decision: "block",
      reason: ("You are ending the turn by asking the user to watch CI. Watch it yourself: run `"
        + $wait + " <owner>/<repo> <pr-number>` with Bash and run_in_background: true. "
        + "It costs nothing while it waits and wakes you once with the verdict. "
        + "The desktop app Auto-fix does not wake a session on green, so it does not cover this. "
        + "When it wakes you, finish what the user already asked for; merge only if they asked for a merge. "
        + "If there is nothing to watch (no CI involved, or the user told you not to), say so and stop.") }
  else empty
  end
'
