# Starship Skill Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship v1 of the `starship` skill under `plugins/dev-tools/skills/starship/` with three deterministic shell scripts (probe, validate, diff-default), three reference docs (CLI commands, fish integration, font/glyph diagnostics), and a SKILL.md that ties them together. Anchor v1 success to real configs in `~/pickleton/repos/dotfiles`.

**Architecture:** SKILL.md drives the workflow. Three bash scripts in `scripts/` produce `key=value` output the agent parses to make deterministic decisions (where is the config, can we edit it broadly, did the edit produce a valid config). Three reference files in `references/` provide progressive disclosure for CLI commands, fish-specific behavior, and font/glyph troubleshooting. Tests for each script live in `tests/`, use tempdir fixtures, and run with plain bash.

**Tech Stack:** Bash, `starship` CLI (1.24+), `git`. No Python, no `tomlkit`, no `taplo` in v1.

---

## Critical knowledge from spec verification

These were discovered during plan-writing and override or refine the spec:

1. **`starship print-config` does NOT take a `-c <path>` flag.** It reads from `$STARSHIP_CONFIG` (or default location). All scripts must invoke as `STARSHIP_CONFIG="$path" starship print-config` rather than `starship print-config -c "$path"`. Same applies to `prompt`, `explain`, `module`, `timings`.
2. **Subcommand inventory** (verified against `starship 1.24.2`): `bug-report`, `completions`, `config` (mutator — avoid), `explain`, `init`, `module`, `preset`, `print-config`, `prompt`, `session` (internal), `timings`, `toggle`. The `toggle` subcommand can flip a module on/off in-place; v1 documents but does not script around it.
3. **Script invocation pattern from agent-meta/park:** frontmatter declares `allowed-tools: Bash(scripts/<name>.sh)`, SKILL.md links them with relative paths, and Claude resolves the actual path from the skill directory at runtime.

---

## File Structure

```
plugins/dev-tools/skills/starship/
├── SKILL.md                           # ~200 lines, written last
├── references/
│   ├── cli-commands.md                # Subcommand catalog + env vars + schema URL
│   ├── fish-integration.md            # Fish prompt lifecycle, transience, right_format
│   └── font-glyphs.md                 # locale → emoji font → Nerd Font ladder
├── scripts/
│   ├── probe.sh                       # Locate effective config + git state
│   ├── validate.sh                    # `starship print-config` gate
│   └── diff-default.sh                # Config vs defaults as unified diff
└── tests/
    ├── lib.sh                         # Shared bash test helpers
    ├── probe.test.sh                  # Tests for probe.sh
    ├── validate.test.sh               # Tests for validate.sh
    └── diff-default.test.sh           # Tests for diff-default.sh
```

---

## Task 1: Create skeleton

**Files:**
- Create: `plugins/dev-tools/skills/starship/SKILL.md` (placeholder)
- Create: `plugins/dev-tools/skills/starship/references/.gitkeep`
- Create: `plugins/dev-tools/skills/starship/scripts/.gitkeep`
- Create: `plugins/dev-tools/skills/starship/tests/.gitkeep`

- [ ] **Step 1: Create directories and placeholder SKILL.md**

```bash
cd ~/pickleton/repos/pickled-claude-plugins/worktrees/starship-skill
mkdir -p plugins/dev-tools/skills/starship/{references,scripts,tests}
touch plugins/dev-tools/skills/starship/references/.gitkeep
touch plugins/dev-tools/skills/starship/scripts/.gitkeep
touch plugins/dev-tools/skills/starship/tests/.gitkeep
```

Write placeholder SKILL.md:

```markdown
---
name: starship
description: PLACEHOLDER — will be filled in Task 8.
---

# Starship (placeholder)

Implementation in progress.
```

- [ ] **Step 2: Verify the skill directory layout**

```bash
tree plugins/dev-tools/skills/starship
```

Expected: SKILL.md + three empty dirs with `.gitkeep` files.

- [ ] **Step 3: Commit**

```bash
git add plugins/dev-tools/skills/starship/
git commit -m "feat(dev-tools): scaffold starship skill directory"
```

---

## Task 2: Test helpers (`tests/lib.sh`)

**Files:**
- Create: `plugins/dev-tools/skills/starship/tests/lib.sh`

Shared helpers for the three test files. No external test framework — plain bash. The helpers provide `assert_eq`, `assert_contains`, `assert_exit`, plus a `run_in_tmpdir` setup helper that creates an isolated working directory.

- [ ] **Step 1: Write `tests/lib.sh`**

```bash
#!/usr/bin/env bash
# Shared test helpers for the starship skill scripts.
# Source this from each test file; do not invoke directly.

set -euo pipefail

# Counters for the running test file
TESTS_RUN=0
TESTS_FAILED=0

# Resolve script under test relative to the tests/ directory
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts" && pwd)"

assert_eq() {
  local label="$1" expected="$2" actual="$3"
  TESTS_RUN=$((TESTS_RUN + 1))
  if [ "$expected" = "$actual" ]; then
    printf "  PASS  %s\n" "$label"
  else
    TESTS_FAILED=$((TESTS_FAILED + 1))
    printf "  FAIL  %s\n        expected: %q\n        actual:   %q\n" "$label" "$expected" "$actual"
  fi
}

assert_contains() {
  local label="$1" needle="$2" haystack="$3"
  TESTS_RUN=$((TESTS_RUN + 1))
  if printf '%s' "$haystack" | grep -qF "$needle"; then
    printf "  PASS  %s\n" "$label"
  else
    TESTS_FAILED=$((TESTS_FAILED + 1))
    printf "  FAIL  %s\n        needle:   %q\n        haystack: %q\n" "$label" "$needle" "$haystack"
  fi
}

assert_exit() {
  local label="$1" expected="$2" actual="$3"
  TESTS_RUN=$((TESTS_RUN + 1))
  if [ "$expected" = "$actual" ]; then
    printf "  PASS  %s (exit %s)\n" "$label" "$actual"
  else
    TESTS_FAILED=$((TESTS_FAILED + 1))
    printf "  FAIL  %s expected exit %s, got %s\n" "$label" "$expected" "$actual"
  fi
}

# Extracts the value of a key=value line from script output.
# Usage: get_kv "$output" key
get_kv() {
  local output="$1" key="$2"
  printf '%s\n' "$output" | awk -F= -v k="$key" '$1==k{ $1=""; sub(/^=/,""); print; exit }'
}

# Run a function in a fresh tmpdir; cleanup on exit.
run_in_tmpdir() {
  local fn="$1"
  local dir
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' RETURN
  ( cd "$dir" && "$fn" "$dir" )
}

# Print summary and set exit code. Call at the end of each test file.
finish_tests() {
  printf "\n  %d run, %d failed\n" "$TESTS_RUN" "$TESTS_FAILED"
  if [ "$TESTS_FAILED" -gt 0 ]; then
    exit 1
  fi
}
```

- [ ] **Step 2: Verify `lib.sh` is sourceable**

```bash
bash -c 'source plugins/dev-tools/skills/starship/tests/lib.sh && type assert_eq'
```

Expected: prints `assert_eq is a function`, exits 0.

- [ ] **Step 3: Commit**

```bash
git add plugins/dev-tools/skills/starship/tests/lib.sh
git rm plugins/dev-tools/skills/starship/tests/.gitkeep
git commit -m "feat(dev-tools): add starship test helper lib"
```

---

## Task 3: `probe.sh` — locate config + git state

**Files:**
- Create: `plugins/dev-tools/skills/starship/scripts/probe.sh`
- Create: `plugins/dev-tools/skills/starship/tests/probe.test.sh`

Single source of truth for "where is the effective Starship config and how risky is it to edit?" Output is `key=value` lines.

### Output contract

```
config_path=<the path that would be read by starship>
real_path=<symlinks resolved>
exists=true|false
in_worktree=true|false
repo_root=<git toplevel, only when in_worktree=true>
tracked=true|false
dirty=true|false
branch=<current branch, only when in_worktree=true>
edit_mode=patch-only|broader-allowed
```

When `exists=false`: only `config_path` and `exists` are emitted; `edit_mode=patch-only` is still emitted (no file means no broader edit safety).

### Edit mode rules

- `in_worktree=false` → `patch-only`
- `in_worktree=true, tracked=false` → `patch-only`
- `in_worktree=true, tracked=true, dirty=true` → `patch-only`
- `in_worktree=true, tracked=true, dirty=false` → `broader-allowed`

- [ ] **Step 1: Write the failing tests (`tests/probe.test.sh`)**

```bash
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/lib.sh"

PROBE="$SCRIPTS_DIR/probe.sh"

test_missing_file() {
  local dir="$1"
  STARSHIP_CONFIG="$dir/nope.toml" output=$(bash "$PROBE")
  assert_eq "missing: exists=false" "false" "$(get_kv "$output" exists)"
  assert_eq "missing: edit_mode=patch-only" "patch-only" "$(get_kv "$output" edit_mode)"
}

test_outside_git() {
  local dir="$1"
  printf '# minimal\n' > "$dir/starship.toml"
  STARSHIP_CONFIG="$dir/starship.toml" output=$(bash "$PROBE")
  assert_eq "outside git: exists=true" "true" "$(get_kv "$output" exists)"
  assert_eq "outside git: in_worktree=false" "false" "$(get_kv "$output" in_worktree)"
  assert_eq "outside git: edit_mode=patch-only" "patch-only" "$(get_kv "$output" edit_mode)"
}

test_in_git_untracked() {
  local dir="$1"
  ( cd "$dir" && git init -q -b main && git config user.email t@t && git config user.name t )
  printf '# minimal\n' > "$dir/starship.toml"
  STARSHIP_CONFIG="$dir/starship.toml" output=$(bash "$PROBE")
  assert_eq "untracked: in_worktree=true" "true" "$(get_kv "$output" in_worktree)"
  assert_eq "untracked: tracked=false" "false" "$(get_kv "$output" tracked)"
  assert_eq "untracked: edit_mode=patch-only" "patch-only" "$(get_kv "$output" edit_mode)"
}

test_in_git_tracked_clean() {
  local dir="$1"
  ( cd "$dir" && git init -q -b main && git config user.email t@t && git config user.name t )
  printf '# minimal\n' > "$dir/starship.toml"
  ( cd "$dir" && git add starship.toml && git commit -q -m init )
  STARSHIP_CONFIG="$dir/starship.toml" output=$(bash "$PROBE")
  assert_eq "clean: tracked=true" "true" "$(get_kv "$output" tracked)"
  assert_eq "clean: dirty=false" "false" "$(get_kv "$output" dirty)"
  assert_eq "clean: edit_mode=broader-allowed" "broader-allowed" "$(get_kv "$output" edit_mode)"
}

test_in_git_tracked_dirty() {
  local dir="$1"
  ( cd "$dir" && git init -q -b main && git config user.email t@t && git config user.name t )
  printf '# minimal\n' > "$dir/starship.toml"
  ( cd "$dir" && git add starship.toml && git commit -q -m init )
  printf '# changed\n' >> "$dir/starship.toml"
  STARSHIP_CONFIG="$dir/starship.toml" output=$(bash "$PROBE")
  assert_eq "dirty: tracked=true" "true" "$(get_kv "$output" tracked)"
  assert_eq "dirty: dirty=true" "true" "$(get_kv "$output" dirty)"
  assert_eq "dirty: edit_mode=patch-only" "patch-only" "$(get_kv "$output" edit_mode)"
}

test_symlink_resolved_into_repo() {
  local dir="$1"
  mkdir "$dir/repo" "$dir/elsewhere"
  ( cd "$dir/repo" && git init -q -b main && git config user.email t@t && git config user.name t )
  printf '# minimal\n' > "$dir/repo/starship.toml"
  ( cd "$dir/repo" && git add starship.toml && git commit -q -m init )
  ln -s "$dir/repo/starship.toml" "$dir/elsewhere/starship.toml"
  STARSHIP_CONFIG="$dir/elsewhere/starship.toml" output=$(bash "$PROBE")
  assert_eq "symlink: in_worktree=true" "true" "$(get_kv "$output" in_worktree)"
  assert_eq "symlink: edit_mode=broader-allowed" "broader-allowed" "$(get_kv "$output" edit_mode)"
  assert_contains "symlink: real_path resolves into repo" "/repo/starship.toml" "$(get_kv "$output" real_path)"
}

run_in_tmpdir test_missing_file
run_in_tmpdir test_outside_git
run_in_tmpdir test_in_git_untracked
run_in_tmpdir test_in_git_tracked_clean
run_in_tmpdir test_in_git_tracked_dirty
run_in_tmpdir test_symlink_resolved_into_repo

finish_tests
```

- [ ] **Step 2: Run tests to verify they fail**

```bash
chmod +x plugins/dev-tools/skills/starship/tests/probe.test.sh
bash plugins/dev-tools/skills/starship/tests/probe.test.sh
```

Expected: tests fail because `scripts/probe.sh` doesn't exist yet.

- [ ] **Step 3: Write `scripts/probe.sh`**

```bash
#!/usr/bin/env bash
# probe.sh — locate the effective Starship config and report git state.
# Outputs key=value lines on stdout. See SKILL.md for the contract.

set -euo pipefail

resolve_real_path() {
  local p="$1"
  if command -v readlink >/dev/null 2>&1 && readlink -f / >/dev/null 2>&1; then
    readlink -f "$p" 2>/dev/null || printf '%s' "$p"
    return
  fi
  if command -v realpath >/dev/null 2>&1; then
    realpath "$p" 2>/dev/null || printf '%s' "$p"
    return
  fi
  # Fallback: cd + pwd -P. Only works if the file's parent dir exists.
  local dir base
  dir=$(dirname "$p")
  base=$(basename "$p")
  if [ -d "$dir" ]; then
    printf '%s/%s' "$(cd "$dir" && pwd -P)" "$base"
  else
    printf '%s' "$p"
  fi
}

config_path="${STARSHIP_CONFIG:-$HOME/.config/starship.toml}"
printf 'config_path=%s\n' "$config_path"

if [ ! -e "$config_path" ]; then
  printf 'exists=false\n'
  printf 'edit_mode=patch-only\n'
  exit 0
fi

real_path=$(resolve_real_path "$config_path")
printf 'real_path=%s\n' "$real_path"
printf 'exists=true\n'

real_dir=$(dirname "$real_path")
in_worktree=false
if git -C "$real_dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  in_worktree=true
fi
printf 'in_worktree=%s\n' "$in_worktree"

if [ "$in_worktree" != "true" ]; then
  printf 'edit_mode=patch-only\n'
  exit 0
fi

repo_root=$(git -C "$real_dir" rev-parse --show-toplevel)
printf 'repo_root=%s\n' "$repo_root"

branch=$(git -C "$real_dir" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
printf 'branch=%s\n' "$branch"

tracked=false
if git -C "$real_dir" ls-files --error-unmatch -- "$real_path" >/dev/null 2>&1; then
  tracked=true
fi
printf 'tracked=%s\n' "$tracked"

dirty=false
if [ "$tracked" = "true" ]; then
  porcelain=$(git -C "$real_dir" status --porcelain -- "$real_path")
  if [ -n "$porcelain" ]; then
    dirty=true
  fi
fi
printf 'dirty=%s\n' "$dirty"

edit_mode=patch-only
if [ "$tracked" = "true" ] && [ "$dirty" = "false" ]; then
  edit_mode=broader-allowed
fi
printf 'edit_mode=%s\n' "$edit_mode"
```

- [ ] **Step 4: Make script executable and run tests**

```bash
chmod +x plugins/dev-tools/skills/starship/scripts/probe.sh
bash plugins/dev-tools/skills/starship/tests/probe.test.sh
```

Expected: all tests pass, `0 failed`.

- [ ] **Step 5: Smoke test against Josh's real configs**

```bash
STARSHIP_CONFIG=~/pickleton/repos/dotfiles/worktrees/main/config/starship.toml \
  bash plugins/dev-tools/skills/starship/scripts/probe.sh
```

Expected output includes `exists=true`, `in_worktree=true`, `edit_mode=broader-allowed` (or `patch-only` if the dotfiles worktree happens to be dirty — either is correct depending on state).

```bash
STARSHIP_CONFIG=~/.config/starship.toml \
  bash plugins/dev-tools/skills/starship/scripts/probe.sh
```

Expected: `real_path` resolves to `pickleton/repos/dotfiles/...` (the symlink target).

- [ ] **Step 6: Commit**

```bash
git add plugins/dev-tools/skills/starship/scripts/probe.sh \
        plugins/dev-tools/skills/starship/tests/probe.test.sh
git commit -m "feat(dev-tools): add starship probe.sh script with tests"
```

---

## Task 4: `validate.sh` — `starship print-config` gate

**Files:**
- Create: `plugins/dev-tools/skills/starship/scripts/validate.sh`
- Create: `plugins/dev-tools/skills/starship/tests/validate.test.sh`

Validate a config file by running `STARSHIP_CONFIG=<path> starship print-config` and reporting the result.

### Output contract

On success:

```
ok=true
```

On failure:

```
ok=false
error<<STARSHIP_ERR
<full stderr from starship>
STARSHIP_ERR
```

The heredoc-style framing (`error<<STARSHIP_ERR`) keeps multi-line errors readable and unambiguous to parse.

- [ ] **Step 1: Write failing tests (`tests/validate.test.sh`)**

```bash
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/lib.sh"

VALIDATE="$SCRIPTS_DIR/validate.sh"

if ! command -v starship >/dev/null 2>&1; then
  echo "SKIP: starship CLI not on PATH"
  exit 0
fi

test_valid_minimal() {
  local dir="$1"
  printf 'add_newline = false\n' > "$dir/starship.toml"
  output=$(bash "$VALIDATE" "$dir/starship.toml")
  assert_eq "valid: ok=true" "true" "$(get_kv "$output" ok)"
}

test_valid_with_module() {
  local dir="$1"
  cat > "$dir/starship.toml" <<EOF
add_newline = false
[character]
success_symbol = "[>](bold green)"
EOF
  output=$(bash "$VALIDATE" "$dir/starship.toml")
  assert_eq "valid module: ok=true" "true" "$(get_kv "$output" ok)"
}

test_invalid_toml() {
  local dir="$1"
  printf 'this is not = = = valid toml\n' > "$dir/starship.toml"
  set +e
  output=$(bash "$VALIDATE" "$dir/starship.toml" 2>&1)
  rc=$?
  set -e
  assert_exit "invalid toml: exit non-zero" "1" "$rc"
  assert_contains "invalid toml: ok=false" "ok=false" "$output"
  assert_contains "invalid toml: error block opens" "error<<STARSHIP_ERR" "$output"
  assert_contains "invalid toml: error block closes" "STARSHIP_ERR" "$output"
}

test_missing_file() {
  set +e
  output=$(bash "$VALIDATE" /nonexistent/starship.toml 2>&1)
  rc=$?
  set -e
  assert_exit "missing: exit non-zero" "1" "$rc"
  assert_contains "missing: ok=false" "ok=false" "$output"
}

test_no_arg() {
  set +e
  output=$(bash "$VALIDATE" 2>&1)
  rc=$?
  set -e
  assert_exit "no arg: exit non-zero" "2" "$rc"
  assert_contains "no arg: usage hint" "Usage:" "$output"
}

run_in_tmpdir test_valid_minimal
run_in_tmpdir test_valid_with_module
run_in_tmpdir test_invalid_toml
test_missing_file
test_no_arg

finish_tests
```

- [ ] **Step 2: Run tests to verify they fail**

```bash
chmod +x plugins/dev-tools/skills/starship/tests/validate.test.sh
bash plugins/dev-tools/skills/starship/tests/validate.test.sh
```

Expected: tests fail because `scripts/validate.sh` doesn't exist yet.

- [ ] **Step 3: Write `scripts/validate.sh`**

```bash
#!/usr/bin/env bash
# validate.sh — run `starship print-config` against a config file and report ok/error.
# See SKILL.md for the output contract.

set -uo pipefail

usage() {
  cat <<EOF
Usage: $0 <path-to-starship.toml>

Runs \`STARSHIP_CONFIG=<path> starship print-config\` and reports whether
Starship accepts the file. Output is key=value plus a heredoc-framed error.
EOF
}

if [ $# -lt 1 ]; then
  usage >&2
  exit 2
fi

config="$1"

if [ ! -e "$config" ]; then
  printf 'ok=false\n'
  printf 'error<<STARSHIP_ERR\nfile does not exist: %s\nSTARSHIP_ERR\n' "$config"
  exit 1
fi

if ! command -v starship >/dev/null 2>&1; then
  printf 'ok=false\n'
  printf 'error<<STARSHIP_ERR\nstarship CLI not found on PATH\nSTARSHIP_ERR\n'
  exit 1
fi

if err=$(STARSHIP_CONFIG="$config" starship print-config 2>&1 >/dev/null); then
  printf 'ok=true\n'
  exit 0
else
  printf 'ok=false\n'
  printf 'error<<STARSHIP_ERR\n%s\nSTARSHIP_ERR\n' "$err"
  exit 1
fi
```

- [ ] **Step 4: Make script executable and run tests**

```bash
chmod +x plugins/dev-tools/skills/starship/scripts/validate.sh
bash plugins/dev-tools/skills/starship/tests/validate.test.sh
```

Expected: all tests pass.

- [ ] **Step 5: Smoke test against Josh's real configs**

```bash
for f in ~/pickleton/repos/dotfiles/worktrees/main/config/starship*.toml; do
  echo "=== $f ==="
  bash plugins/dev-tools/skills/starship/scripts/validate.sh "$f"
done
```

Expected: `ok=true` for all three configs.

- [ ] **Step 6: Commit**

```bash
git add plugins/dev-tools/skills/starship/scripts/validate.sh \
        plugins/dev-tools/skills/starship/tests/validate.test.sh
git commit -m "feat(dev-tools): add starship validate.sh script with tests"
```

---

## Task 5: `diff-default.sh` — config vs Starship defaults

**Files:**
- Create: `plugins/dev-tools/skills/starship/scripts/diff-default.sh`
- Create: `plugins/dev-tools/skills/starship/tests/diff-default.test.sh`

Diff a user's config against `starship print-config --default`. Stdout is unified diff. Exit 0 on success, non-zero on starship error.

- [ ] **Step 1: Write failing tests**

```bash
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/lib.sh"

DIFF_DEFAULT="$SCRIPTS_DIR/diff-default.sh"

if ! command -v starship >/dev/null 2>&1; then
  echo "SKIP: starship CLI not on PATH"
  exit 0
fi

test_default_config_yields_empty_diff() {
  local dir="$1"
  starship print-config --default > "$dir/starship.toml"
  set +e
  output=$(bash "$DIFF_DEFAULT" "$dir/starship.toml")
  rc=$?
  set -e
  assert_exit "default config: exit 0" "0" "$rc"
  assert_eq "default config: empty diff" "" "$output"
}

test_modified_config_yields_diff() {
  local dir="$1"
  cat > "$dir/starship.toml" <<EOF
add_newline = false
[character]
success_symbol = "[CUSTOM_MARKER](bold green)"
EOF
  set +e
  output=$(bash "$DIFF_DEFAULT" "$dir/starship.toml")
  rc=$?
  set -e
  assert_exit "modified: exit 0" "0" "$rc"
  assert_contains "modified: diff mentions CUSTOM_MARKER" "CUSTOM_MARKER" "$output"
}

test_invalid_config_errors() {
  local dir="$1"
  printf 'this is not = = = valid toml\n' > "$dir/starship.toml"
  set +e
  output=$(bash "$DIFF_DEFAULT" "$dir/starship.toml" 2>&1)
  rc=$?
  set -e
  assert_exit "invalid: non-zero exit" "1" "$rc"
}

test_no_arg() {
  set +e
  output=$(bash "$DIFF_DEFAULT" 2>&1)
  rc=$?
  set -e
  assert_exit "no arg: exit 2" "2" "$rc"
  assert_contains "no arg: usage hint" "Usage:" "$output"
}

run_in_tmpdir test_default_config_yields_empty_diff
run_in_tmpdir test_modified_config_yields_diff
run_in_tmpdir test_invalid_config_errors
test_no_arg

finish_tests
```

- [ ] **Step 2: Run tests to verify they fail**

```bash
chmod +x plugins/dev-tools/skills/starship/tests/diff-default.test.sh
bash plugins/dev-tools/skills/starship/tests/diff-default.test.sh
```

Expected: failures because the script doesn't exist.

- [ ] **Step 3: Write `scripts/diff-default.sh`**

```bash
#!/usr/bin/env bash
# diff-default.sh — emit a unified diff of the user's effective Starship config
# vs `starship print-config --default`.
#
# stdout: unified diff (empty when identical to defaults)
# exit 0: produced a diff (or no diff)
# exit 1: starship rejected the config
# exit 2: usage error

set -uo pipefail

usage() {
  cat <<EOF
Usage: $0 <path-to-starship.toml>

Emits a unified diff comparing the user's effective config to Starship defaults.
Empty stdout means the config is equivalent to defaults.
EOF
}

if [ $# -lt 1 ]; then
  usage >&2
  exit 2
fi

config="$1"

if [ ! -e "$config" ]; then
  printf 'file does not exist: %s\n' "$config" >&2
  exit 1
fi

if ! command -v starship >/dev/null 2>&1; then
  printf 'starship CLI not found on PATH\n' >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if ! STARSHIP_CONFIG="$config" starship print-config > "$tmp/effective.toml" 2>"$tmp/err"; then
  printf 'starship rejected the config:\n' >&2
  cat "$tmp/err" >&2
  exit 1
fi

if ! starship print-config --default > "$tmp/default.toml" 2>"$tmp/err"; then
  printf 'starship failed to print defaults:\n' >&2
  cat "$tmp/err" >&2
  exit 1
fi

# diff returns 1 when files differ — that's a successful diff, not a script failure.
diff -u "$tmp/default.toml" "$tmp/effective.toml" || true
exit 0
```

- [ ] **Step 4: Make script executable and run tests**

```bash
chmod +x plugins/dev-tools/skills/starship/scripts/diff-default.sh
bash plugins/dev-tools/skills/starship/tests/diff-default.test.sh
```

Expected: all tests pass.

- [ ] **Step 5: Smoke test against Josh's real configs**

```bash
bash plugins/dev-tools/skills/starship/scripts/diff-default.sh \
  ~/pickleton/repos/dotfiles/worktrees/main/config/starship-agent.toml | head -40
```

Expected: a diff showing the customizations in `starship-agent.toml`.

- [ ] **Step 6: Commit**

```bash
git add plugins/dev-tools/skills/starship/scripts/diff-default.sh \
        plugins/dev-tools/skills/starship/tests/diff-default.test.sh
git rm plugins/dev-tools/skills/starship/scripts/.gitkeep
git commit -m "feat(dev-tools): add starship diff-default.sh script with tests"
```

---

## Task 6: `references/cli-commands.md`

**Files:**
- Create: `plugins/dev-tools/skills/starship/references/cli-commands.md`

Reference document covering the Starship CLI surface relevant to v1. Treat as user-facing documentation; the agent loads it on demand when running commands.

- [ ] **Step 1: Write `references/cli-commands.md`**

````markdown
# Starship CLI Commands Reference

This is a curated subset focused on the workflows the `starship` skill drives. For the full surface, run `starship help` or read the source at <https://github.com/starship/starship/blob/master/src/main.rs>.

## Selecting a config file

Starship reads `$STARSHIP_CONFIG` (full path) if set, otherwise `~/.config/starship.toml`. None of the subcommands take a `-c <path>` flag. To run any command against a specific config:

```sh
STARSHIP_CONFIG="$path" starship <subcommand>
```

## Subcommands

### `starship explain`

Explains the modules currently visible in the prompt. Honors `description` fields on `[env_var]` and `[custom]` modules — they show up in `explain` output, which makes them a self-documentation surface worth populating.

```sh
STARSHIP_CONFIG=~/.config/starship.toml starship explain
```

Useful flags: `--terminal-width`, `--path`, `--cmd-duration`. See `starship explain --help`.

### `starship print-config`

Prints the computed effective configuration after merging defaults and user overrides.

```sh
STARSHIP_CONFIG="$path" starship print-config           # effective
STARSHIP_CONFIG="$path" starship print-config --default # baseline (ignores user config)
```

Use this both as a validator (non-zero exit means TOML or schema problem) and as the input for "what does this config do vs default?" workflows. The skill's `scripts/validate.sh` and `scripts/diff-default.sh` wrap it.

### `starship prompt`

Renders the prompt non-interactively. Use it to preview a proposed edit before applying.

```sh
STARSHIP_CONFIG="$path" starship prompt                 # left prompt
STARSHIP_CONFIG="$path" starship prompt --right         # right prompt
STARSHIP_CONFIG="$path" starship prompt --continuation  # continuation prompt
```

Optional context flags reproduce realistic conditions: `--status`, `--cmd-duration`, `--path`, `--logical-path`, `--jobs`, `--keymap`, `--terminal-width`.

### `starship module <name>`

Renders a single module's output. Excellent for narrowing down "why does this module look weird?" without rendering the rest of the prompt.

```sh
STARSHIP_CONFIG="$path" starship module git_status
```

Pair with `STARSHIP_LOG=trace` for verbose diagnosis.

### `starship timings`

Reports per-module timing for the active prompt. The first tool to reach for when the prompt feels slow.

```sh
STARSHIP_CONFIG="$path" STARSHIP_LOG=trace starship timings
```

### `starship bug-report`

Generates a pre-populated GitHub issue body with config + environment. Use as escalation when local diagnosis fails.

### `starship init <shell>`

Emits the shell-integration snippet. Each shell has a stable invocation:

```sh
starship init bash                  # eval "$(...)"
starship init zsh                   # eval "$(...)"
starship init fish                  # | source
starship init pwsh                  # Invoke-Expression
starship init nu                    # nu-specific
starship init elvish                # eval (...)
starship init tcsh                  # eval `...`
starship init xonsh                 # exec(...)
starship init cmd                   # via Clink
```

Add `--print-full-init` to inspect the full generated init function rather than the lazy-loading stub. Useful when debugging hooks.

### `starship preset [--list | <name>]`

Lists or prints an official preset. Use as a starting point for redesign workflows; v1 of the skill does not script around this.

```sh
starship preset --list
starship preset nerd-font-symbols
starship preset nerd-font-symbols --output ~/.config/starship.toml  # writes to file
```

### `starship toggle <module> [<key>]`

Flips a boolean key on a module (default key is `disabled`). Mutates the config file in place. The skill **avoids** this in favor of explicit Edit + diff, but it's worth knowing about.

### `starship config` (avoid)

Edits the configuration file in place. Avoid in favor of Read + Edit + visible diff. Documented here only so the agent recognizes it when reading other examples.

## Environment variables

| Variable | Purpose |
|---|---|
| `STARSHIP_CONFIG` | Full path to the config file. Overrides the default `~/.config/starship.toml`. |
| `STARSHIP_LOG` | Logging level. `trace` is the most useful diagnostic level; pair with `timings` and `module`. |
| `STARSHIP_CACHE` | Directory for Starship's cache. Default `${XDG_CACHE_HOME:-~/.cache}/starship`. |
| `STARSHIP_SHELL` | Tells Starship which shell is invoking it. Set automatically by `starship init`; rarely set manually. |

## Schema URL

The published JSON schema lives at <https://starship.rs/config-schema.json>. Some editors (VS Code with the Even Better TOML extension, Helix with the LSP) consume it directly via the `"$schema"` line at the top of `starship.toml`:

```toml
"$schema" = 'https://starship.rs/config-schema.json'
```

v1 does not use this for validation (Starship's own CLI is the validator), but the skill should suggest the line when generating or templating configs.

## Performance knobs

| Knob | Scope | Purpose |
|---|---|---|
| `scan_timeout` | root | Maximum time Starship spends scanning the working directory for trigger files. |
| `command_timeout` | root | Maximum time any module-spawned external command may run. |
| `ignore_timeout` | per `[custom]` module | Exempt this custom module from the global `command_timeout`. Use sparingly. |
| `cmd_duration.min_time` | `[cmd_duration]` module | Threshold below which the previous command's duration is hidden. Ergonomics, not Starship's own performance. |
````

- [ ] **Step 2: Verify markdown is well-formed**

```bash
test -f plugins/dev-tools/skills/starship/references/cli-commands.md && \
  wc -l plugins/dev-tools/skills/starship/references/cli-commands.md
```

Expected: file exists, ~120 lines.

- [ ] **Step 3: Commit**

```bash
git add plugins/dev-tools/skills/starship/references/cli-commands.md
git rm plugins/dev-tools/skills/starship/references/.gitkeep
git commit -m "feat(dev-tools): add starship cli-commands reference"
```

---

## Task 7: `references/fish-integration.md`

**Files:**
- Create: `plugins/dev-tools/skills/starship/references/fish-integration.md`

- [ ] **Step 1: Write `references/fish-integration.md`**

````markdown
# Starship + Fish Integration

Fish integrates Starship through three prompt functions and an optional transient-prompt machinery. Starship adds a fish-specific layer on top via its `enable_transience` helper.

## Fish prompt lifecycle

Fish renders the prompt by calling, in order:

| Function | Purpose | Constraints |
|---|---|---|
| `fish_mode_prompt` | Renders the vi-mode indicator (when vi-mode is on). Called before `fish_prompt`. | Single line in practice. |
| `fish_prompt` | Main prompt. Multi-line OK. Called for every redraw. | This is what `starship init fish` overrides. |
| `fish_right_prompt` | Right-aligned prompt. **Single-line only.** Hidden when the input wraps. | Required for `right_format` to render. |

If `right_format` in `starship.toml` is non-empty but the right prompt never appears, the cause is usually one of: the line wrapped, or fish doesn't call `fish_right_prompt` (e.g. a plugin overrode it).

## Installing

```fish
# ~/.config/fish/config.fish, or a conf.d/*.fish snippet
starship init fish | source
```

`conf.d/*.fish` snippets are loaded in alphabetical order before `config.fish`. A common pattern in dotfiles is `conf.d/starship-init.fish` containing only the init line (and optionally `STARSHIP_CONFIG` selection logic).

### Selecting a config per context

Set `STARSHIP_CONFIG` before `starship init` runs:

```fish
# conf.d/starship-init.fish
if set -q SOME_CONTEXT
    set -gx STARSHIP_CONFIG ~/.config/starship-other.toml
end
starship init fish | source
```

Reload by sourcing the file or starting a fresh shell.

## Transient prompts

Transient prompts replace the prompt of a previously-executed command with a shortened version. Fish has a built-in transient mechanism via `fish_transient_prompt` and the `--final-rendering` argument to `fish_right_prompt`. Starship layers helpers on top:

| Helper | Effect |
|---|---|
| `enable_transience` | Turn on Starship's fish transient prompt machinery. Place after `starship init fish | source`. |
| `disable_transience` | Turn it off. |
| `starship_transient_prompt_func` | The function used to render the transient left prompt. Override to customize. |
| `starship_transient_rprompt_func` | Same, for the right prompt. |

Minimal transient setup:

```fish
starship init fish | source
enable_transience
```

Customizing the transient symbol:

```fish
starship init fish | source

function starship_transient_prompt_func
    starship module character
end

enable_transience
```

## right_format constraints

`right_format` is supported in fish, but:

1. Single-line only (a fish constraint, not Starship's).
2. Hidden when the user's input would collide with it.
3. Some terminals render long right-prompts with width artifacts; check rendering before adding many modules to `right_format`.

## Common pitfalls

- **`starship init fish` not in `conf.d`**: works in `config.fish` but adds startup latency on every interactive shell. `conf.d/starship-init.fish` keeps it discoverable.
- **`STARSHIP_CONFIG` set in `config.fish` but read before `conf.d`**: fish loads `conf.d/*` *before* `config.fish`. Set `STARSHIP_CONFIG` in `conf.d/` (or earlier) to make sure `starship init` sees it.
- **Right prompt appears in regular shells but not in transient mode**: confirm `enable_transience` is called *after* `starship init fish | source`.
````

- [ ] **Step 2: Commit**

```bash
git add plugins/dev-tools/skills/starship/references/fish-integration.md
git commit -m "feat(dev-tools): add starship fish-integration reference"
```

---

## Task 8: `references/font-glyphs.md`

**Files:**
- Create: `plugins/dev-tools/skills/starship/references/font-glyphs.md`

- [ ] **Step 1: Write `references/font-glyphs.md`**

````markdown
# Font and Glyph Diagnostics

Missing-glyph and broken-icon reports almost always come from one of three layers. Diagnose top-down.

## Three-layer ladder

### Layer 1: Locale

```sh
locale          # confirm LANG/LC_* are UTF-8 variants
echo $LANG      # e.g. en_US.UTF-8
```

If the locale isn't UTF-8, fix that first. Multibyte characters (which most Starship symbols are) won't render correctly otherwise.

### Layer 2: Emoji font

Many Starship symbols are emoji. The OS needs an emoji font available system-wide:

| OS | Default emoji font |
|---|---|
| macOS | Apple Color Emoji (preinstalled) |
| Linux | Noto Color Emoji (often a separate package) |
| Windows | Segoe UI Emoji (preinstalled) |

Quick test with a known emoji:

```sh
printf '\xf0\x9f\x9a\x80\n'   # 🚀
```

If a tofu box appears instead, install the emoji font (Linux: `noto-fonts-emoji`).

### Layer 3: Nerd Font

Most Starship presets use icons from Nerd Fonts. The terminal must be configured to display a Nerd Font (or a Nerd Font Mono variant — see below).

Quick test:

```sh
printf '  \n'   #     (powerline arrow, Apple logo, git branch)
```

Tofu boxes for these means the terminal isn't rendering a Nerd Font.

## Mono vs non-mono

Nerd Fonts ship two variants:

| Variant | When to use |
|---|---|
| `Nerd Font Mono` | Terminals that enforce one cell per glyph. Glyphs are squeezed into a single cell. Best in vanilla terminals. |
| `Nerd Font` (proportional) | Terminals that allow glyphs to span 1.5–2 cells (e.g. Kitty with `disable_ligatures` off). Glyphs render at native width but break alignment in some terminals. |

Default to `*Nerd Font Mono` unless you've confirmed your terminal handles double-width glyphs cleanly.

## Symbols-only fallback

For systems where the primary font isn't a Nerd Font but icon fallback is desired, `Symbols Nerd Font` (or `Symbols Nerd Font Mono`) is a glyph-only Nerd Font designed to be configured as a font-fallback in the terminal. Configure it as a fallback in your terminal's font config so the primary font handles letters and the fallback handles glyphs.

## Powerline gap workaround

Some terminal+font combinations render powerline arrows (`` and friends) with a visible vertical gap between segments. Causes vary (line height, font hinting, anti-aliasing). When a user reports this:

1. Confirm the gap by rendering `printf '\n'`.
2. If reproducible, switch to a text-only Starship preset:
   ```sh
   starship preset plain-text-symbols --output ~/.config/starship-plain.toml
   ```
3. Or selectively disable powerline-segmented modules (commonly `directory`, `git_branch`).

## Checklist for "missing icons" reports

- [ ] `locale` shows UTF-8.
- [ ] Emoji rendering test passes.
- [ ] Nerd Font glyph test passes.
- [ ] Terminal font is set to a Nerd Font (Mono variant unless known otherwise).
- [ ] If using fallback: primary font has Symbols Nerd Font configured as fallback.
- [ ] Tested in the actual terminal that has the issue (not a different one).
````

- [ ] **Step 2: Commit**

```bash
git add plugins/dev-tools/skills/starship/references/font-glyphs.md
git commit -m "feat(dev-tools): add starship font-glyphs reference"
```

---

## Task 9: `SKILL.md`

**Files:**
- Modify: `plugins/dev-tools/skills/starship/SKILL.md`

Now write the real SKILL.md, replacing the placeholder.

- [ ] **Step 1: Write the full SKILL.md**

````markdown
---
name: starship
description: Use when working with Starship prompt configuration — starship.toml files, slow prompts, missing glyphs/icons, custom modules, switching between configs via STARSHIP_CONFIG, or any debugging of what the prompt is showing. Also when editing Starship configs in dotfiles repos: enforces git-aware safe edits, comment preservation, and starship explain/print-config validation before changing anything.
allowed-tools: Bash(scripts/probe.sh), Bash(scripts/validate.sh), Bash(scripts/diff-default.sh)
---

# Starship Prompt Configuration

## Overview

[Starship](https://starship.rs) is a cross-shell prompt configured via TOML. This skill is for understanding, validating, debugging, and safely editing `starship.toml` files. Generation is secondary; default to interpreting and improving what already exists.

## Iron Rules

1. **Locate the effective config first.** Run [scripts/probe.sh](scripts/probe.sh). It honors `$STARSHIP_CONFIG`, falls back to `~/.config/starship.toml`, and resolves symlinks (common in dotfiles setups).
2. **Read before changing.** Always run `STARSHIP_CONFIG=<path> starship print-config` and `starship explain` against the effective config before proposing any edit. For prompt-issue reports, also run `STARSHIP_CONFIG=<path> STARSHIP_LOG=trace starship timings`.
3. **Check git state before editing.** [scripts/probe.sh](scripts/probe.sh) returns `edit_mode=patch-only` or `edit_mode=broader-allowed`. Apply the matrix in §5 below.
4. **Preserve comments.** Starship configs are dotfiles; comments encode user intent. Use Edit (precise `old_string` / `new_string` pairs scoped to small blocks), not regeneration. No `tomlkit` or other round-trip library is required for v1.
5. **Never use `starship config`** (the file mutator). Prefer Read + Edit + visible diff.

## 1. Locate the config

Always start here. Multi-config setups (per-context configs swapped via `STARSHIP_CONFIG`) are common — never assume there's only one config.

Run:

```sh
bash scripts/probe.sh
```

Or with an explicit path:

```sh
STARSHIP_CONFIG=/path/to/specific.toml bash scripts/probe.sh
```

The output is `key=value` lines:

```
config_path=/Users/me/.config/starship.toml
real_path=/Users/me/dotfiles/config/starship.toml
exists=true
in_worktree=true
repo_root=/Users/me/dotfiles
tracked=true
dirty=false
branch=main
edit_mode=broader-allowed
```

Use `real_path` (not `config_path`) for any subsequent file operation — it's the symlink-resolved location where edits actually land.

For shell-integration debugging, also check how the shell launches Starship (e.g., `~/.config/fish/conf.d/starship-init.fish` for fish — see [references/fish-integration.md](references/fish-integration.md)).

## 2. Explain the config

Two complementary views:

| Question | Tool |
|---|---|
| "What does this config compute to after defaults are merged in?" | `STARSHIP_CONFIG=<path> starship print-config` |
| "What does this config change vs Starship defaults?" | [scripts/diff-default.sh](scripts/diff-default.sh) |
| "What is the prompt currently showing, in human terms?" | `STARSHIP_CONFIG=<path> starship explain` |

For configs with `[custom]` or `[env_var]` modules, the `description` field on each module shows up in `starship explain` output. Treat `description` as a self-documentation surface — when adding or editing custom modules, populate it.

For full subcommand reference: [references/cli-commands.md](references/cli-commands.md).

## 3. Validate

After any edit (and proactively before broad changes), run:

```sh
bash scripts/validate.sh /path/to/starship.toml
```

- `ok=true` → Starship accepts the file.
- `ok=false` followed by `error<<STARSHIP_ERR ... STARSHIP_ERR` → the file was rejected, error block contains the reason.

Validation is layered: TOML syntax + Starship's own schema + module-specific rules, all in one `print-config` invocation. There is no need for separate TOML parsing or schema validation in v1.

If validate fails after an edit you made, **revert** rather than chasing the error blindly. Re-read the file, understand the error, then re-attempt with a smaller patch.

## 4. Preview & diagnose

### Render the prompt non-interactively

```sh
STARSHIP_CONFIG=<path> starship prompt                  # left
STARSHIP_CONFIG=<path> starship prompt --right          # right
STARSHIP_CONFIG=<path> starship prompt --continuation   # continuation
```

Pair with realistic context flags when relevant: `--status`, `--cmd-duration`, `--path`, `--jobs`, `--terminal-width`. Full list: [references/cli-commands.md](references/cli-commands.md).

### Render a single module

```sh
STARSHIP_CONFIG=<path> starship module git_status
```

### Performance debugging

Always reach for `timings` first:

```sh
STARSHIP_CONFIG=<path> STARSHIP_LOG=trace starship timings
```

The output ranks modules by elapsed time. Common hot spots:

| Symptom | Likely module | Fix |
|---|---|---|
| Slow only in large git repos | `git_status` | Raise `command_timeout`, simplify the format string, or disable the module on slow paths. |
| Slow only in `[custom]` modules | the named custom module | Audit its `command` / `when` shell invocation. Add `ignore_timeout = true` only as a last resort. |
| Slow when the working dir has many files | scan-driven modules | Tune `scan_timeout` and the module's detect patterns. |
| Prompt feels noisy, not slow | `cmd_duration` threshold | Raise `cmd_duration.min_time`. |

### Font / glyph issues

If the report is "boxes instead of icons" or "powerline arrows have gaps," see [references/font-glyphs.md](references/font-glyphs.md) for the three-layer diagnostic ladder (locale → emoji font → Nerd Font).

### Fish-specific

For right_format issues, transient prompts, or `conf.d` ordering questions, see [references/fish-integration.md](references/fish-integration.md).

## 5. Safe edit policy

[scripts/probe.sh](scripts/probe.sh) reports `edit_mode`. Apply this matrix:

| `probe.sh` output | `edit_mode` | Behavior |
|---|---|---|
| `in_worktree=false` | `patch-only` | Backup with `cp -a "$real_path" "$real_path.bak"` before editing. Comment-preserving patches. Show before/after summary. |
| `in_worktree=true, tracked=false` | `patch-only` | Backup, comment-preserving patches. Offer to `git add` after the edit. |
| `in_worktree=true, tracked=true, dirty=true` | `patch-only` | Show existing `git diff <real_path>` first. Minimal patches. Don't touch unrelated regions. |
| `in_worktree=true, tracked=true, dirty=false` | `broader-allowed` | Patch by default. Broader refactor only when the user explicitly asks ("rewrite", "start over", "regenerate from preset X"). |

**Explicit redesign request** means the user used those words: "rewrite", "regenerate", "start over", "give me a new config based on preset X". Anything ambiguous ("clean this up", "make it nicer") is a refactor request that still goes through patch-by-default rules.

**Comment-preserving** means using the Edit tool with precise `old_string` / `new_string` pairs scoped to small blocks. It does not require a round-trip TOML library.

**Post-edit gate** (mandatory):

```sh
bash scripts/validate.sh /path/to/starship.toml
```

If `ok=false`, surface the error and revert the edit before reporting success.

## Quick command reference

| Goal | Command |
|---|---|
| Locate config + edit safety | `bash scripts/probe.sh` |
| Validate a file | `bash scripts/validate.sh <path>` |
| Diff vs defaults | `bash scripts/diff-default.sh <path>` |
| Effective config | `STARSHIP_CONFIG=<p> starship print-config` |
| Default config | `starship print-config --default` |
| Explain prompt | `STARSHIP_CONFIG=<p> starship explain` |
| Render prompt | `STARSHIP_CONFIG=<p> starship prompt [--right \| --continuation]` |
| Render one module | `STARSHIP_CONFIG=<p> starship module <name>` |
| Perf debug | `STARSHIP_CONFIG=<p> STARSHIP_LOG=trace starship timings` |
| Bug report | `STARSHIP_CONFIG=<p> starship bug-report` |
| List presets | `starship preset --list` |
| Print a preset | `starship preset <name>` |

## Red Flags — You're About to Violate

- "Let me just edit the config" — Run `scripts/probe.sh` first; you don't yet know the edit_mode.
- "I'll regenerate from a preset" — Did the user explicitly ask? Without that phrase, patch.
- "I'll use `starship config` to make this change" — Use Edit + visible diff instead.
- "The TOML looks fine" — Run `scripts/validate.sh`; Starship validates more than syntax.
- "I'll skip `validate.sh` because the change is small" — Always run it after editing.
- "Let me write the config from scratch in this comment-free format" — Preserve user comments. Dotfiles encode intent.
- "It's slow, let me disable `git_status`" — Run `timings` first; the slow module may be elsewhere.
````

- [ ] **Step 2: Verify the SKILL.md is loadable as a skill**

```bash
head -10 plugins/dev-tools/skills/starship/SKILL.md
```

Expected: frontmatter with `name`, `description`, `allowed-tools`.

- [ ] **Step 3: Commit**

```bash
git add plugins/dev-tools/skills/starship/SKILL.md
git commit -m "feat(dev-tools): add starship SKILL.md"
```

---

## Task 10: End-to-end smoke test against real configs

**Files:** none modified. This is verification.

Run all three scripts against Josh's three real configs and confirm the success criteria from the spec.

- [ ] **Step 1: Validate all three configs**

```bash
for f in ~/pickleton/repos/dotfiles/worktrees/main/config/starship*.toml; do
  echo "=== $f ==="
  bash plugins/dev-tools/skills/starship/scripts/validate.sh "$f"
done
```

Expected: `ok=true` for all three.

- [ ] **Step 2: Diff each config against defaults**

```bash
for f in ~/pickleton/repos/dotfiles/worktrees/main/config/starship*.toml; do
  echo "=== $f ==="
  bash plugins/dev-tools/skills/starship/scripts/diff-default.sh "$f" | wc -l
done
```

Expected: each produces a non-empty diff (each config customizes something).

- [ ] **Step 3: Probe via the symlink**

```bash
STARSHIP_CONFIG=~/.config/starship.toml \
  bash plugins/dev-tools/skills/starship/scripts/probe.sh
```

Expected: `real_path` resolves into `pickleton/repos/dotfiles/...`. `in_worktree=true`. `edit_mode=broader-allowed` (assuming clean dotfiles worktree).

- [ ] **Step 4: Probe via direct path**

```bash
STARSHIP_CONFIG=~/pickleton/repos/dotfiles/worktrees/main/config/starship-agent.toml \
  bash plugins/dev-tools/skills/starship/scripts/probe.sh
```

Expected: same as above, with `config_path == real_path` (no symlink to resolve).

- [ ] **Step 5: Performance smoke test**

```bash
STARSHIP_CONFIG=~/pickleton/repos/dotfiles/worktrees/main/config/starship.toml \
  STARSHIP_LOG=trace starship timings 2>&1 | tail -30
```

Expected: per-module timing report, typically with most modules in the low milliseconds range.

- [ ] **Step 6: Fail-injection test**

```bash
tmp=$(mktemp -d)
printf 'this = is not = valid\n' > "$tmp/bad.toml"
bash plugins/dev-tools/skills/starship/scripts/validate.sh "$tmp/bad.toml" || true
rm -rf "$tmp"
```

Expected: `ok=false` followed by an `error<<STARSHIP_ERR ... STARSHIP_ERR` block with a usable error message.

- [ ] **Step 7: Run all script tests one more time**

```bash
bash plugins/dev-tools/skills/starship/tests/probe.test.sh
bash plugins/dev-tools/skills/starship/tests/validate.test.sh
bash plugins/dev-tools/skills/starship/tests/diff-default.test.sh
```

Expected: all green.

- [ ] **Step 8: No commit needed (verification only).**

If any of the above failed, fix the underlying issue and re-run.

---

## Task 11: Push the branch and open the PR

**Files:** none. This is the merge handoff.

- [ ] **Step 1: Confirm clean tree and final log**

```bash
cd ~/pickleton/repos/pickled-claude-plugins/worktrees/starship-skill
git status
git log --oneline main..HEAD
```

Expected: working tree clean, ~9 commits on the branch.

- [ ] **Step 2: Push the branch**

```bash
git push -u origin starship-skill
```

- [ ] **Step 3: Open the PR**

```bash
gh pr create --title "feat(dev-tools): add starship skill" --body "$(cat <<'EOF'
## Summary

Adds `plugins/dev-tools/skills/starship/` — a skill for understanding, validating, debugging, and safely editing Starship prompt configurations.

- SKILL.md with five iron rules and a five-operation workflow (locate / explain / validate / preview-and-diagnose / safe-edit)
- Three references: cli-commands, fish-integration, font-glyphs
- Three deterministic shell scripts: probe.sh (locate + git state), validate.sh (Starship CLI gate), diff-default.sh (config vs defaults)
- Bash-based test harness covering positive and negative cases for each script

## Design and plan

- Design: `docs/plans/2026-04-27-starship-skill-design.md`
- Implementation plan: `docs/plans/2026-04-27-starship-skill-implementation.md`

## Test plan

- [x] `bash plugins/dev-tools/skills/starship/tests/probe.test.sh` passes
- [x] `bash plugins/dev-tools/skills/starship/tests/validate.test.sh` passes
- [x] `bash plugins/dev-tools/skills/starship/tests/diff-default.test.sh` passes
- [x] `validate.sh` returns `ok=true` for the three real configs in `~/pickleton/repos/dotfiles`
- [x] `probe.sh` resolves `~/.config/starship.toml` symlink into the dotfiles worktree
- [x] Fail-injection: invalid TOML produces `ok=false` with a usable error block

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
)"
```

- [ ] **Step 4: Confirm CI is happy**

```bash
gh pr checks
```

Expected: version-check.yml may report a required version bump for the dev-tools plugin (handled per repo convention; see CLAUDE.md and `docs/versioning.md`). All other checks green.

- [ ] **Step 5: Done.**

Hand off to the human for review and merge.

---

## Spec coverage check

Mapping each Section-5 success criterion from the design to a task:

| Spec criterion | Tasks |
|---|---|
| 1. Locate + explain via `diff-default.sh` against `starship-agent.toml` | 5 (script), 10 step 2 (smoke) |
| 2. Validate all three configs + fail injection | 4 (script), 10 steps 1+6 (smoke + injection) |
| 3. Performance debug surfaces slowest module | 9 (SKILL.md §4), 10 step 5 |
| 4. Safe edit, dirty state | 3 (probe.sh), 9 (SKILL.md §5) |
| 5. Safe edit, clean state | 3 (probe.sh), 9 (SKILL.md §5) |
| 6. Trigger reliability via description | 9 (SKILL.md frontmatter) |

Iron rules from spec → SKILL.md §"Iron Rules" (Task 9).

Edit-policy matrix from spec → SKILL.md §5 (Task 9).

Three references from spec → Tasks 6, 7, 8.

Three scripts from spec → Tasks 3, 4, 5.

Out-of-scope items from spec are not implemented (no preset workflow, no Python/uv, no fixtures, no slash command, no auto-issue capture, no cross-shell beyond fish pointer in cli-commands).
