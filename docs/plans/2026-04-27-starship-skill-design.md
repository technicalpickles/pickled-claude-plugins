# Starship Skill Design

## Goal

Create a skill that helps Claude understand, validate, debug, and safely modify Starship prompt configurations (`starship.toml`). Generation is explicitly secondary. The skill is anchored to the real-world case of a dotfiles repo with multiple Starship configs swapped via `STARSHIP_CONFIG`.

## Key Decisions

- **Location:** `plugins/dev-tools/skills/starship/` (sibling to `working-with-mise`, `hk`, `colima`).
- **Shape:** Single SKILL.md with progressive disclosure to three references and three deterministic shell scripts. Lean v1.
- **Tooling assumed:** `starship`, `git`, and Python (via `uv` inline-script metadata if a future need surfaces). v1 ships shell scripts only.
- **Validation strategy:** `starship print-config -c <path>` is both the TOML parser and the semantic validator. No `taplo` / `tomlkit` dependency in v1.
- **Edit policy:** Conditional on git state, not ideological. `scripts/probe.sh` decides; SKILL.md applies.
- **Symlink-aware:** `~/.config/starship.toml` symlinking into a dotfiles worktree is a first-class case. `probe.sh` resolves through `readlink -f`.
- **Trigger model:** Description-driven only; no slash-command wrapper (avoids the SKILL.md injection collision called out in PR #62).
- **Out of scope for v1:** preset selection / generation workflow, `tomlkit`/`taplo` integration, community fixture corpus, recipes, cross-shell deep coverage beyond fish.

## File Structure

```
plugins/dev-tools/skills/starship/
├── SKILL.md                           # ~200 lines: iron rules + 5 ops + decision matrix
├── references/
│   ├── cli-commands.md                # ~150 lines: full Starship subcommand catalog
│   ├── fish-integration.md            # ~80 lines: fish prompt lifecycle, transience, right_format
│   └── font-glyphs.md                 # ~80 lines: locale → emoji → Nerd Font diagnostic ladder
└── scripts/
    ├── probe.sh                       # locate effective config + git state, emits key=value
    ├── validate.sh                    # `starship print-config -c <path>` gate, emits ok=true/false
    └── diff-default.sh                # config vs starship defaults as unified diff
```

## SKILL.md

### Frontmatter

```yaml
---
name: starship
description: Use when working with Starship prompt configuration — starship.toml files, slow prompts, missing glyphs/icons, custom modules, switching between configs via STARSHIP_CONFIG, or any debugging of what the prompt is showing. Also when editing Starship configs in dotfiles repos: enforces git-aware safe edits, comment preservation, and starship explain/print-config validation before changing anything.
---
```

Trigger weight is on file extension (`starship.toml`), env var (`STARSHIP_CONFIG`), symptom triggers (slow prompt, missing glyphs), and the safety wedge (don't blow up dotfiles).

### Iron Rules

1. **Locate the effective config first.** Run `scripts/probe.sh`. Honors `$STARSHIP_CONFIG` and resolves symlinks. Multi-config setups are common.
2. **Read before changing.** Always run `starship print-config` and `starship explain` against the effective config before proposing any edit. For prompt-issue reports, also run `STARSHIP_LOG=trace starship timings`.
3. **Check git state before editing.** `probe.sh` returns `edit_mode=patch-only` or `edit_mode=broader-allowed`. Skill applies the matrix below.
4. **Preserve comments.** Starship configs are dotfiles; comments encode user intent. Use Edit (precise old/new strings), not regeneration.
5. **Never use `starship config`** (the file mutator). Prefer Edit + visible diff.

### Section Order in SKILL.md

| Section | Contents | Lines |
|---|---|---|
| Overview | What Starship is, what this skill does | ~5 |
| Iron Rules | The five above | ~15 |
| 1. Locate the config | `scripts/probe.sh`, `STARSHIP_CONFIG` semantics, fish-init detection, multi-config setups | ~25 |
| 2. Explain the config | `starship print-config`, `--default`, `starship explain`, `scripts/diff-default.sh`, custom-module `description` field as a self-doc tool | ~30 |
| 3. Validate | `scripts/validate.sh` (wraps `starship print-config -c`); how to interpret errors | ~20 |
| 4. Preview & diagnose | `starship prompt [--right] [--continuation]`, `starship module <name>`, `STARSHIP_LOG=trace timings`, font diagnostic ladder pointer, fish-specific hooks pointer | ~40 |
| 5. Safe edit policy | Decision matrix (4 file states), Edit-tool patterns, post-edit `validate.sh` gate | ~30 |
| Quick command reference | Compact table of subcommands + when to use | ~20 |
| Red flags | "You're about to violate" list, mirrors `working-with-mise` | ~10 |

Total target: ~200 lines, comparable to `working-with-mise` (242 lines).

### Edit Policy Decision Matrix (inline in SKILL.md)

| `probe.sh` output | `edit_mode` | Skill behavior |
|---|---|---|
| `in_worktree=false` | `patch-only` | Backup file, comment-preserving patches, show before/after summary |
| `in_worktree=true, tracked=false` | `patch-only` | Backup, offer to `git add` after edit |
| `in_worktree=true, tracked=true, dirty=true` | `patch-only` | Show existing `git diff` first; minimal patches |
| `in_worktree=true, tracked=true, dirty=false` | `broader-allowed` | Patch by default; broader refactor only on explicit user request |
| Explicit "redesign" request | (override) | Regeneration allowed; still run `starship explain` first to capture current intent and preserve `description` fields on custom modules |

"Explicit redesign" means the user asked for it in those terms — phrases like "rewrite this from scratch", "start over", "give me a new config based on preset X", or "regenerate". Anything ambiguous ("clean this up", "make it nicer") is treated as a refactor request that still goes through patch-by-default rules.

"Comment-preserving" means using the Edit tool with precise `old_string` / `new_string` pairs scoped to small blocks. It does not require `tomlkit` or any other round-trip TOML library in v1.

Post-edit gate: every edit is followed by `scripts/validate.sh <real_path>`. If `ok=false`, surface the error and revert.

## Scripts

All bash, no external deps beyond `starship` and `git`. Output is `key=value` lines for mechanical parsing by the agent.

### `scripts/probe.sh`

Single source of truth for "where is the config, and how risky is it to edit?"

**Behavior:**
- Resolve `${STARSHIP_CONFIG:-$HOME/.config/starship.toml}`.
- Resolve symlinks via `readlink -f` (Linux) or `realpath` (macOS fallback).
- For the resolved real path: ask git whether it's inside a worktree, the worktree root, whether the file is tracked, whether it's dirty, current branch.
- Compute `edit_mode` per the matrix.

**Output keys:**

```
config_path=/Users/josh.nichols/.config/starship.toml
real_path=/Users/josh.nichols/pickleton/repos/dotfiles/worktrees/main/config/starship.toml
exists=true
in_worktree=true
repo_root=/Users/josh.nichols/pickleton/repos/dotfiles/worktrees/main
tracked=true
dirty=false
branch=main
edit_mode=broader-allowed
```

When `exists=false`, only `config_path` and `exists` are emitted; the rest are omitted.

### `scripts/validate.sh <path>`

**Behavior:**
- Run `starship print-config -c <path>` (output discarded).
- On exit 0: emit `ok=true`.
- On non-zero: emit `ok=false` followed by `error<<STARSHIP_ERR` and the full stderr terminated by `STARSHIP_ERR` on its own line. This bash-heredoc-style framing keeps multi-line errors readable and unambiguous to parse.

### `scripts/diff-default.sh <path>`

**Behavior:**
- Run `starship print-config -c <path>` and `starship print-config --default`.
- Diff with `diff -u` and emit to stdout.
- Exit 0 on success, non-zero on starship error.

## References

### `references/cli-commands.md` (~150 lines)

Full Starship subcommand catalog. For each: signature, when to use, sample output, gotchas.

Subcommands covered: `init <shell>` (with `--print-full-init` note), `explain`, `print-config [--default]`, `prompt [--right | --continuation]`, `module <name>`, `timings`, `bug-report`, `preset [--list | <name>]`, `config` (mutator — flagged as "do not use, prefer Edit + diff").

Env vars covered: `STARSHIP_CONFIG`, `STARSHIP_LOG` (`trace` for diagnostics), `STARSHIP_CACHE`, `STARSHIP_SHELL`.

Schema URL: `https://starship.rs/config-schema.json` (mentioned for editor integration; not used by v1 scripts).

### `references/fish-integration.md` (~80 lines)

Fish-specific knowledge:
- Prompt lifecycle: `fish_prompt`, `fish_right_prompt`, `fish_mode_prompt`.
- `right_format` constraint: single-line only in fish.
- Transient prompt helpers: `enable_transience`, `disable_transience`, `starship_transient_prompt_func`, `starship_transient_rprompt_func`.
- Common pattern: `conf.d/starship-init.fish` selecting a config via env var.

### `references/font-glyphs.md` (~80 lines)

Three-layer diagnostic ladder for missing-glyph reports:
1. **Locale.** Confirm UTF-8.
2. **Emoji font.** Confirm presence (Apple Color Emoji on macOS; Noto Color Emoji on Linux).
3. **Nerd Font.** Mono vs non-mono guidance, fallback recipes.

Includes "test if a glyph renders" command and the powerline-gap workaround pattern (text-only fallback).

## Success Criteria

The skill is "done for v1" when each of these works on the real `pickleton/repos/dotfiles` configs:

1. **Locate + explain.** Given `STARSHIP_CONFIG` pointing at `starship-agent.toml`, the skill resolves the real path, runs `diff-default.sh`, and produces a human-readable summary of how `starship-agent.toml` differs from defaults — and from the main `starship.toml`.
2. **Validate.** `validate.sh` returns `ok=true` for `starship.toml`, `starship-agent.toml`, `starship-obsidian.toml`. Fail-injection: introduce a bad key in a copy, confirm `validate.sh` returns `ok=false` with a usable error.
3. **Performance debug.** Run `STARSHIP_LOG=trace starship timings -c <path>` against the main config. Skill identifies the slowest module(s) and proposes a targeted change (raise `command_timeout`, gate a module behind a directory check, etc.).
4. **Safe edit, dirty state.** Make an unstaged change in the dotfiles worktree, then ask the skill to add a module. `probe.sh` reports `dirty=true, edit_mode=patch-only`. Skill produces a minimal patch, runs `validate.sh`, shows the diff. Doesn't touch unrelated changes.
5. **Safe edit, clean state.** Same worktree, clean. `probe.sh` reports `edit_mode=broader-allowed`. Skill still patches by default; broader refactor only when explicitly asked.
6. **Trigger reliability.** Open a fresh session, mention "my prompt is slow" or "tweak my starship". The skill description fires the skill without manual invocation.

## Out of Scope (v1)

- Generating configs from scratch / preset-selection workflow.
- `tomlkit` / `taplo` integration (Python dependencies via `uv` deferred until a real case shows Starship CLI errors aren't precise enough).
- Community fixture corpus, metadata schemas, recipe folders.
- Cross-shell deep coverage beyond fish (bash/zsh/PowerShell/Nushell get a one-liner pointer to `starship init <shell>` in `cli-commands.md`).
- Slash-command wrapper.
- Auto-capturing missing patterns as upstream issues.

## Reference Materials

- Research report: `~/Downloads/Research Report on a CLI Agent Skill for Starship Prompt Configuration.md`
- Real-world configs: `~/pickleton/repos/dotfiles/worktrees/main/config/starship*.toml`
- Fish init: `~/pickleton/repos/dotfiles/worktrees/main/config/fish/conf.d/starship-init.fish`
- Starship docs: <https://starship.rs/config/>, <https://starship.rs/advanced-config/>, <https://starship.rs/faq/>
- CLI source: <https://github.com/starship/starship/blob/master/src/main.rs>
- Schema URL: <https://starship.rs/config-schema.json>
