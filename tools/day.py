#!/usr/bin/env python3
"""Sums up Chama's diary. day.py [YYYY-MM-DD]: that day (default today), then the last 7 days in one line each."""
import collections, datetime, json, os, statistics, sys

FOLDER = os.path.expanduser("~/Library/Application Support/Chama/diary")

def load(day):
    try: return [json.loads(l) for l in open(f"{FOLDER}/{day}.jsonl") if l.strip()]
    except FileNotFoundError: return []

def sums(E):
    k = collections.defaultdict(list)
    for e in E: k[e["kind"]].append(e)
    did, thought = k["did"], k["thought"]
    after = sorted(e["after"] for e in did if "after" in e)
    seen, again = [], 0
    for e in k["heard"]:  # said nearly the same thing twice within six requests: it probably went wrong
        w = set(e.get("text", "").lower().split())
        again += any(len(w & o) >= 0.6 * max(len(w | o), 1) and len(w) > 2 for o in seen[-6:])
        seen.append(w)
    return k, dict(requests=len(k["heard"]), steps=len(did), failed=sum(not e.get("ok", True) for e in did), asked=len(k["asked"]),
        unclear=sum(e.get("taken as") == "something else" for e in k["answered"]), repeats=again, ignored=len(k["ignored"]), stops=len(k["stopped"]),
        stalls=len(k["stalled"]), errors=len(k["error"]), typical=round(statistics.median(after), 1) if after else None,
        slow=round(after[int(.9 * (len(after) - 1))], 1) if after else None, answers=len(thought), wasted=sum(e.get("dropped", False) for e in thought),
        tokens=sum(e.get(t, 0) for e in thought for t in ("tokens new", "tokens reread", "tokens written")),
        written=sum(e.get("tokens written", 0) for e in thought), dollars=round(sum(e.get("dollars", 0) for e in thought), 2),
        plan_week_percent=round(100 * max((e.get("week", 0) for e in thought), default=0)))

def main(day):
    k, s = sums(load(day))
    print(f"== {day}\n" + "\n".join(f"{n}: {v}" for n, v in s.items()))
    print("(typical/slow: seconds from your last word to the first step. dollars: what these tokens would cost at list price; on the plan they are included. plan_week_percent: all Claude use on the account, not just Chama)")
    def show(title, rows):
        if rows: print(f"\n-- {title}"); [print("  ", r) for r in rows]
    t = lambda e: e["at"][11:19]
    show("failed steps", [f'{t(e)} #{e["request"]} {e.get("app")}: {str(e.get("what"))[:120]} {e.get("why", "")}' for e in k["did"] if not e.get("ok", True)])
    show("questions it asked", [f'{t(e)} #{e["request"]} {e.get("text")}' for e in k["asked"]])
    show("answers it didn't take as yes or no", [f'{t(e)} "{e.get("text")}" to: {e.get("question")}' for e in k["answered"] if e.get("taken as") == "something else"])
    show("slowest first steps", [f'{e["after"]:.1f} s {t(e)} #{e["request"]} {str(e.get("what"))[:80]}' for e in sorted((e for e in k["did"] if "after" in e), key=lambda e: -e["after"])[:6]])
    show("slowest answers from Claude", [f'{e["first word"]:.1f} s to first word, {t(e)} #{e["request"]}, {e.get("tokens new", 0) + e.get("tokens reread", 0)} tokens in memory' for e in sorted(k["thought"], key=lambda e: -e.get("first word", 0))[:6]])
    show("errors, freezes and stops", [f'{t(e)} #{e["request"]} {e["kind"]} {e.get("text", e.get("seconds", ""))}' for e in k["error"] + k["stalled"] + k["stopped"]])
    print("\n-- last 7 days: requests / failed / asked / repeats / typical s / slow s / tokens / dollars")
    d = datetime.date.fromisoformat(day)
    for i in range(6, -1, -1):
        x = (d - datetime.timedelta(i)).isoformat(); _, s = sums(load(x))
        if s["requests"]: print("  ", x, *(s[n] for n in ("requests", "failed", "asked", "repeats", "typical", "slow", "tokens", "dollars")), sep="  ")

if __name__ == "__main__": main(sys.argv[1] if len(sys.argv) > 1 else datetime.date.today().isoformat())
