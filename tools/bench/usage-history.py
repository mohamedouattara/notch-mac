"""Daily token use of Claude Code and Codex on this Mac, from their local logs (nothing leaves the Mac).
Run: python3 tools/bench/usage-history.py [days]  → prints one line per day and writes usage-history.json here.
Compare the days before and after a change; the tokens per message show whether sessions got lighter."""
import collections, datetime, glob, json, os, sys

days = int(sys.argv[1]) if len(sys.argv) > 1 else 21
tz = datetime.datetime.now().astimezone().tzinfo
day = lambda ts: datetime.datetime.fromisoformat(ts.replace("Z", "+00:00")).astimezone(tz).strftime("%Y-%m-%d")
claude, codex = collections.defaultdict(collections.Counter), collections.defaultdict(collections.Counter)

for f in glob.glob(os.path.expanduser("~/.claude/projects/*/*.jsonl")):
    for line in open(f, errors="ignore"):
        try: e = json.loads(line)
        except ValueError: continue
        u = (e.get("message") or {}).get("usage")
        if e.get("type") != "assistant" or not u or not e.get("timestamp"): continue
        c = claude[day(e["timestamp"])]
        c["read"] += u.get("input_tokens", 0) + u.get("cache_creation_input_tokens", 0) + u.get("cache_read_input_tokens", 0)
        c["out"] += u.get("output_tokens", 0); c["msgs"] += 1

for f in glob.glob(os.path.expanduser("~/.codex/sessions/**/*.jsonl"), recursive=True):
    for line in open(f, errors="ignore"):
        try: e = json.loads(line)
        except ValueError: continue
        p = e.get("payload") or {}
        if p.get("type") != "token_count" or not p.get("info"): continue
        u = p["info"].get("last_token_usage") or {}
        c = codex[day(e["timestamp"])]
        c["read"] += u.get("input_tokens", 0); c["out"] += u.get("output_tokens", 0) + u.get("reasoning_output_tokens", 0); c["turns"] += 1

rows = []
for d in sorted(set(claude) | set(codex))[-days:]:
    r = {"day": d, "claude_read": claude[d]["read"], "claude_out": claude[d]["out"], "claude_msgs": claude[d]["msgs"],
         "codex_read": codex[d]["read"], "codex_out": codex[d]["out"], "codex_turns": codex[d]["turns"]}
    rows.append(r)
    per = r["claude_read"] // r["claude_msgs"] if r["claude_msgs"] else 0
    print(f'{d}  Claude {r["claude_read"]/1e6:7.1f} M read, {per/1e3:5.0f} k per message  |  Codex {r["codex_read"]/1e6:6.1f} M read')
json.dump(rows, open("usage-history.json", "w"), indent=1)
