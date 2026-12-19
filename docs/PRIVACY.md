# Privacy

No backend, no telemetry, no account of its own. The widget reads local files and asks the
Claude Code CLI already installed and signed in on this machine.

## What is read locally

| What | Where | Used for |
|---|---|---|
| Transcripts | `~/.claude/projects/**/*.jsonl` | Token counts only (`tokens.py`). Message text is not kept, shown or sent anywhere. Output: `tokens.json`, `tokens-cache.json`, numbers only. |
| Session files | `~/.claude/sessions/<pid>.json` | Busy, waiting, idle, and the folder name of each session. |
| Limits | output of `claude -p "/usage"` | Percentages and reset times. |
| Account | output of `claude auth status` | Plan and email for the footer line. Off in the local config (`showAccount`). |

## What leaves the machine

| To | What is sent | When |
|---|---|---|
| Anthropic, through the `claude` CLI | Whatever the CLI sends for `/usage` and `auth status` | Every 60 s and every 10 min |
| status.claude.com | A plain GET | Every 2 min, if `showStatus` |
| GitHub (upstream repository) | A plain GET for the latest release and changelog | Hourly |
| Open-Meteo, or api.met.no as fallback | Latitude and longitude | Every 15 min, only if coordinates are known |
| ipwho.is | Your IP address, by connecting | **Only if `weatherByIp` is `true`. Default is off.** |

Weather: with `weatherByIp` off and no coordinates, there is no weather request at all and the
sky follows the clock. To get weather without the IP lookup, set `weatherLat` and `weatherLon`
in `config.json`.

## Credentials

The widget holds none. Sign-in belongs to the Claude Code CLI and stays in its own store.
Nothing from `/usage` or `auth status` is written to logs beyond error text.

## Features that spend tokens

All off in the local config, code kept: chat (`showChat`), actions, lists, reminders and tasks
that call `claude -p`. The character never calls a model. Its animation and reactions are local.

## Files the widget writes

`config.json`, `tokens.json`, `tokens-cache.json`, `usage-history.json`, `widget-error.log`
and a few `*-state.json` files, all in the widget's folder, all ignored by git.
