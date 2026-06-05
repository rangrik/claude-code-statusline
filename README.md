# Claude Code Status Line

A clean, two-sided status line for [Claude Code](https://claude.com/claude-code).

- **LEFT** — your work context: `project | wt:worktree | branch | +ins/-del | git-status`
- **RIGHT** — your Claude usage, flush to the right edge: `ctx | effort | model | sess | wk`

The right group (usage metrics) is treated as the priority — when the terminal
gets too narrow for both sides, the left side is trimmed first so your context
window and rate-limit numbers are never truncated.

```
my-repo | wt:feature-x | main | +42/-7 | ~3 ?1          ctx:38% | effort:high | Opus 4.8 | sess:21% ·3h12m | wk:64% ·4d3h
```

## What each segment means

**Left (project / git):**
| Segment | Meaning |
|---|---|
| `project` | Repo name (prefers the `origin` remote name, else the directory) |
| `wt:<name>` | Shown only when you're in a *linked* git worktree |
| `branch` | Current branch |
| `+ins/-del` | Lines added/removed vs `HEAD` (staged + unstaged) |
| git status | `+N` staged · `~N` modified · `?N` untracked, or `clean` |

**Right (Claude usage):**
| Segment | Meaning |
|---|---|
| `ctx:NN%` | Context window used |
| `effort:<level>` | Current effort level |
| `<model>` | Active model display name |
| `sess:NN% ·<eta>` | 5-hour session limit used + time until reset |
| `wk:NN% ·<eta>` | 7-day (weekly) limit used + time until reset |

Any segment whose data isn't available is simply omitted.

## Requirements

- `bash`
- [`jq`](https://stedolan.github.io/jq/) — used to parse the status JSON Claude Code sends on stdin
- `git` (optional — the left/git segments just stay empty outside a repo)

On macOS: `brew install jq`. On Debian/Ubuntu: `sudo apt-get install jq`.

## Installation

1. **Copy the script** into your Claude config directory:

   ```bash
   mkdir -p ~/.claude
   cp statusline.sh ~/.claude/statusline.sh
   chmod +x ~/.claude/statusline.sh
   ```

2. **Enable it** by adding a `statusLine` block to `~/.claude/settings.json`:

   ```json
   {
     "statusLine": {
       "type": "command",
       "command": "bash ~/.claude/statusline.sh"
     }
   }
   ```

   If you already have a `settings.json`, just add the `statusLine` key alongside
   your existing settings (don't replace the whole file).

3. **Restart Claude Code** (or start a new session). The status line appears at
   the bottom of the interface.

## Customization

- **Right margin** — Claude Code reserves a small gutter, so the line's usable
  width is a few columns narrower than the terminal. If the trailing `wk`
  segment ever gets clipped, bump `RIGHT_MARGIN` near the top of `statusline.sh`
  (default `8`). Lower it to push the right group closer to the edge.

- **Colors** — the ANSI color variables are defined in one block near the top
  (`CYAN`, `GREEN`, `YEL`, `BLUE`, `MAG`, `RED`, `DIM`). Tweak to taste.

- **Segment order / content** — the left side is assembled in the `append_l`
  block and the right side in the `append_r` block; reorder or comment out lines
  to change what shows.

## Debugging

If the layout looks off, create a debug flag file and watch the log:

```bash
touch ~/.claude/.statusline-debug
tail -f /tmp/claude-statusline.log
```

The log records the chosen layout mode (`full` / `right-only` / `inline` /
`overflow`), the measured left/right widths, and the terminal width Claude Code
reported. Delete `~/.claude/.statusline-debug` to turn it off.

## How it works

Claude Code runs the command on every render and pipes a JSON blob to it on
stdin (current dir, model, context-window usage, rate limits, effort level). The
script parses it with a single `jq` call, gathers git facts with `git -C`, then
justifies the two groups against `$COLUMNS` so the right group is always
flush-right. See the comments in `statusline.sh` for the details.

## License

MIT — do whatever you like with it.
