#!/usr/bin/env bash
# Claude Code status line:
#   session name            model | effort | user@host:dir | ctx:N% (Nm) | 5h:N% (reset in XhYYm) | 7d:N%
# Segments with no data are omitted. (Nm) is the time left on the prompt
# cache, shown as a gray 0m once it has gone cold. Everything from the model
# on is right-aligned to $COLUMNS, short of the /buddy pet's columns; when it
# does not fit, or $COLUMNS is unset, the line falls back to one " | "-joined
# row.

# Columns the /buddy pet covers at the right of the status line. Claude Code
# does not tell the script whether a buddy is shown, so this space is always
# kept; change it when the buddy changes.
bw=14

input=$(cat)
get() { jq -r "$1" <<<"$input"; }

name=$(get '.session_name // empty')
model=$(get '.model.display_name')
effort=$(get '.effort.level // empty')
cwd=$(get '.workspace.current_dir')
ctx=$(get '.context_window.used_percentage // empty')
cache=$(get 'if .prompt_cache then (.prompt_cache.expires_at // 0 | floor) else empty end')
five=$(get '.rate_limits.five_hour.used_percentage // empty')
reset=$(get '.rate_limits.five_hour.resets_at // empty | floor')
seven=$(get '.rate_limits.seven_day.used_percentage // empty')

# Show "<repo> / <worktree>" when inside a Claude Code worktree.
case "$cwd" in
  */.claude/worktrees/*)
    tree=${cwd#*/.claude/worktrees/}
    dir="$(basename "${cwd%%/.claude/worktrees/*}") / ${tree%%/*}"
    ;;
  *)
    dir=$(basename "$cwd")
    ;;
esac

# Catppuccin Mocha palette, the same colors as the Codex status line.
# Written in POSIX sh, like the host's inline statusLine command, which
# Claude Code runs with sh.
rgb() { g=${1#??}; printf '\033[38;2;%d;%d;%dm' "0x${1%????}" "0x${g%??}" "0x${1#????}"; }
teal=$(rgb 94e2d5)     # session name
sky=$(rgb 89dceb)      # model
mauve=$(rgb cba6f7)    # effort
peach=$(rgb fab387)    # user@host
blue=$(rgb 89b4fa)     # directory
yellow=$(rgb f9e2af)   # ctx and cache time
green=$(rgb a6e3a1)    # 5h limit
red=$(rgb f38ba8)      # 7d limit
overlay0=$(rgb 6c7086) # separators, ":" and the cold-cache 0m
off=$(printf '\033[0m')
sep="$overlay0 | $off"

left=''
[ -n "$name" ] && left="$teal$name$off"
right=$(
  printf '%s%s%s' "$sky" "$model" "$off"
  [ -n "$effort" ] && printf '%s%s%s%s' "$sep" "$mauve" "$effort" "$off"
  printf '%s%s%s@%s%s' "$sep" "$peach" "$(id -un)" "$(uname -n | cut -d. -f1)" "$off"
  printf '%s:%s%s%s%s' "$overlay0" "$off" "$blue" "$dir" "$off"
  if [ -n "$ctx" ]; then
    printf '%s%sctx:%.0f%%' "$sep" "$yellow" "$ctx"
    if [ -n "$cache" ]; then
      s=$((cache - $(date +%s)))
      if [ "$s" -gt 0 ]; then
        printf ' (%dm)' $(((s + 59) / 60))
      else
        printf ' (%s0m%s)' "$overlay0" "$yellow"
      fi
    fi
    printf '%s' "$off"
  fi
  if [ -n "$five" ]; then
    printf '%s%s5h:%.0f%%%s' "$sep" "$green" "$five" "$off"
    if [ -n "$reset" ]; then
      s=$((reset - $(date +%s)))
      [ "$s" -lt 0 ] && s=0
      printf '%s (reset in %dh%02dm)%s' "$green" $((s / 3600)) $((s % 3600 / 60)) "$off"
    fi
  fi
  [ -n "$seven" ] && printf '%s%s7d:%.0f%%%s' "$sep" "$red" "$seven" "$off"
  true
)

# Pad between the two sides so the right one ends just short of the buddy.
# Claude Code passes the width in $COLUMNS and needs 4 columns for its own
# margins. wc -L counts display columns, so wide characters count as 2.
esc=$(printf '\033')
vis() { printf '%s' "$1" | sed "s/$esc\[[0-9;]*m//g" | wc -L; }
gap=$((${COLUMNS:-0} - 4 - bw - $(vis "$left") - $(vis "$right")))
if [ -n "$left" ]; then
  if [ "$gap" -ge 3 ]; then
    printf "%s%${gap}s%s" "$left" '' "$right"
  else
    printf '%s%s%s' "$left" "$sep" "$right"
  fi
elif [ "$gap" -gt 0 ]; then
  # Lead with a reset code so the padding is not taken as leading blanks.
  printf "%s%${gap}s%s" "$off" '' "$right"
else
  printf '%s' "$right"
fi
