# Design

A proposal. Nothing in this file is built yet except the `ember` theme.

## Vision

A small, quiet desktop companion for Claude Code. 70% utility, 20% personality, 10% delight.
Cozy pixel art on top of honest developer tooling: the numbers are the product, the character
is the reason to glance at them.

Rules that follow from it:

- The largest thing on the card is the number you act on (session limit).
- Nothing shown is invented. Unknown is shown as unknown, never as green.
- The character reacts only to observed facts.
- No reward for spending tokens.
- No email, prompt text or project names on the main card.

## Tokens

| Token | Hex | Use |
|---|---|---|
| bg | `#1C1D22` | window |
| bg-secondary | `#25262D` | cards, tracks |
| bg-elevated | `#2D2E36` | hover, selected, popups |
| accent | `#D97757` | session bar, selected outline, the one call to action |
| accent-warm | `#E6A080` | hover of accent, heatmap top step |
| text | `#EAE5DD` | primary |
| text-secondary | `#AAA59D` | labels, values of lesser rank |
| text-muted | `#85838B` | captions, timestamps |
| success | `#79CF9B` | under warn threshold, service up |
| warning | `#E7BB73` | over `warnPercent`, a session waiting |
| critical | `#E47A78` | over `critPercent`, limit hit, errors |
| model | `#AD99E7` | per-model limits only |

These go in as a new theme in `lib/theme.ps1` beside `ember`, which uses the upstream brush
mechanism. Colour is never the only signal: state also has text or shape.

Type: Segoe UI for text, tabular figures for numbers. Three sizes on the card: the hero number,
body, caption. Spacing on a 4 unit grid. Corner radius 10 on the window, 6 on inner cards.

## Main card layout

Top to bottom, collapsed:

1. **Header row.** Title left, settings and close right. No account line.
2. **Hero.** Session % large on the left, the character standing on the session bar on the
   right, sky behind. Under the bar: "resets in 2h 48m" and, once forecasting exists, "at this
   pace: full in 1h 10m" in warning colour only when it lands before the reset.
3. **Limits.** One row per limit `/usage` reports (week, per model), each a thin bar with
   percent and reset. Rendered from the parsed list, none hardcoded.
4. **Sessions.** One line: count, how many working, how many waiting. Waiting is the only
   state that gets colour.
5. **30 days.** The heatmap strip with three states (no data, zero, used), streak beside it.
6. **Footer.** Service status dot with text, last update time.

Expanded adds token totals split into input, output and cache, the rank, and the history chart.
The quip line stays, uses output tokens only, and is the one place for humour.

## Phase 1 spec

Scope: restyle and relabel what exists. No new data sources.

Acceptance criteria:

- Session % is the largest element. Used, remaining and reset are readable at arm's length.
- Every limit `/usage` reports is shown from the parsed list.
- Heatmap shows no data, zero and used as three distinct states.
- Token line labels input, output and cache separately. Comparisons use output tokens only.
- The two token-burn badges are replaced or removed.
- No email on the main card. Status never shows green when unknown.
- Collapsed card is no taller than today's.
- CPU no worse than the figures in [AUDIT.md](AUDIT.md).
- `tools/smoke.ps1 -Cases start -MockClaude` passes.
