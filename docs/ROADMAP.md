# Roadmap

## Done on branch `companion`

- CPU profiled, and the tool to repeat it (`tools/cpu-profile.ps1`).
- Sprite animation engine, ten characters, character selector, dev preview tool.
- CPU to target for a sprite character at rest: 2.4% of one core idle, 0.5 to 1.0% hidden.
- Sky and scenes stepped slowly for sprite characters. Fullscreen and lock-screen pause.
- Weather lookup by IP made opt-in.
- Upstream extras switched off in the local `config.json` (chat, reminders, tasks, actions,
  lists, PC tips, account line). The code is untouched; set the `show*` keys to `true` to
  bring any of them back.

## Next

1. **Visual overhaul.** The spec and acceptance criteria are in [DESIGN.md](DESIGN.md). Includes
   the heatmap states, token labels and badge fixes from the audit.
2. **CPU, the rest.** The classic Clawd (8 to 11%, 11 to 13% with Christmas): compiling his
   and the scene's step scripts would roughly halve it (estimate: 5 to 6%) but not reach 3%,
   since a third of the rest is drawing. About 1,000 lines to port. The sprite working state (5.3%), the
   Settings window while open, smooth snow under a sprite at low cost.
3. **Companion depth.** Dialogue from local templates (no AI calls), a name for the
   character, eyes that follow the mouse.
4. **Forecast.** "Full in N minutes at this pace" from `usage-history.json`, threshold
   notifications that carry no prompt or project text.
5. **Sessions view.** Per-session rows. Focus-the-terminal only for terminal sessions, where
   it is reliable.
6. **Hooks, opt-in.** Claude Code Stop and Notification hooks for "turn finished". Needs an
   edit of `~/.claude/settings.json`, so it asks first.
7. **Analytics and achievements.** A fuller view behind the heatmap. Achievements for habits
   (streaks, days under the limit), never for volume.
8. **Environments.** Refine the existing `space` scene first, then add others one at a time.

Not planned: autonomous permission approval, anything that bypasses provider limits, any
backend, any telemetry.

## Test plan

| Check | How | State |
|---|---|---|
| Atlases valid, animations resolve, state machine and player behave | `tools/sprite-test.ps1` | Passes: 10 characters, 13 animations |
| Widget starts with the sprite modules | `tools/smoke.ps1 -Cases start -MockClaude` | Passes |
| Token stats | `python tokens.py --check` | Passed on the previous branch, not re-run here (file unchanged) |
| Sprite draws in the hero area at the right size | window capture from a sandboxed copy | Seen: idle (Cosmo), waiting with "?" (Luna) |
| Character selector lists all characters, marks the selected one | window capture of Settings | Seen. Clicking a card was not exercised |
| Every animation of a character | `tools/anim-preview.ps1 -Shot` | Seen for Cosmo only |
| Dev preview window | launch | Opens without errors. Controls not exercised |
| CPU | `tools/cpu-profile.ps1` | Measured: idle and hidden on target, see [AUDIT.md](AUDIT.md) |
| Live widget starts with the new config | started via `start-widget.vbs` | Running, no error log. Not looked at on screen |
| Selection persists across a restart | pick in Settings, restart | Not verified by click. The key loads from `config.json` at start |
| Fullscreen pause | lock screen in front | Seen: animation stops, 1.1 to 1.6% of a core. A fullscreen app was not tried |
| Widget survives lock and unlock | 85 min locked, then unlocked | Survived once. An earlier instance had stopped with no error log; cause unknown |
| Christmas scene draws with a sprite | window capture | Seen |
| Christmas scene and night sky draw with the classic Clawd after the clock changes | window capture | Seen. Motion judged from code, not watched on screen |
| Classic Clawd's calm step engages | step tally in a sandboxed copy (`CUW_PROF_EXTRA`) | 70% of idle steps at 180 ms |
| Other smoke cases (update, rollback, locked, tasks) | `tools/smoke.ps1` | Not run |
| Languages other than English | | Character strings fall back to English |
