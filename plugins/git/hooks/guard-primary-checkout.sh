#!/usr/bin/env bash
# PreToolUse on Bash: deny git commands that move HEAD or rewrite the tree when they
# would run in a primary checkout (not a linked worktree), and point at a worktree.
# A rule that says "use a worktree" is easy to forget; checking repo state at call
# time is not. Fails open: any parse or git failure exits 0 with no output.
#
# Parsing is a quote-aware split on && || ; | & and newlines, one pass, bash 3.2.
# It does not look inside subshells, `bash -c`, `$(...)` or backticks (see README).

# Read stdin before any exit, or the program writing the payload gets a broken pipe.
payload=$(cat)
[ "$PICKLED_GIT_PRIMARY_GUARD" = off ] && exit 0
command -v jq >/dev/null 2>&1 || exit 0

command=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null) || exit 0
case "$command" in *git*) ;; *) exit 0 ;; esac
cwd=$(printf '%s' "$payload" | jq -r '.cwd // empty' 2>/dev/null)
cwd=${cwd:-${CLAUDE_PROJECT_DIR:-$PWD}}

# `git -c pickled.primaryCheckout=ask <command>` asks the user instead of denying. git
# ignores the unknown key. It never grants anything itself: the user still has to approve.
ASK_MARK=pickled.primaryCheckout=ask
# These modes don't put a prompt in front of the user, so a marked command stays denied.
CAN_ASK=1
case "$(printf '%s' "$payload" | jq -r '.permission_mode // empty' 2>/dev/null)" in
  bypassPermissions | dontAsk) CAN_ASK="" ;;
esac

# Drop heredoc bodies and terminators: their text is data, and an apostrophe or quote
# inside one would throw the quote tracking off. A false match (`echo "<<EOF"`) drops
# the lines after it, which fails open.
strip_heredocs() {
  local line delim="" dash="" re='<<(-?)[[:space:]]*[\"'"'"']?([A-Za-z_][A-Za-z0-9_]*)[\"'"'"']?'
  while IFS= read -r line || [ -n "$line" ]; do
    if [ -n "$delim" ]; then
      [ "$dash" = "-" ] && line=${line#"${line%%[!	]*}"}
      [ "$line" = "$delim" ] && delim=""
      continue
    fi
    printf '%s\n' "$line"
    case "$line" in *"<<<"*) continue ;; esac
    if [[ $line =~ $re ]]; then
      dash=${BASH_REMATCH[1]}
      delim=${BASH_REMATCH[2]}
    fi
  done
}
command=$(printf '%s' "$command" | strip_heredocs)

abs_dir() { # abs_dir <path> <base>: resolved physical dir, or fail
  local p=$1
  case "$p" in "~") p=$HOME ;; "~/"*) p=$HOME/${p#"~/"} ;; esac
  case "$p" in /*) ;; *) p=$2/$p ;; esac
  (cd "$p" 2>/dev/null && pwd -P)
}

emit() { # emit <deny|ask> <reason>
  jq -n --arg decision "$1" --arg reason "$2" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: $decision,
      permissionDecisionReason: $reason
    }
  }'
  exit 0
}

deny() { # deny <dir> <subcommand label> [why a pull missed its allowance]
  local default how
  default=$(git -C "$1" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null)
  default=${default#origin/}
  if [ -n "$CAN_ASK" ]; then
    how="If the user asked for this in this checkout, rerun the command with \`git -c $ASK_MARK\` in place of \`git\`, on its own, and they get a prompt to approve it. Don't add that for work they didn't ask to happen here."
  else
    how="If working in this checkout is intended, ask the user rather than working around this guard. A yes does not lift it in this permission mode: the user runs the command themselves, in their own terminal."
  fi
  emit deny "\`git $2\` would run in a primary checkout ($1), where it moves HEAD or rewrites the working tree under any other session that shares it. ${3:+$3 }Make a worktree first: \`wt switch --create <branch>\`, or without worktrunk \`git worktree add -b <branch> <path> origin/${default:-main}\`, then run the command there. See the git-worktrees skill. $how"
}

is_primary() { # is_primary <dir>
  local d=$1 gitdir common
  [ "$(git -C "$d" rev-parse --is-inside-work-tree 2>/dev/null)" = true ] || return 1
  [ -z "$(git -C "$d" rev-parse --show-superproject-working-tree 2>/dev/null)" ] || return 1
  gitdir=$(git -C "$d" rev-parse --absolute-git-dir 2>/dev/null) || return 1
  common=$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  [ -n "$gitdir" ] && [ -n "$common" ] || return 1
  gitdir=$(cd "$gitdir" 2>/dev/null && pwd -P) || return 1
  common=$(cd "$common" 2>/dev/null && pwd -P) || return 1
  [ "$gitdir" = "$common" ]
}

# A fast-forward of the default branch with no tracked changes is how deploys and
# post-merge catch-ups update, as `git pull --ff-only` or `git merge --ff-only
# origin/<default>`; allow both. Untracked files don't count: git refuses a fast-forward
# that would overwrite one. (It does overwrite an ignored file, which `git status`
# doesn't show.) Only listed flags pass. Others can make a merge commit or only stage
# the changes (`--strategy=ours`, `--squash`), and git takes abbreviations of them, so a
# list of bad flags would miss some.
# On a miss, PULL_WHY says which condition failed. A merge that isn't trying to
# catch up gets no explanation.
PULL_WHY=""

# A tracked file whose bytes on disk are already on origin/<default>. It compares raw
# bytes because `git diff` skips assume-unchanged files, applies clean filters and calls
# a path that changed type "deleted". The index must match HEAD, so a restore puts back
# the version a fast-forward starts from.
file_is_on_origin() { # file_is_on_origin <dir> <path> <default>
  local d=$1 p=$2 ref="refs/remotes/origin/$3" file top full parent
  file=$d/$p
  [ -f "$file" ] && [ ! -L "$file" ] || return 1
  full=$(git -C "$d" ls-files --full-name --error-unmatch -- ":(literal)$p" 2>/dev/null) || return 1
  top=$(git -C "$d" rev-parse --show-toplevel 2>/dev/null) || return 1
  top=$(cd "$top" 2>/dev/null && pwd -P) || return 1
  # The same place on disk, not a file reached through a symlinked directory.
  parent=$(cd "${file%/*}" 2>/dev/null && pwd -P) || return 1
  [ "$parent/${file##*/}" = "$top/$full" ] || return 1
  [ "$(git -C "$d" rev-parse --verify -q ":0:$full")" = "$(git -C "$d" rev-parse --verify -q "HEAD:$full" || echo none)" ] || return 1
  [ "$(git -C "$d" hash-object --no-filters -- "$file" 2>/dev/null)" = "$(git -C "$d" rev-parse --verify -q "$ref:$full" || echo none)" ]
}

# `git restore <file>...` of edits that are already on origin/<default>, such as a live
# config edit that has since been merged. The checkout must be on the default branch and
# able to fast-forward, so the pull that follows brings the same content back.
restore_allowed() { # restore_allowed <dir> <args after restore...>
  local d=$1 a default ended="" paths=()
  shift
  for a in "$@"; do
    case "$a" in
      '2>&1' | '>/dev/null' | '2>/dev/null' | '&>/dev/null') continue ;;
      --) [ -n "$ended" ] || { ended=1 && continue; } ;;
      -q | --quiet | -W | --worktree) [ -n "$ended" ] || continue ;;
    esac
    # An unlisted flag, or a word the shell or git may not read as this literal path.
    case "$a" in -* | /* | *[!A-Za-z0-9._/@+,\ -]*) return 1 ;; esac
    paths+=("$a")
  done
  [ "${#paths[@]}" -gt 0 ] || return 1
  default=$(git -C "$d" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null) || return 1
  default=${default#origin/}
  [ "$(git -C "$d" symbolic-ref --short HEAD 2>/dev/null)" = "$default" ] || return 1
  git -C "$d" merge-base --is-ancestor HEAD "refs/remotes/origin/$default" 2>/dev/null || return 1
  for a in "${paths[@]}"; do
    file_is_on_origin "$d" "$a" "$default" || return 1
  done
}

# When a pull is blocked only by edits that are already on origin/<default>, print the
# restore that clears them. Prints nothing unless that restore is allowed and the pull
# can go through after it.
restore_hint() { # restore_hint <dir> <default> <number of changed files>
  local top f files=() cmd
  [ "$3" -le 5 ] || return 0
  top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || return 0
  while IFS= read -r -d '' f; do files+=("$f"); done < <(git -C "$top" diff --name-only --no-relative -z 2>/dev/null)
  [ "${#files[@]}" -eq "$3" ] || return 0
  restore_allowed "$top" -- "${files[@]}" || return 0
  # git refuses to fast-forward over an untracked file.
  while IFS= read -r -d '' f; do
    [ ! -e "$top/$f" ] && [ ! -L "$top/$f" ] || return 0
  done < <(git -C "$top" diff --name-only --no-relative --no-renames --diff-filter=A -z HEAD "refs/remotes/origin/$2" 2>/dev/null)
  cmd=$(printf ' %q' "$top" restore "${files[@]}")
  printf ' They already match `origin/%s`, so `git -C%s` is allowed here and loses nothing. Run it as its own command, then pull.' "$2" "$cmd"
}

catchup_allowed() { # catchup_allowed <dir> <pull|merge> <args after it...>
  local d=$1 verb=$2 ff="" odd="" pos="" skip="" a branch default upstream changed total
  shift 2
  for a in "$@"; do
    if [ -n "$skip" ]; then skip="" && continue; fi
    case "$a" in
      --ff-only) ff=1 ;;
      --ff | --no-ff) ff="" ;; # git takes the last of these
      -q | --quiet | -v | --verbose | --progress | --no-progress) ;;
      --stat | --no-stat | -n | --no-edit) ;;
      -p | --prune | --tags | --no-tags) ;;
      --no-rebase | --rebase=false | --no-autostash | --no-recurse-submodules) ;;
      -*) odd=${odd:-$a} ;;
      '>'* | '&>'* | [0-9]'>'*)
        # An output redirect. A bare operator takes the next word as its file.
        case "${a#[0-9\&]}" in '>' | '>>' | '>&' | '>>&') skip=1 ;; esac
        ;;
      *) pos="$pos $a" ;;
    esac
  done
  # Still waiting for a file: the parser split at the `|` in `>|`, so there may be a
  # branch after it that this can't see.
  [ -z "$skip" ] || pos="$pos >|"
  [ "$verb" = pull ] || [ -n "$ff" ] || return 1
  if ! default=$(git -C "$d" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null); then
    if [ "$verb" = merge ]; then
      case "$pos" in "" | " origin/"*) ;; *) return 1 ;; esac
    fi
    PULL_WHY="A fast-forward pull of the default branch is allowed here, but this clone doesn't record which branch that is. \`git remote set-head origin --auto\` records it."
    return 1
  fi
  default=${default#origin/}
  if [ "$verb" = merge ]; then
    case "$pos" in "" | " origin/$default") ;; *) return 1 ;; esac
  fi
  PULL_WHY="\`git pull --ff-only origin $default\` is allowed here when \`$default\` is checked out with no uncommitted changes to tracked files, but"
  if [ -z "$ff" ]; then
    PULL_WHY="$PULL_WHY this is a pull without \`--ff-only\`."
    return 1
  fi
  if [ -n "$odd" ]; then
    PULL_WHY="$PULL_WHY \`$odd\` is not one of the flags the guard allows there. Drop it."
    return 1
  fi
  if ! branch=$(git -C "$d" symbolic-ref --short HEAD 2>/dev/null); then
    PULL_WHY="$PULL_WHY HEAD is detached."
    return 1
  fi
  if [ "$branch" != "$default" ]; then
    PULL_WHY="$PULL_WHY this checkout is on \`$branch\`."
    return 1
  fi
  case "$verb:$pos" in
    merge:* | pull: | "pull: origin" | "pull: origin $default") ;;
    *)
      PULL_WHY="$PULL_WHY this pulls \`${pos# }\`."
      return 1
      ;;
  esac
  # With no branch named, git follows the upstream, which `git push -u` can retarget.
  case "$verb:$pos" in
    merge: | pull: | "pull: origin")
      upstream=$(git -C "$d" rev-parse --abbrev-ref '@{upstream}' 2>/dev/null)
      if [ "$upstream" != "origin/$default" ]; then
        PULL_WHY="$PULL_WHY \`$branch\` does not track \`origin/$default\`, so name it in the command."
        return 1
      fi
      ;;
  esac
  changed=$(git -C "$d" status --porcelain --untracked-files=no 2>/dev/null)
  [ -n "$changed" ] || return 0
  total=$(printf '%s\n' "$changed" | wc -l | tr -d ' ')
  PULL_WHY="$PULL_WHY it has uncommitted changes to: $(printf '%s\n' "$changed" | head -5 | cut -c4- | awk '{ printf "%s`%s`", (NR > 1 ? ", " : ""), $0 }')"
  [ "$total" -le 5 ] || PULL_WHY="$PULL_WHY, and $((total - 5)) more"
  PULL_WHY="$PULL_WHY."
  PULL_WHY="$PULL_WHY$(restore_hint "$d" "$default" "$total")"
  return 1
}

# `git restore` writes the working tree unless it is told to touch only the index.
restore_writes_tree() { # restore_writes_tree <args after restore...>
  local a staged="" worktree=""
  for a in "$@"; do
    case "$a" in
      --) break ;;
      --staged) staged=1 ;;
      --w*) worktree=1 ;;
      --*) ;;
      -*)
        a=${a%%s*} # -s takes the rest of the word as its value
        case "$a" in *S*) staged=1 ;; esac
        case "$a" in *W*) worktree=1 ;; esac
        ;;
    esac
  done
  [ -z "$staged" ] || [ -n "$worktree" ]
}

CUR=$cwd # directory the shell would be in, as `cd` segments change it
WORDS=() # words of the segment being read
ASK=""   # why the user should be asked, once a marked command is seen

judge_segment() {
  local n=${#WORDS[@]} i=0 w marked="" plain=1
  [ "$n" -gt 0 ] || return 0
  # leading VAR=value assignments
  while [ "$i" -lt "$n" ]; do
    case "${WORDS[$i]}" in [A-Za-z_]*=*) plain="" i=$((i + 1)) ;; *) break ;; esac
  done
  [ "$i" -lt "$n" ] || return 0
  w=${WORDS[$i]}
  if [ "$w" = cd ]; then
    i=$((i + 1))
    [ "${WORDS[$i]}" = -- ] && i=$((i + 1))
    local target=${WORDS[$i]}
    if [ -n "$target" ] && [ "$target" != - ]; then
      CUR=$(abs_dir "$target" "$CUR") || CUR=""
    fi
    return 0
  fi
  [ "$w" = git ] || return 0
  [ -n "$CUR" ] || return 0 # an unresolvable cd: can't say where git runs

  local dir=$CUR sub="" arg
  i=$((i + 1))
  while [ "$i" -lt "$n" ]; do
    arg=${WORDS[$i]}
    case "$arg" in
      -C)
        i=$((i + 1))
        dir=$(abs_dir "${WORDS[$i]}" "$dir") || return 0
        ;;
      -c | --git-dir | --work-tree | --namespace | --exec-path)
        i=$((i + 1))
        if [ "$arg" = -c ] && [ "${WORDS[$i]}" = "$ASK_MARK" ]; then marked=1; else plain=""; fi
        ;;
      --no-pager) ;;
      -*) plain="" ;; # may point git at another tree
      *)
        sub=$arg
        break
        ;;
    esac
    i=$((i + 1))
  done
  [ -n "$sub" ] || return 0
  i=$((i + 1))
  local rest=("${WORDS[@]:$i}")

  local label=$sub
  case "$sub" in
    commit | pull | merge | rebase | reset | checkout | switch | cherry-pick | revert | am) ;;
    stash)
      # These leave HEAD and the tree alone. Prefixes, because a word can end in the
      # `)` of a command substitution.
      case "${rest[0]}" in
        list* | show* | drop* | clear* | create* | store*) return 0 ;;
        pop | apply | push | save | branch) label="stash ${rest[0]}" ;;
      esac
      ;;
    restore) restore_writes_tree "${rest[@]}" || return 0 ;;
    *) return 0 ;;
  esac

  is_primary "$dir" || return 0
  PULL_WHY=""
  case "$sub" in
    pull | merge) ! catchup_allowed "$dir" "$sub" "${rest[@]}" || return 0 ;;
    restore) [ -z "$plain" ] || ! restore_allowed "$dir" "${rest[@]}" || return 0 ;;
  esac
  if [ -n "$marked" ] && [ -n "$CAN_ASK" ]; then
    # Keep reading: an unmarked command later in the line still denies the whole thing.
    ASK="${ASK:+$ASK }\`git $label\` would run in the primary checkout $dir, which other sessions may share.${PULL_WHY:+ $PULL_WHY}"
    return 0
  fi
  deny "$dir" "$label" "$PULL_WHY"
}

# Single pass over the command: build words, end a segment at an unquoted separator.
parse() {
  local s=$1 len=${#1} i=0 c nx word="" have=0 q=""
  # Indexing costs time in proportion to the string, so read from a short window that
  # slides along the command. It keeps one character before i and one after.
  local off=0 win=${1:0:1002}
  while [ "$i" -lt "$len" ]; do
    if [ $((i - off)) -ge 1000 ]; then
      off=$((i - 1))
      win=${s:$off:1002}
    fi
    c=${win:$((i - off)):1}
    nx=${win:$((i - off + 1)):1}
    if [ "$q" = "'" ]; then
      [ "$c" = "'" ] && q="" || word="$word$c"
    elif [ "$q" = '"' ]; then
      if [ "$c" = '"' ]; then
        q=""
      elif [ "$c" = '\' ] && [ -n "$nx" ]; then
        case "$nx" in
          '"' | '\' | '$' | '`') word="$word$nx" ;;
          *) word="$word$c$nx" ;;
        esac
        i=$((i + 1))
      else
        word="$word$c"
      fi
    else
      case "$c" in
        "'") q="'" have=1 ;;
        '"') q='"' have=1 ;;
        '\')
          if [ "$nx" = $'\n' ]; then
            i=$((i + 1))
          elif [ -n "$nx" ]; then
            word="$word$nx" have=1
            i=$((i + 1))
          fi
          ;;
        '#')
          if [ "$have" = 0 ] && [ -z "$word" ]; then
            while [ "$i" -lt "$len" ] && [ "${s:$i:1}" != $'\n' ]; do i=$((i + 1)); done
            i=$((i - 1))
          else
            word="$word$c" have=1
          fi
          ;;
        ' ' | $'\t')
          if [ "$have" = 1 ]; then WORDS+=("$word"); word="" have=0; fi
          ;;
        $'\n' | ';' | '|' | '&')
          local sep=1
          if [ "$c" = '&' ]; then
            local pv=""; [ "$i" -gt "$off" ] && pv=${win:$((i - off - 1)):1}
            { [ "$pv" = '>' ] || [ "$pv" = '<' ] || [ "$nx" = '>' ]; } && sep=0
          fi
          if [ "$sep" = 1 ]; then
            if [ "$have" = 1 ]; then WORDS+=("$word"); word="" have=0; fi
            judge_segment
            WORDS=()
            # `&&` and `||`: skip the doubled character
            if { [ "$c" = '&' ] || [ "$c" = '|' ]; } && [ "$nx" = "$c" ]; then i=$((i + 1)); fi
          else
            word="$word$c" have=1
          fi
          ;;
        *) word="$word$c" have=1 ;;
      esac
    fi
    i=$((i + 1))
  done
  if [ "$have" = 1 ]; then WORDS+=("$word"); fi
  judge_segment
}

parse "$command"
[ -z "$ASK" ] || emit ask "$ASK Approve only if you asked for this here."
exit 0
