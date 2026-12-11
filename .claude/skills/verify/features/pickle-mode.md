# pickle-mode

A SessionStart hook injects a routing block that tells the agent to invoke `pickle-mode:pickle-mode` instead of `pstack:poteto-mode` for multi-file, design, unknown-cause bug and performance work. The skill loads poteto-mode, then layers precedence, principles and gates on top. Two overlay playbooks route pause and pickup to `agent-meta:park` and `agent-meta:unpark`.

## Sub-features

- `session-start-routing`: SessionStart on `startup|resume|clear|compact` prints `hooks/session-start-context.md` (starts with `<IMPORTANT>`, `You have pickle-mode`). Verified by one run.
- `skill-loads-poteto`: invoking `pickle-mode:pickle-mode` first calls `pstack:poteto-mode` through the Skill tool. **unverified**.
- `overlays`: `.agents/playbooks/pause-safely.md` and `session-pickup.md` anchor on pstack playbook text. `scripts/check-overlays.sh` checks the anchors with pstack's `check-playbooks.mjs`. **unverified**, not an engine feature.

## How to get to it (user POV)

- Open any session. The routing text is in context from the start.
- Say `/pickle-mode` or ask for a multi-file change.

## Driving it with scripts/headless.sh

Preconditions:

- `scripts/doctor.sh pickle-mode` reports ready.
- pstack is installed for the skill recipes (pickle-mode stops and says so when it is missing). The hook recipe needs nothing else.

- **session-start-routing.** `scripts/headless.sh pickle-mode 'Reply with the single word OK.'`. `transcript.sh <transcript> hooks` shows a row `SessionStart	SessionStart:startup	hook_success	exit=0	Loading pickle-mode routing	<IMPORTANT> You have pickle-mode, a layer over pstack's poteto-mode.` Ran for real, exit 0. The `Loading pickle-mode routing` name comes from the hook's `statusMessage`.
- **skill-loads-poteto (unverified).** `scripts/headless.sh pickle-mode '/pickle-mode:pickle-mode say hi' --allowedTools Skill` then `transcript.sh <file> skills`. Expect `pickle-mode:pickle-mode` followed by `pstack:poteto-mode`.
- **resume, clear, compact.** Matcher covers them. Pass `--resume <SESSION>` for the resume source. Not run.

## Gotchas

- pstack's own SessionStart hook also fires (`Loading pstack routing`) and tells the agent to use `poteto-mode`. The pickle-mode text overrides it by wording only. Setting `session hook: off` in `~/.claude/pstack-models.md` removes the competing row.
- The `hooks` output is truncated at 200 characters. Assert on the `Loading pickle-mode routing` row, not on the full text.
- Other user-scope hooks show in the same listing. Match the row by hook name.
