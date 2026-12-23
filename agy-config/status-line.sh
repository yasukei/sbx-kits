#!/usr/bin/env bash
# Antigravity CLI (agy) status line, matching the Claude Code / Codex layout:
#   conversation title            model | effort | user@host:dir | ctx:N% | 5h:N% (reset in XhYYm) | 7d:N%
# Segments with no data are omitted. Everything from the model on is
# right-aligned using terminal_width (falling back to $COLUMNS); when it does
# not fit, the line falls back to one " | "-joined row.

# Horizontal margin reserved by the CLI around the status line (adjust if needed).
margin=4

input=$(cat)

# Extract all fields in a single jq pass (one per line).
{
  IFS= read -r conv_id
  IFS= read -r title
  IFS= read -r model
  IFS= read -r effort
  IFS= read -r cwd
  IFS= read -r ctx
  IFS= read -r five
  IFS= read -r reset
  IFS= read -r seven
  IFS= read -r width
} < <(
  jq -r '
    def clean: tostring | gsub("[\r\n\t]+"; " ");
    def pick_bucket($q; $keys; $suffix):
      first(
        ($keys[] as $k | $q[$k] | select(. != null and ((.disabled // false) | not) and .remaining_fraction != null)),
        ($q | to_entries[] | select((.key | endswith($suffix)) and ((.value.disabled // false) | not) and .value.remaining_fraction != null) | .value)
      ) // null;
    def used_pct:
      if . == null or .remaining_fraction == null then ""
      else ([(1 - .remaining_fraction) * 100, 0] | max | [., 100] | min)
      end;
    def reset_secs:
      if . == null then ""
      elif .reset_in_seconds != null then (.reset_in_seconds | floor)
      elif (.reset_time // "") != "" then
        (try ((.reset_time | fromdateiso8601) - now | floor) catch "")
      else ""
      end;

    (.model.id // .model.display_name // "") as $mid |
    ($mid | test("claude|gpt|openai|anthropic|sonnet|opus|haiku"; "i")) as $is3p |
    (.quota // {}) as $q |
    (pick_bucket($q; (if $is3p then ["3p-5h", "gemini-5h"] else ["gemini-5h", "3p-5h"] end); "-5h")) as $b5 |
    (pick_bucket($q; (if $is3p then ["3p-weekly", "gemini-weekly"] else ["gemini-weekly", "3p-weekly"] end); "-weekly")) as $bw |
    (.model.effort // "") as $eff |
    (.model.display_name // "") as $mraw |
    (if $eff != "" then ($mraw | sub(" \\((?i:low|medium|high|xhigh|extra|max)\\)$"; "")) else $mraw end) as $mname |

    ((.conversation_id // .session_id // "") | clean),
    ((.conversation_title // "") | clean),
    ($mname | clean),
    ($eff | clean),
    ((.workspace.current_dir // .cwd // "") | clean),
    (.context_window.used_percentage // ""),
    ($b5 | used_pct),
    ($b5 | reset_secs),
    ($bw | used_pct),
    (.terminal_width // "")
  ' <<<"$input" 2>/dev/null
)

# Fall back to the conversation's auto-generated state.summary when no explicit
# title (annotations.title / conversation_title) is set. Cached briefly per user
# so rapid statusline refreshes stay fast.
if [ -z "$title" ] && [ -n "$conv_id" ]; then
  cache_file="${TMPDIR:-/tmp}/agy-statusline-summary-${UID:-$(id -u)}"
  now=$(date +%s)
  cache_hit=0
  if [ -r "$cache_file" ]; then
    {
      IFS= read -r c_id
      IFS= read -r c_ts
      IFS= read -r c_title
    } <"$cache_file"
    if [ "$c_id" = "$conv_id" ] && [[ "$c_ts" =~ ^[0-9]+$ ]]; then
      ttl=2
      [ -n "$c_title" ] && ttl=5
      if [ $((now - c_ts)) -lt "$ttl" ]; then
        title="$c_title"
        cache_hit=1
      fi
    fi
  fi
  if [ "$cache_hit" -eq 0 ]; then
    fetched=0
    if [ -n "${ANTIGRAVITY_LS_ADDRESS:-}" ] && [ -n "${ANTIGRAVITY_CSRF_TOKEN:-}" ]; then
      if resp=$(
        curl -fsS --max-time 1 -X POST \
          "http://${ANTIGRAVITY_LS_ADDRESS}/product.v1.ConversationService/GetConversation" \
          -H "Content-Type: application/json" \
          -H "Connect-Protocol-Version: 1" \
          -H "x-antigravity-csrf-token: ${ANTIGRAVITY_CSRF_TOKEN}" \
          -d "$(jq -nc --arg id "$conv_id" '{conversationId: $id}')" 2>/dev/null
      ); then
        title=$(
          jq -r '((.annotations.title | select(. != null and . != "")) // .state.summary // "") | tostring | gsub("[\r\n\t]+"; " ")' <<<"$resp" 2>/dev/null
        )
        fetched=1
      fi
    fi
    if [ "$fetched" -eq 0 ]; then
      agy_bin=$(command -v agy 2>/dev/null || printf '%s' "$HOME/.local/bin/agy")
      if [ -x "$agy_bin" ]; then
        title=$(
          "$agy_bin" conversations list --limit 0 --sort age 2>/dev/null \
          | awk -v id="$conv_id" '
              /^ID[[:space:]]/ { col = index($0, "TITLE"); next }
              col > 0 && $1 == id {
                t = substr($0, col)
                sub(/^[[:space:]]+/, "", t)
                sub(/[[:space:]]+$/, "", t)
                if (t != "(untitled)") print t
                exit
              }
            '
        )
      fi
    fi
    tmp_cache="${cache_file}.$$"
    if printf '%s\n%s\n%s\n' "$conv_id" "$now" "$title" >"$tmp_cache" 2>/dev/null; then
      mv -f "$tmp_cache" "$cache_file" 2>/dev/null || rm -f "$tmp_cache"
    fi
  fi
fi

# Show "<repo> / <worktree>" when inside a worktree.
dir=''
if [ -n "$cwd" ]; then
  case "$cwd" in
    */.claude/worktrees/*)
      tree=${cwd#*/.claude/worktrees/}
      dir="$(basename "${cwd%%/.claude/worktrees/*}") / ${tree%%/*}"
      ;;
    *)
      dir=$(basename "$cwd")
      ;;
  esac
fi

# Catppuccin Mocha palette, matching Claude Code and Codex status lines.
rgb() { g=${1#??}; printf '\033[38;2;%d;%d;%dm' "0x${1%????}" "0x${g%??}" "0x${1#????}"; }
teal=$(rgb 94e2d5)     # conversation title
sky=$(rgb 89dceb)      # model
mauve=$(rgb cba6f7)    # effort
peach=$(rgb fab387)    # user@host
blue=$(rgb 89b4fa)     # directory
yellow=$(rgb f9e2af)   # ctx
green=$(rgb a6e3a1)    # 5h limit
red=$(rgb f38ba8)      # 7d limit
overlay0=$(rgb 6c7086) # separators and ":"
off=$(printf '\033[0m')
sep="$overlay0 | $off"

left=''
[ -n "$title" ] && left="$teal$title$off"

right=''
add_seg() {
  if [ -n "$right" ]; then
    right="${right}${sep}${1}"
  else
    right="$1"
  fi
}

[ -n "$model" ] && add_seg "$(printf '%s%s%s' "$sky" "$model" "$off")"
[ -n "$effort" ] && add_seg "$(printf '%s%s%s' "$mauve" "$effort" "$off")"

if [ -n "$dir" ]; then
  add_seg "$(printf '%s%s@%s%s%s:%s%s%s%s' "$peach" "$(id -un)" "$(uname -n | cut -d. -f1)" "$off" "$overlay0" "$off" "$blue" "$dir" "$off")"
fi

if [ -n "$ctx" ]; then
  add_seg "$(printf '%sctx:%.0f%%%s' "$yellow" "$ctx" "$off")"
fi

if [ -n "$five" ]; then
  seg5=$(printf '%s5h:%.0f%%%s' "$green" "$five" "$off")
  if [ -n "$reset" ]; then
    s=$reset
    [ "$s" -lt 0 ] && s=0
    seg5="${seg5}$(printf '%s (reset in %dh%02dm)%s' "$green" $((s / 3600)) $((s % 3600 / 60)) "$off")"
  fi
  add_seg "$seg5"
fi

if [ -n "$seven" ]; then
  add_seg "$(printf '%s7d:%.0f%%%s' "$red" "$seven" "$off")"
fi

cols=${width:-${COLUMNS:-0}}
[ -z "$cols" ] && cols=0

esc=$(printf '\033')
vis() { printf '%s' "$1" | sed "s/$esc\[[0-9;]*m//g" | wc -L; }
gap=$((cols - margin - $(vis "$left") - $(vis "$right")))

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
