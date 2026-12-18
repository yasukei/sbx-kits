#!/usr/bin/env bash
# Claude Code status line:
#   session name | model | effort | user@host:dir | ctx:N% (Nm) | 5h:N% (reset in XhYYm) | 7d:N%
# Segments with no data are omitted. (Nm) is the time left on the prompt
# cache, shown as a gray 0m once it has gone cold.
# Colors are Catppuccin Mocha, matching the Codex status line: Teal name,
# Sky model, Mauve effort, Peach user@host, Blue dir, Yellow ctx, Green 5h,
# Red 7d, and Overlay0 for separators and the cold-cache 0m.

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

[ -n "$name" ] && printf '\033[38;2;148;226;213m%s\033[0m\033[38;2;108;112;134m | \033[0m' "$name"
printf '\033[38;2;137;220;235m%s\033[0m' "$model"
[ -n "$effort" ] && printf '\033[38;2;108;112;134m | \033[0m\033[38;2;203;166;247m%s\033[0m' "$effort"
printf '\033[38;2;108;112;134m | \033[0m\033[38;2;250;179;135m%s@%s\033[0m\033[38;2;108;112;134m:\033[0m\033[38;2;137;180;250m%s\033[0m' "$(id -un)" "$(uname -n | cut -d. -f1)" "$dir"
if [ -n "$ctx" ]; then
  printf '\033[38;2;108;112;134m | \033[0m\033[38;2;249;226;175mctx:%.0f%%' "$ctx"
  if [ -n "$cache" ]; then
    s=$((cache - $(date +%s)))
    if [ "$s" -gt 0 ]; then
      printf ' (%dm)' $(((s + 59) / 60))
    else
      printf ' (\033[38;2;108;112;134m0m\033[38;2;249;226;175m)'
    fi
  fi
  printf '\033[0m'
fi
if [ -n "$five" ]; then
  printf '\033[38;2;108;112;134m | \033[0m\033[38;2;166;227;161m5h:%.0f%%\033[0m' "$five"
  if [ -n "$reset" ]; then
    s=$((reset - $(date +%s)))
    [ "$s" -lt 0 ] && s=0
    printf '\033[38;2;166;227;161m (reset in %dh%02dm)\033[0m' $((s / 3600)) $((s % 3600 / 60))
  fi
fi
[ -n "$seven" ] && printf '\033[38;2;108;112;134m | \033[0m\033[38;2;243;139;168m7d:%.0f%%\033[0m' "$seven"
true
