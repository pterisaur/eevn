"""Seed an Eevn home for one state of a weekly limit. Not used by the app.

Usage: python3 scripts/week-fixture.py HOME STATE
States: week-behind, week-onpace, week-ahead, week-farahead, week-used, week-stale, week-resetday,
week-early, week-new, week-dayoff, week-auto, week-autoover.
Prints the TAKTI_NOW value to use with it.

The comps' week: Thu Dec 17 2026 at 3 PM to Thu Dec 24 at 3 PM Denver. With work hours of 8 to 5,
that is 2/9 of a day, six days and 7/9 of a day: 7.0 days, so a full day's share is 14.3%.
All numbers are made up.
"""
import json
import sys
from datetime import datetime, timedelta, timezone

home, state = sys.argv[1], sys.argv[2]
DENVER = timezone(timedelta(hours=-7))
START = datetime(2026, 12, 17, 15, tzinfo=DENVER)
SHARE = 100 / 7
# Percent used on each past day, then today; the moment; minutes since the reading.
STATES = {
    "week-behind": ([1.4, 5.7], 3, (19, 12, 30), 1),
    "week-onpace": ([3.2, 14.3], 6.4, (19, 12, 30), 2),
    "week-ahead": ([3.4, 24, 13.2, 14.6], 12, (21, 12, 30), 4),
    "week-farahead": ([5, 26, 22, 21], 19, (21, 12, 30), 4),
    "week-used": ([6, 27, 25, 24], 18, (21, 12, 30), 4),
    "week-stale": ([3.2, 14.3], 6.4, (19, 16, 15), 183),
    "week-resetday": ([SHARE * 2 / 9] + [SHARE] * 6, 5, (24, 11, 30), 2),
    "week-early": ([10, 22], 5, (19, 12, 30), 2),
    "week-new": ([], 0, (24, 15, 5), 2),
    "week-auto": ([3.2, 6.4], 7, (19, 12, 30), 2),
    "week-autoover": ([3.2, 6.4], 20, (19, 12, 30), 2),
    "week-dayoff": ([3.2, 14.3], 1, (19, 12, 30), 2),
}
past, today, (day, hour, minute), age = STATES[state]
now = datetime(2026, 12, day, hour, minute, tzinfo=DENVER)
taken = now - timedelta(minutes=age)
if state == "week-new":
    START += timedelta(days=7)
resets = START + timedelta(days=7)


def iso(d):
    return d.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def at(d, h, m=0):
    return datetime(2026, 12, d, h, m, tzinfo=DENVER)


settings = {"noWorkDaysFile": "", "holidayCalendarID": "none"}
if state == "week-dayoff":
    settings["weeklyRegularDaysOff"] = [1, 7]
if state.startswith("week-auto"):
    settings["autoRepace"] = True
json.dump(settings, open(f"{home}/settings.json", "w"))

points, used = [(START + timedelta(minutes=2), 0.0)], 0.0
for i, spent in enumerate(past):
    d = 17 + i
    if i:
        points += [(at(d, 0, 1), used), (at(d, 12), used + spent * 0.5)]
    used += spent
    points.append((at(d, 23, 58), used))
if past:
    points.append((at(day, 0, 3), used))
if state == "week-early":
    points += [(at(day, 9, 55), used), (at(day, 10, 0), 0.0)]
    used = 0.0
used += today
points.append((taken, used))
with open(f"{home}/history.jsonl", "w") as f:
    # One earlier reading from a monthly cap: it must never mix with the week.
    f.write(json.dumps({"t": iso(START + timedelta(minutes=1)), "used": 640.0, "limit": 1250, "source": "oauth"}) + "\n")
    for t, u in points:
        f.write(json.dumps({"t": iso(t), "used": round(u, 2), "limit": 100, "source": "oauth", "plan": "weekly", "resetsAt": iso(resets)}) + "\n")

total = round(used)
code, cowork = round(total * 13 / 24), round(total * 10 / 24)
weekly = {"apps": [{"name": "Claude Code", "percent": code}, {"name": "Cowork", "percent": cowork},
                   {"name": "Chats", "percent": max(0, total - code - cowork)}],
          "models": [{"name": "Fable", "percent": 0}], "extraUsage": {"on": False}}
fetch = {"lastAttemptAt": iso(now - timedelta(minutes=1)) if state == "week-stale" else iso(taken)}
if state == "week-stale":
    fetch["lastError"] = "Claude Code sign-in expired (fixture)"
else:
    fetch["diagnostics"] = "Sign-in: keychain, saved Dec 19, 9:14 AM, expires Dec 19, 5:14 PM; usage endpoint HTTP 200; plan: weekly limit"
json.dump({"fetch": fetch, "reading": {"takenAt": iso(taken), "usedDollars": round(used, 2), "limitDollars": 100, "source": "oauth",
                                       "resetsAt": iso(resets), "plan": "weekly", "planName": "Max 20x", "weekly": weekly}},
          open(f"{home}/reading.json", "w"))

dates = [START.day + i for i in range(max(1, now.day - START.day + 1))]
part = 1 / len(dates)
names = [("claude-opus-4-5", 213.50), ("claude-sonnet-4-5", 100.08), ("claude-haiku-4-5", 20.02)]
rep = {"at": iso(now), "since": iso(START),
       "days": [{"date": f"2026-12-{d}", "dollars": 333.60 * part, "models": [{"name": n, "dollars": v * part} for n, v in names]} for d in dates],
       "models": [{"name": n, "dollars": v} for n, v in names],
       "projects": [{"name": "Project A", "dollars": 186.82}, {"name": "Project B", "dollars": 106.75}, {"name": "Project C", "dollars": 40.03}],
       "tokens": {f"2026-12-{d}": {"input": 0.4e6 * part, "output": 5.1e6 * part, "cacheRead": 478e6 * part, "cacheWrite": 16.5e6 * part} for d in dates}}
json.dump(rep, open(f"{home}/local-report.json", "w"))
print(iso(now))
