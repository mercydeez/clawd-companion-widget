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

1. **CPU.** Was the worst problem. See below: targets met for a sprite character at rest.
2. **Token block labels.** "tokens" lumps input, cache writes and output, and the jokes use
   that sum. Two badges (1M Day, 10M Day) reward burning tokens. Not fixed in this pass.
3. **Heatmap** cannot tell "no data" from "zero usage". Not fixed in this pass.
4. **Flat hierarchy.** Nine near-equal text rows, no forecast. Not fixed in this pass.
5. **RAM.** 230 to 245 MB working set. PowerShell + WPF cannot be made small without a rewrite.

Fixed in this pass: the email on the main card (`showAccount` off in the local config) and the
weather lookup that sent the IP address to a third party by default.

## CPU

Measured with `tools/cpu-profile.ps1`: a sandboxed copy of the widget per case, extras off,
`ember` theme unless said, mood pinned so the result does not depend on what the real sessions
are doing. Percent of **one** core over 60 s. Run-to-run noise is about one point (the `/usage`
probe and other background work land in some samples and not others).

| Case | Before | Now |
|---|---|---|
| Live widget as first found, extras on (33 min average) | 29, with spikes of 30 to 91 | |
| Classic Clawd, idle | 10 to 20, then 14.6 | 8.0 to 11.4 (back to back: 14.6 and 429 Mcycles/s before, 8.5 and 242 now; a later run 11.4 and 336) |
| Classic Clawd, Christmas theme | 26.4 to 28.6 (790 to 877 Mcycles/s) | 10.6 to 12.9 (322 to 379 Mcycles/s), measured back to back |
| Live widget, classic Clawd and Christmas, extras off | 36.5 | 14.0 (417 Mcycles/s, 263 MB, one 60 s sample) |
| Sprite character, idle | | 2.4 to 2.6 |
| Sprite character, asleep | | 3.2 |
| Sprite character, working | | 5.3 |
| Sprite character, animation off | | 3.5 (noise: it does less than idle) |
| Sprite character, Christmas theme, idle | 11 to 13 | 3.2 |
| No mascot, no sky (the floor) | 0.8 to 1.9 | 1.4 |
| Window hidden | 1.2 to 2.1 | 0.5 to 1.0 |
| Screen locked or fullscreen app in front | | 1.1 to 1.6 (measured before the last fixes) |
| Live widget through 85 minutes of locked screen | | 1.2 |

**Targets: 3% visible and idle, 1% hidden.** Met for idle and hidden. Asleep is at the line.
Working is above it at 5.3%; that state lasts only while a session is busy. Memory is 230 to
245 MB, down from 290 to 350.

What the cost was, in the order it was found:

1. **The window's drop shadow.** An effect on the root element makes WPF redraw the whole
   window for any change inside it, so every sprite frame redrew everything: 5 to 7 ms of
   render-thread CPU per frame. The shadow was also clipped by the window's own edge and
   drew nothing visible. Removed. This was the largest single cost.
2. **The refresh.** Every 10 s it re-read and re-parsed every skin file (about 80 ms) and
   every session file (30 to 80 ms). Both are now parsed only when a file changes.
3. **Frame rate.** Idle, sleep and work loops are slower, a pose held over several frames
   is one tick, the calm sky steps every 5 s.
4. **Where it is drawn.** Without the shadow, drawing this small transparent window on the
   CPU is cheaper than on the video card, which has to be read back every frame, and takes
   about 90 MB less memory (`softwareRender`, on by default). Themes with an animated scene
   are the opposite, so they stay on the video card.
5. **Animated scenes.** A Christmas scene step was about 16 ms of script plus a full-window
   redraw, 11 times a second. It now keeps time by the clock (`dt` in `lib/scene.ps1`), so it
   steps about every 180 ms without slowing the snow, and touches the garland and the static
   scenery only when they change. With a sprite character a scene gets one step a second.
6. **Hidden.** In the tray the refresh runs every 30 s.
7. **The classic Clawd.** Each of his steps is 3 to 5 ms of script, 11 a second. While he is
   idle with nothing else moving (no act, bubble, whistle, sweat, hearts blinking, rain or
   snow in the sky, or a scene without a clock) he steps every 180 ms and moves two beats at
   a time: same speed, same odds of starting a walk or an act. That is about 70% of his
   steps when idle. The calm sky steps every 360 ms. The hearts rebuild their tooltip only
   when its text changes.

Tried and dropped: an opaque window (no gain), compiling the frame loop (no gain by itself,
kept because it is simpler), one atlas texture instead of a bitmap per frame (no gain, kept).

"% of one core" is time, and this laptop clocks its CPU down at low load, so the same work
takes longer when there is less of it: the classic Clawd's 44% cut in cycles shows as 42%
in time, and runs of the same code differ by up to two points. `tools/cpu-profile.ps1` now
prints both.

Trade-offs made: with a sprite character, snow in the Christmas theme falls at about a third
of its speed, and other animated scenes move in one-second steps. The classic Clawd's walk
takes slightly slower steps while he strolls (360 ms a foot instead of 270), and stars
twinkle in 360 ms steps.

Still above target: the classic Clawd (8 to 11%) and Classic with Christmas (11 to 13%).
Where the rest goes, with Christmas (one 20 s window): his and the scene's step scripts 6.2%
of a core (Step-Mascot 3.0, Step-Scene 1.8, refresh and hearts 1.1), layout 0.7%, drawing
on the render thread 3.3%, other threads 1.7%. Compiling the step scripts, as was done for
the sprite player, would remove most of the 6.2% but none of the drawing: an estimated 5 to
6%, still above target. Not tried. A sprite character is 2.5%, 3.2 to 4.6% with Christmas.

Not measured: the Settings window after these changes (it was 10 to 12% while open, and
still has its own shadow), animated themes other than Christmas, the classic Clawd while
working or asleep, and the live widget over a long visible period.

## The artwork

- `Clawd_Animation_Atlas_Pack.zip` is the source. Ten atlases, 512x512, 8x8 grid of 64x64
  frames, binary alpha, 11 to 14 colours each, feet on row 54 in every grounded frame.
  Checked by `tools/sprite-test.ps1`.
- `Clawd_Companion_Art.zip` is 320x320 concept art with thousands of colours and a soft pixel
  grid. Reference only, not shipped.
- No frames exist for waking, surprised, exhausted or disconnected. They are derived from
  existing frames, see [ENGINES.md](ENGINES.md).
