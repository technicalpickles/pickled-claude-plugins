---
name: discord-setup
description: Use when Discord reading isn't set up yet or is incomplete - discrawl is missing, the archive is empty or has never been built, the vault has no note of Discord server and channel IDs, the user joined a new server, channels were renamed or added, or a server shows up only as "Discord Desktop Guild" and numbers.
---

# Set up Discord reading

Two things make Discord readable for agents: a `discrawl` archive on this Mac, and a vault note that maps names to IDs. Check which exist and do only the missing part. A new server needs steps 2 to 4 for that server alone.

```bash
command -v discrawl
discrawl status
npx @techpickles/sb vault info      # then find *discord-server-and-channel-names* under that path
```

## 1. Build the archive

```bash
brew install openclaw/tap/discrawl
discrawl wiretap                    # creates the archive, recent cache files only
discrawl wiretap --full-cache       # once, for older messages
discrawl status
```

Skip `discrawl init`, `sync` and `tail`. They need a Discord bot; `wiretap` reads Discord Desktop's cache and needs no login.

The archive is an unencrypted copy of the user's messages at `~/Library/Application Support/discrawl/discrawl.db`. Tell them that once. Zero messages means Discord Desktop isn't installed or no channel has been opened in it: ask the user to open the channels they care about there, then rerun `wiretap`.

## 2. List what's in it

```bash
discrawl sql "select g.id, g.name, count(m.id) n, max(m.created_at) latest from guilds g left join messages m on m.guild_id = g.id group by g.id order by n desc"
discrawl sql "select c.id, c.name, c.kind, count(m.id) n from channels c left join messages m on m.channel_id = c.id where c.guild_id = '<server-id>' group by c.id order by n desc"
```

Names come out as `Discord Desktop Guild <id>` and `channel-<digits>`. Threads keep their real titles. Ask the user which servers matter, identifying each one from a few of its messages. Do those first and leave the rest.

## 3. Get the real names from Chrome

Use the Claude in Chrome tools. If Discord asks for a login, the user signs in themself. For each server they picked:

1. Open `https://discord.com/channels/<server-id>` and wait about 8 seconds.
2. Run `read_page` with the `interactive` filter. The button ending in `, server actions` has the server name. Each channel is a link whose `href` is `/channels/<server-id>/<channel-id>`.
3. Match those IDs to step 2.

For a server that isn't in the archive, ask the user to open it in Chrome and paste the address. The first number is the server ID.

Collapsed categories and most threads don't appear in the sidebar. List them as missing, or ask the user to expand the category. Only load pages and read. Close the tab when done.

Without Chrome, guess from message content (`discrawl messages --channel <id> --last 20`) and mark it `guess`.

## 4. Write the vault note

If a note with `discord-server-and-channel-names` in its filename exists, edit it and keep its layout. Otherwise create it:

```bash
npx @techpickles/sb note create --source auto --title "Discord server and channel names for discrawl"
```

It needs a servers table and one channels table per server:

```markdown
## Servers

| Server | Confidence | What it is | Messages | Latest | ID |
|---|---|---|---|---|---|
| Example Server | confirmed | board game group | 120 | 2026-01-31 | `111111` |

## Channels

### Example Server

| Channel | Confidence | What it's for | Messages | ID |
|---|---|---|---|---|
| `#general` | confirmed | | 90 | `222222` |
```

- **Confidence:** `confirmed` for a name read from Discord or given by the user, `likely` or `guess` for one worked out from messages.
- **Backticks** around `#channel` names, or Obsidian turns them into tags.
- **Include channels with 0 messages.** Agents can still draft to them.

For a server the user is active in, offer a community note: what the group is, who's in it, which channels they follow, and `discord-id: "<server-id>"` in the frontmatter. Quote the ID. Follow the vault's own rules for where it goes.

## 5. Check it

Pick one channel by name from the note, run `discrawl messages --channel <id> --last 5`, and confirm the messages fit the name. Tell the user which servers are named, which are still guesses, and the newest message date.
