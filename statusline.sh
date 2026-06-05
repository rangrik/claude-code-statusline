#!/usr/bin/env bash
# Claude Code status line.
# LEFT  : project | branch | worktree | +ins/-del | git-status
# RIGHT : ctx | effort | model | sess | wk   (flush-right when width is known)
# Width comes from $COLUMNS (Claude Code sets it from the terminal), falling
# back to `tput cols`, then to an inline separator if width is unknown.
#
# RIGHT_MARGIN: columns kept free at the right edge. Claude Code's status line
# usable width is ~5 cols narrower than the reported $COLUMNS (it reserves a
# gutter), so padding flush to $COLUMNS gets the tail ("wk") ellipsized. Keep
# this comfortably above that inset. Bump it if "wk" is ever clipped.
RIGHT_MARGIN=8

input=$(cat)

# ---- colors ----
RST=$'\033[0m'; DIM=$'\033[90m'
CYAN=$'\033[36m'; GREEN=$'\033[32m'; YEL=$'\033[33m'
BLUE=$'\033[34m'; MAG=$'\033[35m'; RED=$'\033[31m'; BOLD=$'\033[1m'
SEP=" ${DIM}|${RST} "

strip() { printf '%s' "$1" | sed -E $'s/\033\\[[0-9;]*m//g'; }

# ---- parse JSON (single jq call; "-" marks missing) ----
IFS=$'\t' read -r dir model ctx sess week effort sreset wreset <<EOF
$(printf '%s' "$input" | jq -r '
  [ (.workspace.current_dir // .cwd // "-"),
    (.model.display_name // "-"),
    (if .context_window.used_percentage == null then "-" else (.context_window.used_percentage|floor|tostring) end),
    (if .rate_limits.five_hour.used_percentage == null then "-" else (.rate_limits.five_hour.used_percentage|floor|tostring) end),
    (if .rate_limits.seven_day.used_percentage == null then "-" else (.rate_limits.seven_day.used_percentage|floor|tostring) end),
    (.effort.level // "-"),
    (if .rate_limits.five_hour.resets_at == null then "-" else (.rate_limits.five_hour.resets_at|floor|tostring) end),
    (if .rate_limits.seven_day.resets_at == null then "-" else (.rate_limits.seven_day.resets_at|floor|tostring) end)
  ] | @tsv')
EOF
[ "$dir" = "-" ] && dir="$PWD"

# Compact "time until reset" from a resets_at epoch (e.g. 1h50m, 4d3h). Empty if absent.
fmt_eta() {
  local r="$1" now s d h m
  case "$r" in ''|-|*[!0-9]*) return ;; esac
  now=$(date +%s 2>/dev/null) || return
  s=$((r - now))
  [ "$s" -le 0 ] && { printf '0m'; return; }
  d=$((s / 86400)); h=$(((s % 86400) / 3600)); m=$(((s % 3600) / 60))
  if   [ "$d" -gt 0 ]; then printf '%dd%dh' "$d" "$h"
  elif [ "$h" -gt 0 ]; then printf '%dh%dm' "$h" "$m"
  else                      printf '%dm' "$m"; fi
}
sess_eta=$(fmt_eta "$sreset")
week_eta=$(fmt_eta "$wreset")

# ---- git / project facts ----
project="" ; branch="" ; worktree="" ; diffseg="" ; statusseg=""
if top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null); then
  worktree=$(basename "$top")
  branch=$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null)

  # project name: prefer remote, else the main repo dir, else worktree dir
  url=$(git -C "$dir" remote get-url origin 2>/dev/null)
  if [ -n "$url" ]; then
    project=$(basename "${url%.git}")
  else
    cdir=$(git -C "$dir" rev-parse --git-common-dir 2>/dev/null)
    [ -n "$cdir" ] && project=$(basename "$(dirname "$(cd "$dir" && cd "$cdir" 2>/dev/null && pwd)")")
  fi
  [ -z "$project" ] && project="$worktree"

  # only show the worktree segment for a *linked* worktree (avoids dup on a plain clone)
  gitdir=$(git -C "$dir" rev-parse --git-dir 2>/dev/null)
  case "$gitdir" in */worktrees/*) ;; *) worktree="" ;; esac

  # line diff vs HEAD (staged + unstaged)
  ss=$(git -C "$dir" diff HEAD --shortstat 2>/dev/null)
  ins=$(printf '%s' "$ss" | sed -nE 's/.* ([0-9]+) insertion.*/\1/p'); ins=${ins:-0}
  del=$(printf '%s' "$ss" | sed -nE 's/.* ([0-9]+) deletion.*/\1/p'); del=${del:-0}
  if [ "$ins" -gt 0 ] || [ "$del" -gt 0 ]; then
    diffseg="${GREEN}+${ins}${RST}/${RED}-${del}${RST}"
  fi

  # git status: staged(+) / modified(~) / untracked(?), else "clean"
  porc=$(git -C "$dir" status --porcelain 2>/dev/null)
  staged=$(printf '%s\n'  "$porc" | grep -cE '^[MADRC]')
  modified=$(printf '%s\n' "$porc" | grep -cE '^.[MD]')
  untracked=$(printf '%s\n' "$porc" | grep -c '^??')
  st=""
  [ "$staged"    -gt 0 ] && st="${st}${GREEN}+${staged}${RST} "
  [ "$modified"  -gt 0 ] && st="${st}${YEL}~${modified}${RST} "
  [ "$untracked" -gt 0 ] && st="${st}${DIM}?${untracked}${RST} "
  st="${st% }"
  [ -z "$st" ] && st="${GREEN}clean${RST}"
  statusseg="$st"
fi
[ -z "$project" ] && project=$(basename "$dir")

# ---- assemble LEFT ----
LEFT=""
append_l() { [ -n "$1" ] && { [ -n "$LEFT" ] && LEFT="${LEFT}${SEP}"; LEFT="${LEFT}$1"; }; }
append_l "${BOLD}${CYAN}${project}${RST}"
[ -n "$worktree" ] && append_l "${BLUE}wt:${worktree}${RST}"
append_l "${YEL}${branch}${RST}"
append_l "$diffseg"
append_l "$statusseg"

# ---- assemble RIGHT (order: ctx, effort, model, sess, wk) ----
RIGHT=""
append_r() { [ -n "$1" ] && { [ -n "$RIGHT" ] && RIGHT="${RIGHT}${SEP}"; RIGHT="${RIGHT}$1"; }; }
[ "$ctx"    != "-" ] && [ -n "$ctx" ]    && append_r "${YEL}ctx:${ctx}%${RST}"
[ "$effort" != "-" ] && [ -n "$effort" ] && append_r "${MAG}effort:${effort}${RST}"
[ "$model"  != "-" ] && [ -n "$model" ]  && append_r "${GREEN}${model}${RST}"
if [ "$sess" != "-" ] && [ -n "$sess" ]; then
  seg="${BLUE}sess:${sess}%${RST}"; [ -n "$sess_eta" ] && seg="${seg}${DIM} ·${sess_eta}${RST}"
  append_r "$seg"
fi
if [ "$week" != "-" ] && [ -n "$week" ]; then
  seg="${BLUE}wk:${week}%${RST}"; [ -n "$week_eta" ] && seg="${seg}${DIM} ·${week_eta}${RST}"
  append_r "$seg"
fi

# ---- justify ----
width="${COLUMNS:-0}"
case "$width" in ''|*[!0-9]*) width=0 ;; esac
[ "$width" -le 0 ] && width=$(tput cols 2>/dev/null || echo 0)
case "$width" in ''|*[!0-9]*) width=0 ;; esac

visL=$(strip "$LEFT");  lenL=${#visL}
visR=$(strip "$RIGHT"); lenR=${#visR}

# The RIGHT group (usage metrics) is the priority and must never be truncated.
# Leave a safety margin so the line never reaches the last column (which makes
# Claude Code ellipsize the tail and eat "wk"). When the terminal is too narrow
# for both groups, drop/trim the LEFT side, never the RIGHT.
margin=$RIGHT_MARGIN
target=0
[ "$width" -gt 0 ] && target=$((width - margin))

if [ "$target" -le 0 ]; then
  mode=inline; outlen=$((lenL + 2 + lenR))
  printf '%s  %s' "$LEFT" "$RIGHT"
elif [ $((lenL + 2 + lenR)) -le "$target" ]; then
  mode=full; outlen=$target
  printf '%s%*s%s' "$LEFT" "$((target - lenL - lenR))" '' "$RIGHT"
elif [ "$lenR" -le "$target" ]; then
  mode=right-only; outlen=$target
  printf '%*s%s' "$((target - lenR))" '' "$RIGHT"   # drop LEFT, keep RIGHT flush-right
else
  mode=overflow; outlen=$lenR
  printf '%s' "$RIGHT"
fi

if [ -f "$HOME/.claude/.statusline-debug" ]; then
  { printf '%s\n' "--- $(date 2>/dev/null) mode=$mode" \
      "branch=[$branch] lenL=$lenL lenR=$lenR COLUMNS=[${COLUMNS:-unset}] width=$width target=$target outlen=$outlen"; } >> /tmp/claude-statusline.log 2>&1
fi
