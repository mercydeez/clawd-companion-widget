"""Token stats for the widget: reads Claude Code's local transcripts, writes tokens.json.

  python tokens.py           rebuild tokens.json (lib/tokens.ps1 runs this every few minutes)
  python tokens.py --check   self-test

No network, no tokens spent: only ~/.claude/projects/**/*.jsonl is read.
"""
import glob, json, os, sys, tempfile
from datetime import date, datetime, timedelta
from pathlib import Path

HERE = Path(__file__).resolve().parent
LOGS = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude") / "projects"

# Rough sizes in tokens (word count x 1.33). Close enough for a joke.
HP, LOTR, WAR_PEACE, ATTENTION, CONTEXT, WIKIPEDIA = 1.45e6, 640e3, 780e3, 10e3, 200e3, 6e9
RANKS = [(0, "Prompt Padawan"), (1e6, "Token Tinkerer"), (10e6, "Context Goblin"),
         (50e6, "Gradient Gremlin"), (200e6, "Attention Head"), (1e9, "Token Dragon"),
         (5e9, "Singularity Intern")]


# ---------------------------------------------------------------- reading ---

def record(d):
    """One transcript line -> (dedupe key, [day, hour, model, in+cache_write, out, cache_read])."""
    if not isinstance(d, dict) or d.get("type") != "assistant":
        return None
    m = d.get("message")
    u = m.get("usage") if isinstance(m, dict) else None
    if not isinstance(u, dict) or not d.get("timestamp") or m.get("model") == "<synthetic>":
        return None
    t = datetime.fromisoformat(d["timestamp"].replace("Z", "+00:00")).astimezone()
    g = lambda k: u.get(k) or 0
    key = f'{m.get("id") or d.get("uuid")}:{d.get("requestId") or ""}'
    return key, [t.strftime("%Y-%m-%d"), t.hour, m.get("model") or "?",
                 g("input_tokens") + g("cache_creation_input_tokens"),
                 g("output_tokens"), g("cache_read_input_tokens")]


def keep(out, key, rec):
    # The same message is logged once per streamed chunk; the fullest copy has the most output.
    if key not in out or rec[4] >= out[key][4]:
        out[key] = rec


def scan(path):
    out = {}
    with open(path, "rb") as f:
        for line in f:
            if b'"output_tokens"' not in line:
                continue
            try:
                r = record(json.loads(line))
            except ValueError:  # half-written last line; picked up on the next pass
                continue
            if r:
                keep(out, *r)
    return out


def aggregate(per_file):
    merged = {}
    for recs in per_file:  # resumed sessions copy old messages into new files
        for key, rec in recs.items():
            keep(merged, key, rec)
    days, hours, models = {}, [0] * 24, {}
    for day, hour, model, inp, out, cread in merged.values():
        tok = inp + out
        d = days.setdefault(day, [0, 0])
        d[0] += tok
        d[1] += cread
        hours[hour] += tok
        models[model] = models.get(model, 0) + tok
    return days, hours, models


# ------------------------------------------------------------------ stats ---

def x(n):
    return f"{n:,.0f}" if n >= 100 else f"{n:.0f}" if n >= 10 else f"{n:.1f}" if n >= 1 else f"{n:.2f}"


def short(n):
    for div, s in ((1e9, "B"), (1e6, "M"), (1e3, "K")):
        if n >= div:
            return f"{n / div:.1f}{s}"
    return str(int(n))


def hour12(h):
    return f"{h % 12 or 12} {'am' if h < 12 else 'pm'}"


def stats(days, hours, models, today):
    tok = lambda d: days.get(d.isoformat(), [0])[0]
    total = sum(v[0] for v in days.values())
    cache_read = sum(v[1] for v in days.values())
    active = sorted(d for d, v in days.items() if v[0])

    longest = run = weekend = 0
    if active:
        d = date.fromisoformat(active[0])
        while d <= today:
            v = tok(d)
            run = run + 1 if v else 0
            longest = max(longest, run)
            weekend += v if d.weekday() >= 5 else 0
            d += timedelta(days=1)
    # Mid-day with nothing yet shouldn't show a broken streak: count back from yesterday.
    current, d = 0, today if tok(today) else today - timedelta(days=1)
    while tok(d):
        current, d = current + 1, d - timedelta(days=1)

    # Quantile steps so one monster day doesn't flatten the rest.
    vals = sorted(days[d][0] for d in active)
    cuts = [vals[int(len(vals) * p)] for p in (.25, .5, .8)] if vals else []
    level = lambda v: 0 if not v else 1 + sum(v > c for c in cuts)
    last30 = [{"d": (today - timedelta(days=i)).isoformat(), "t": tok(today - timedelta(days=i)),
               "l": level(tok(today - timedelta(days=i)))} for i in range(29, -1, -1)]

    best = max(active, key=lambda d: days[d][0]) if active else None
    peak = max(range(24), key=lambda h: hours[h])
    share = lambda a, b: sum(hours[a:b]) / (total or 1)
    i = sum(total >= r[0] for r in RANKS) - 1
    nxt = RANKS[i + 1] if i + 1 < len(RANKS) else None
    top = days[best][0] if best else 0
    t_today = tok(today)

    badges = [
        ("Night Owl", share(0, 5) >= .2, "20% of tokens between midnight and 5 am"),
        ("Early Bird", share(5, 9) >= .15, "15% of tokens between 5 and 9 am"),
        ("1M Day", top >= 1e6, "a single day over 1M tokens"),
        ("10M Day", top >= 10e6, "a single day over 10M tokens"),
        ("Week Streak", longest >= 7, "7 days in a row"),
        ("Month Streak", longest >= 30, "30 days in a row"),
        ("Weekend Warrior", weekend / (total or 1) >= .35, "35% of tokens on weekends"),
        ("Cache Money", cache_read / ((cache_read + total) or 1) >= .9, "90% of what Claude read came from cache"),
        ("Model Hopper", len(models) >= 3, "used 3 or more models"),
        ("Centurion", len(active) >= 100, "100 active days"),
    ]
    quips = [
        f"≈ {x(total / HP)} Harry Potter series. Still no Hogwarts letter.",
        f"≈ {x(total / LOTR)}× The Lord of the Rings. One does not simply stop prompting.",
        f"\"Attention Is All You Need\", read {x(total / ATTENTION)} times.",
        f"Enough to fill a 200K context window {x(total / CONTEXT)} times.",
        f"{total / WIKIPEDIA * 100:.1f}% of the way through English Wikipedia.",
        f"Typing it yourself at 40 wpm: {x(total * .75 / 40 / 60 / 24)} days, no sleep.",
        f"Today: {x(t_today / WAR_PEACE)} War and Peaces. Tolstoy is sweating."
        if t_today else "Zero tokens today. Touching grass? Suspicious.",
    ]
    return {
        "today": t_today, "total": total, "cacheRead": cache_read, "activeDays": len(active),
        "last30": last30, "streak": current, "longest": longest,
        "best": {"d": best, "t": top},
        "peak": {"hour": peak, "label": hour12(peak), "share": round(hours[peak] / (total or 1), 3)},
        "rank": {"level": i + 1, "name": RANKS[i][1], "next": nxt[1] if nxt else None,
                 "toNext": (nxt[0] - total) if nxt else 0,
                 "progress": (total - RANKS[i][0]) / (nxt[0] - RANKS[i][0]) if nxt else 1},
        "badges": [{"name": n, "on": on, "why": w} for n, on, w in badges],
        "quips": quips,
        "hours": hours,
    }


# ------------------------------------------------------------------ build ---

def write(path, text):
    tmp = str(path) + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def build(logs=LOGS, out_dir=HERE, today=None):
    cache_path = Path(out_dir) / "tokens-cache.json"
    try:
        cache = json.loads(cache_path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        cache = {}
    # Entries for deleted logs are kept on purpose: Claude Code prunes old
    # transcripts, and the cache is what preserves that history.
    for p in glob.iglob(str(Path(logs) / "**" / "*.jsonl"), recursive=True):
        try:
            st = os.stat(p)
            sig = [st.st_size, st.st_mtime_ns]
            if cache.get(p, [None])[0] != sig:
                cache[p] = [sig, scan(p)]
        except OSError:
            continue
    # ponytail: whole cache rewritten each pass; switch to sqlite if it gets slow
    write(cache_path, json.dumps(cache, separators=(",", ":")))
    data = stats(*aggregate(v[1] for v in cache.values()), today or date.today())
    data["updated"] = datetime.now().isoformat(timespec="seconds")
    write(Path(out_dir) / "tokens.json", json.dumps(data, ensure_ascii=False))
    return data


def check():
    def line(mid, out, ts="2026-01-05T12:00:00Z", typ="assistant"):
        return json.dumps({"type": typ, "timestamp": ts, "requestId": "r1", "message": {
            "id": mid, "model": "m", "usage": {
                "input_tokens": 10, "output_tokens": out,
                "cache_creation_input_tokens": 5, "cache_read_input_tokens": 100}}})
    with tempfile.TemporaryDirectory() as tmp:
        logs = Path(tmp) / "logs" / "proj"
        logs.mkdir(parents=True)
        (logs / "a.jsonl").write_text("\n".join([
            line("A", 5), line("A", 50),                # streamed twice: count the fuller one
            line("B", 1, ts="2026-01-06T12:00:00Z"),
            line("C", 999, typ="user"),                 # not an assistant message
            '{"output_tokens": broken',                 # half-written line
        ]))
        (logs / "b.jsonl").write_text(line("A", 50))    # same message copied into a resumed session
        today = date(2026, 1, 7)                        # nothing yet today: streak counts from yesterday
        for _ in range(2):                              # second pass comes from the cache
            s = build(Path(tmp) / "logs", tmp, today)
            assert s["total"] == (15 + 50) + (15 + 1) and s["cacheRead"] == 200, s
            assert s["streak"] == 2 and s["longest"] == 2 and s["activeDays"] == 2, s
            assert s["best"] == {"d": "2026-01-05", "t": 65} and len(s["last30"]) == 30, s
            assert s["last30"][-1]["t"] == 0 and s["last30"][-2]["t"] == 16, s
        (logs / "b.jsonl").unlink()                     # pruned logs keep their history
        assert build(Path(tmp) / "logs", tmp, today)["total"] == 81
    print("ok")


if __name__ == "__main__":
    check() if "--check" in sys.argv else build()
