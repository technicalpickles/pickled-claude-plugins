# herdr Plugin

For Claude sessions running in the [Herdr desktop app](https://github.com/herdrdev/herdr-app). Needs its `hc` and `herdr-app` CLIs on PATH. It does not cover the `herdr` terminal multiplexer, which is a separate program.

## Skills

### herdr-side

Use when you want work split into its own session that stays linked to this one.

**Covers:**

- Forking the current conversation, or starting fresh from a brief
- Giving the side session its own tab, linked under its parent
- Getting the report back with `hc send`

## Hooks

### Session-start note

In a Herdr terminal (`HC_TERMINAL_ID` is set), Claude starts each session knowing that `hc --skill` and `herdr-app --skill` exist, and uses `hc` when you ask for it. Everywhere else the hook prints nothing.
