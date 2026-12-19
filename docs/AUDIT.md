# Audit

State of the widget on branch `companion`, 2026-12-19. Everything here was measured or read
from the code on this machine. Where something was not checked, it says so.

## Stack

Fork of [Enhed/clawd-usage-winwidget](https://github.com/Enhed/clawd-usage-winwidget) (MIT, v1.20.3).
Windows PowerShell 5.1 + WPF, about 13k lines in `lib/*.ps1`, one frameless transparent window
(`widget.xaml`), tray icon, Settings window, single-instance mutex, its own smoke tests
(`tools/smoke.ps1`). No install, no backend, no dependencies beyond what Windows ships, plus
Python for `tokens.py`.

The stack stays. It already does frameless, tray, DPI, drag, position memory and themes.

## Data sources

| Data | Source | Reliability |
|---|---|---|
| Session, week and per-model limit %, reset times | `claude -p "/usage"` every 60 s (`lib/usage.ps1`) | Official numbers, parsed from text output. Breaks if the wording changes. The one fragile adapter. |
| Running sessions: busy, waiting, idle, folder | `~/.claude/sessions/<pid>.json` (`lib/sessions.ps1`) | Undocumented file format. Has no model, no context %, no "turn finished" event. |
| Tokens per day, hour, model | Local transcripts `~/.claude/projects/**/*.jsonl` via `tokens.py` | Solid. Deduplicated by message and request id. `python tokens.py --check` passes. |
| Limit % history | `usage-history.json` (`lib/history.ps1`) | Exists; a 7-day chart is already built on it. |
| Service status | status.claude.com (`lib/status.ps1`) | Fine. |
| Weather for the sky | Open-Meteo, by coordinates | Location by IP is now opt-in, see [PRIVACY.md](PRIVACY.md). |

Not available from any local source today: context-window usage, task progress, a "turn
completed" event. The supported route is Claude Code hooks, which means editing
`~/.claude/settings.json`. Opt-in, later phase.

## Strong parts

- Official limit numbers at zero token cost.
- A mascot whose moods follow real session state (sleep, doze, idle, work, wait, dead).
- Scene and sky systems, Settings with live preview cards, honest stale and error states.

## Weak parts

1. **CPU.** See below. Better than it was, still over target.
2. **Token block labels.** "tokens" lumps input, cache writes and output, and the jokes use
   that sum. Two badges (1M Day, 10M Day) reward burning tokens. Not fixed in this pass.
3. **Heatmap** cannot tell "no data" from "zero usage". Not fixed in this pass.
4. **Flat hierarchy.** Nine near-equal text rows, no forecast. Not fixed in this pass.
5. **RAM.** 270 to 350 MB working set. PowerShell + WPF cannot be made small without a rewrite.

Fixed in this pass: the email on the main card (`showAccount` off in the local config) and the
weather lookup that sent the IP address to a third party by default.

## CPU

Measured with `tools/cpu-profile.ps1`: a sandboxed copy of the widget per case, extras off,
`ember` theme, mood pinned so the result does not depend on what the real sessions are doing.
Figures are percent of **one** core, averaged over 25 to 40 s. Run-to-run noise is about
two points, so ranges are given where a case was run more than once.

| Case | % of one core |
|---|---|
| Live widget before any change, extras on (33 min average) | 29 (5 to 10 s samples: 30 to 91) |
| No mascot, no sky (the floor) | 0.9 to 1.4 |
| Classic Clawd, idle | 10.2 to 13.3 |
| Classic Clawd, working | 12.4 |
| Sprite character, idle | 5.4 to 7.3 (last run 5.7) |
| Sprite character, working | 5.7 to 6.1 |
| Sprite character, asleep | 5.2 to 6.6 |
| Sprite character, animation off | 2.6 |
| Window hidden | 1.2 to 2.1 |
| Settings open (eleven animated cards) | 10 to 12 |

**Targets were 3% visible and idle, 1% hidden. Neither is met.** A sprite character costs
about half of what the classic mascot does, and `animation: off` gets under 3%.

What was learned:

- The mascot loop is the cost. The sky alone is negligible, but stepped on every mascot frame
  it doubled the total, so for sprite characters it now steps once every two seconds in calm
  weather (rain and snow keep the frame pace).
- Timing inside the script showed only about 4% of a core spent in PowerShell for a sprite.
  Moving the frame loop into compiled C# (`Sprite.Player`) did not lower the total measurably.
  The remainder is therefore WPF presenting the transparent window for each changed frame.
- Removing the window's drop shadow changed nothing. An opaque-window experiment gave
  inconsistent numbers and a black capture, so it was dropped.
- Identical consecutive frames now share one bitmap, so WPF redraws nothing for them.

Options not tried: a lower frame rate for idle, and a separate small window for the character
so only that surface is re-presented.

Not measured: the live widget over a long period after the change, and the fullscreen pause
(the code is in, nothing fullscreen was run against it).

## The artwork

- `Clawd_Animation_Atlas_Pack.zip` is the source. Ten atlases, 512x512, 8x8 grid of 64x64
  frames, binary alpha, 11 to 14 colours each, feet on row 54 in every grounded frame.
  Checked by `tools/sprite-test.ps1`.
- `Clawd_Companion_Art.zip` is 320x320 concept art with thousands of colours and a soft pixel
  grid. Reference only, not shipped.
- No frames exist for waking, surprised, exhausted or disconnected. They are derived from
  existing frames, see [ENGINES.md](ENGINES.md).
