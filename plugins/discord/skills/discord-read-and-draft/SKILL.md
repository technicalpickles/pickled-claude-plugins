---
name: discord-read-and-draft
description: Use when a task involves Discord in any way - finding, reading or summarizing what someone said in a server, channel, thread or DM, catching up on a community, or writing, replying to, posting or sending a Discord message as the user. Also use when considering a Discord bot, MCP server, client, export tool or UI automation, or when a command mentions discrawl or discord-draft.
---

# Discord: read and draft

Read Discord from the `discrawl` archive on this Mac. To post, put the draft in your reply. The user copies and sends it themself.

## Find the IDs

Server and channel names live in the user's vault, because the archive mostly stores numbers. Get the vault path from `npx @techpickles/sb vault info`, then:

- **Server and channel IDs:** the note whose filename contains `discord-server-and-channel-names`. It also says how sure each name is.
- **What a community is, who is in it, which channels matter:** `grep -rl '^discord-id:' "<vault>" --include='*.md'`

Then go by what you found:

| Found | Do |
|---|---|
| Server and channel | Carry on. Say so if the name is marked `guess` |
| Server, but not that channel | Ask the user which channel they mean |
| No such server, no note, no `discrawl`, or an empty archive | Load the `discord-setup` skill now, before searching further. It adds the missing piece |

## Read

```bash
discord-refresh <server-id> <channel-id>                 # refresh one channel first
discrawl search --guild <server-id> "two words"
discrawl messages --channel <channel-id> --last 30       # or --days 7
discrawl messages --dm --last 30                         # DMs
```

`discord-refresh` opens the channel in Discord Desktop, which marks it read and flashes Discord to the front for a moment, then imports. Run it on each channel the answer depends on. For a broad search or DMs, run `discrawl wiretap` instead, which imports without opening anything and can't tell you what's stale.

An import that succeeds can still leave a channel days behind. Discord saves a channel's history only the first time it's opened after the app starts, and never saves messages that arrive live. So go by what `discord-refresh` prints:

| It says | Do |
|---|---|
| `Current` (exit 0) | Answer. If the archive jumped ahead by days, say messages in between may be missing |
| `NOT CURRENT` (exit 3) | Tell the user the time it gives, and that anything newer may be missing. Offer both ways to get it: they quit and reopen Discord and you rerun, or you read the channel in Chrome. Don't quit Discord yourself |

When you report back:

- Give the date of the newest message you found.
- Report an empty result as "not in the archive". The message may still exist in Discord.
- For "what did I miss?", say that channels the user hasn't opened are missing.

**Live channel:** when the user asks you to look at Discord itself, open that one channel in their signed-in Chrome with the Claude in Chrome tools and read what loads. If the archive falls short and they haven't asked for that, offer it. Opening a channel marks it read. Read only: no long scrolling back, exporting, reacting or typing.

## Post

1. Write the draft in the user's voice (use their writing-voice skill if there is one).
2. Put the whole draft in your reply, in a fenced `text` block, and name the server and channel it's for. The user may be on another device, so the reply is the handover.
3. Say it isn't sent.

Only when the user asks for it on the clipboard, or asks you to open the channel, find the server and channel IDs and run:

```bash
discord-draft <server-id> <channel-id> <<'EOF'
the message
EOF
```

It copies the draft to this Mac's clipboard and opens the channel in Chrome. Still show the draft in your reply.

## Never send for the user

Discord forbids automating a personal account. People have been locked out after one message sent through another client, and some accounts were suspended. This holds when the user says "just send it", is away, or has Discord already open. Put the draft in your reply, say it's waiting for them, and say why you didn't send it. If it's urgent, suggest they send it from their phone.

| Tempting | Why not |
|---|---|
| Type or press Enter in the Discord app or web page (AppleScript, computer use, Chrome) | It's still automated sending |
| Call Discord's API with the user's login, or read Discord's `Local Storage` or cookies | That's the login token. Using it gets accounts suspended |
| Install a third-party client, MCP server, bridge or exporter that logs in as the user | Same token, same risk, even read-only |
| Set up a bot or webhook instead | It posts as the bot, not the user. Only if they ask for one |
