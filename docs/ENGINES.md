# Engines

## Sprite animation engine

As built. Files: `lib/sprite.ps1` (engine), `lib/sprite-ui.ps1` (the widget's side),
`characters/characters.json` (all animation data), `characters/<id>.png` (one atlas each).

### Assets

- Atlas: 512x512, 8 columns x 8 rows of 64x64 frames. Frame `n` is at column `n % 8`, row `n / 8`.
- Origin: x = 32, ground line y = 55 (feet end on row 54). Every character shares it.
- Rows: idle, walk, think, work, sleep, celebrate, wave, jump.
- Adding a character: drop `<id>.png` into `characters/` and add `{ id, name, blurb }` to the
  `characters` list. No code changes.

### Rendering

One WPF `Image` with nearest-neighbour scaling. Frames are frozen `CroppedBitmap`s cut once
per character and cached. Frames drawn identically share one bitmap, so showing them again
redraws nothing. A sprite pixel is always a whole number of screen pixels (window scale x
display DPI, rounded), and the picture's position is snapped to the screen pixel grid.

### State machine

Compiled C# (`Sprite.Machine`, `Sprite.Player`), added with `Add-Type`. No install.

- A **loop** runs while nothing else happens: idle, walk, work, sleep, beckon, exhausted, offline.
- A **shot** plays once on top of it, then the loop resumes: wave, jump, celebrate, think,
  wake, surprised.
- A shot interrupts a shot of the same or lower priority, never a higher one.
- A loop change waits for a playing shot to finish.
- `Sprite.Player` also does the walk to a target, the mirror when walking left, and dimming.

### What the character does, and why

Only observed facts drive it. Nothing is guessed.

| Observed | Animation |
|---|---|
| A session is busy | work |
| A session waits for you | surprised once, then beckon, with a "?" bubble |
| Nothing running, or you were away 10 minutes | sleep |
| Leaving sleep | wake once |
| Main limit used up | exhausted (dimmed) |
| `/usage` not answering and no numbers yet | offline (dimmed), with a "x" bubble |
| The main limit dropped by 20 points or more (window reset) | celebrate once |
| Idle | idle, and every 12 to 40 s a stroll or a small act, picked by weight |
| Click | wave, think or celebrate by weight, plus a heart. Double click: jump |

Derived animations, built from existing frames because the pack has none for them:
**wake** (sleep frames into idle), **surprised** (jump take-off held), **beckon** (wave, then a
pause), **exhausted** (first sleep frame, dimmed), **offline** (first idle frame, dimmed).

### Timing and cost

One shared timer, the existing `$mascotTimer`. Its interval is the time until the picture
next changes: a pose held over several frames is one tick. That is 1 to 2 ticks a second idle
or asleep, about 5 while working, 10 while walking. A tick is one call into compiled code.
The mood is re-read at most every 400 ms. The timer stops when the window is hidden, the mascot
is off, or a fullscreen app or the lock screen is in front (checked every 10 s refresh).

The character is a rectangle painted with a brush whose window moves over the whole atlas,
so the atlas stays one texture.

`animation` in `config.json`: `full` (default), `calm` (no strolls or random acts), `off` (one
still frame, one tick a second).

Measured cost is in [AUDIT.md](AUDIT.md).

### Character selector

Settings, Look tab, "Character". One card per character with an animated preview, name and
one-line description. The selected card is outlined. Hovering a card makes it wave. A click
switches at once and saves `character` in `config.json`. "Classic" is upstream's terminal
Clawd, and the skin picker shows only for it. Previews animate only while Settings is open.

### Tools

- `tools/sprite-test.ps1`: atlas checks, config checks, state machine and player asserts.
- `tools/anim-preview.ps1`: dev-only window. Pick character and animation, change speed,
  pause, step frames (arrow keys, space), 6x zoom with ground and anchor guides.
  `-Shot out.png -Character <id>` renders every animation to one picture without a window.
- `tools/cpu-profile.ps1`: CPU per case in sandboxed copies. `-ShotDir` also saves a picture
  of each copy's window.

### Not done

- No layered sprites (body, eyes, accessory). One atlas per character is 170 KB for all ten.
- No mouse-following eyes, no confetti, sweat or dust in sprite mode.
- No detection of the widget being fully covered by another window. Only hidden and fullscreen.
- Character names and blurbs are English only.
- With a sprite character an animated scene steps once a second, so snow falls slowly.
- The working state is above the CPU target, see [AUDIT.md](AUDIT.md).

## Scenes and sky

From upstream (`lib/scene.ps1`, `lib/sky.ps1`): space, ocean, christmas, halloween,
cyberpunk, and a day and night sky. Changes, all for CPU:

- The sky's stars, clouds and fog keep time by the clock. In calm weather the sky steps every
  360 ms under the classic Clawd and every five seconds under a sprite; rain and snow keep
  the mascot's pace.
- A scene that sets `dt = $true` (Christmas so far) moves by the clock too, through
  `$script:Scene.dt`, at most three beats a step. It is stepped about every 180 ms under the
  classic Clawd and once a second under a sprite. Scenes without `dt` still step with every
  tick of the classic Clawd.
- The classic Clawd steps every 180 ms, two beats at a time, while he is idle and nothing
  else moves (`$script:Mz.n`, `lib/mascot-step.ps1`). Anything else puts him back on 90 ms.

New environments are a later phase, see [ROADMAP.md](ROADMAP.md).
