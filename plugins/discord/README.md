# discord Plugin

Lets agents read Discord and draft messages for you, without automating your account. Discord bans self-bots, so agents never send: you paste and press Enter.

## Skills

### discord-read-and-draft

Use when a task involves reading, searching or posting on Discord.

**Covers:**
- Reading from a local [discrawl](https://github.com/openclaw/discrawl) archive, and what that archive is missing
- Looking up server and channel IDs in your vault, so no names or IDs live in this repo
- Reading one live channel in your own Chrome, only when you ask
- Drafting a message and handing it over with `discord-draft`
- Why an agent shouldn't send, and the shortcuts to avoid

## Scripts

### discord-draft

```bash
discord-draft <server-id> <channel-id> < draft.txt
```

Copies the draft to the clipboard and opens the channel in Chrome. Claude Code puts `bin/` on the PATH while the plugin is enabled. Tests: `bats plugins/discord/tests`.

## Requirements

- macOS, Discord Desktop, and Google Chrome signed in to Discord
- `brew install openclaw/tap/discrawl`
- An Obsidian vault that [`sb`](https://www.npmjs.com/package/@techpickles/sb) knows about, with a note whose filename contains `discord-server-and-channel-names`, and `discord-id:` in the frontmatter of community notes

## Provenance

Written after agents without it missed the local archive, suggested a third-party client with lockout reports, and planned to type and send in the Discord app with AppleScript (one run per scenario).
