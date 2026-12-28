# discord Plugin

Lets agents read Discord and draft messages for you, without automating your account. Discord bans self-bots, so agents never send: you copy the draft and send it yourself.

## Skills

### discord-read-and-draft

Use when a task involves reading, searching or posting on Discord.

**Covers:**
- Reading from a local [discrawl](https://github.com/openclaw/discrawl) archive, and what that archive is missing
- Refreshing a channel with `discord-refresh`, and telling you when the result is out of date
- Looking up server and channel IDs in your vault, so no names or IDs live in this repo
- Reading one live channel in your own Chrome, only when you ask
- Drafting a message and showing it in the chat for you to copy
- Why an agent shouldn't send, and the shortcuts to avoid

### discord-setup

Use the first time on a Mac, or when you join a new server.

**Covers:**
- Installing discrawl and building the archive, including the one-time full scan
- Reading real server and channel names from Discord's sidebar in your own Chrome
- Writing the vault note that maps names to IDs, and checking it against real messages

## Scripts

### discord-draft

```bash
discord-draft <server-id> <channel-id> < draft.txt
```

Optional, for when you ask: copies the draft to the clipboard and opens the channel in Chrome. Claude Code puts `bin/` on the PATH while the plugin is enabled. Tests: `bats plugins/discord/tests`.

### discord-refresh

```bash
discord-refresh <server-id> <channel-id>
```

Opens the channel in Discord Desktop, imports it with discrawl, and says whether the archive is current. Opening a channel marks it read. Discord also takes focus for a moment, and the script gives it back.

Discord caches a channel's history only the first time you open it after the app starts, and never caches messages that arrive live. When the script says `NOT CURRENT` (exit 3), quit and reopen Discord, then run it again.

## Requirements

- macOS, Discord Desktop, and Google Chrome signed in to Discord
- An Obsidian vault that [`sb`](https://www.npmjs.com/package/@techpickles/sb) knows about

`discord-setup` installs discrawl and creates the vault note the other skill reads.

## Provenance

Written after agents without it missed the local archive, suggested a third-party client with lockout reports, and planned to type and send in the Discord app with AppleScript (one run per scenario).
