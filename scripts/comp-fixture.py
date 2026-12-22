"""Seed an Eevn home that matches one Figma comp state. Not used by the app.

Usage: python3 scripts/comp-fixture.py HOME STATE
States: behind, onpace, farahead, mostly, stale, capused, auto, firstrun, newmonth, tall, nocap.
"tall": behind's past days with $100.57 carried over, so today's allowance is 2.85x the share.
Prints the TAKTI_NOW value to use with it.

The comps' month: December 2026, $1,250 cap, 23 workdays, today is workday 13 at 12:30 PM
Denver (Thu Dec 17 2026; the comps' "Mon Dec 14" label does not fall on workday 13 in 2026).
Past bar heights are the comps' heights in points; dollars = height / 19.2 x $54.35.
The first eight workdays are estimated from logs; cap readings start on workday 9.
"""
import json
import sys
from datetime import datetime, timedelta, timezone

home, state = sys.argv[1], sys.argv[2]
SHARE = 1250 / 23
WORKDAYS = [1, 2, 3, 4, 7, 8, 9, 10, 11, 14, 15, 16]  # Dec workdays before the 17th
HEIGHTS = {
    "onpace": [17.5, 24.8, 15.7, 19.3, 21.2, 12, 26.6, 17.5, 23, 13.9, 19.3, 21.2],
    "behind": [12.3, 21.6, 17.9, 27.1, 14.1, 10.4, 23.4, 16, 19.7, 17.9, 16, 17.9],
    "farahead": [20.1, 31.1, 23.7, 27.4, 21.9, 18.2, 36.2, 25.6, 29.3, 23.7, 27.4, 29.3],
    "mostly": [17.7, 20, 19.4, 18.6, 20.6, 18.9, 19.7, 25.7, 18.3, 19.5, 17.4, 19.9],
}
# (spend before today, spend today) per state.
TOTALS = {"onpace": (12 * SHARE, 27), "behind": (599, 10), "farahead": (900, 111), "mostly": (12 * SHARE, 27),
          "stale": (12 * SHARE, 27), "capused": (1179, 111), "auto": (599, 10),
          "tall": (12 * SHARE - 1.85 * SHARE, 20)}
NOW = {"stale": "2026-12-17T23:15:00Z", "newmonth": "2027-01-01T02:30:00Z", "firstrun": "2026-12-17T19:30:00Z", "nocap": "2026-12-17T19:30:00Z"}
now_s = NOW.get(state, "2026-12-17T19:30:00Z")
now = datetime.strptime(now_s, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)


def iso(d):
    return d.strftime("%Y-%m-%dT%H:%M:%SZ")


def midnight(day, month=12, year=2026):
    return datetime(year, month, day, 7, 0, tzinfo=timezone.utc)  # midnight Denver (MST)


settings = {"noWorkDaysFile": "", "holidayCalendarID": "none"}
if state == "auto":
    settings["autoRepace"] = True
json.dump(settings, open(f"{home}/settings.json", "w"))

if state == "nocap":
    json.dump({"fetch": {"lastAttemptAt": now_s, "lastError": "The account reported no monthly spend cap (no extra_usage block).",
                         "diagnostics": "Sign-in: keychain, expires Dec 18, 9:14 AM; usage endpoint HTTP 200"}},
              open(f"{home}/reading.json", "w"))
if state in ("firstrun", "nocap"):
    print(now_s)
    sys.exit(0)

heights = HEIGHTS.get(state, HEIGHTS["onpace"] if state in ("stale", "capused") else HEIGHTS["behind"])  # tall: behind
spends = [h / 19.2 * SHARE for h in heights]
hist = []
if state == "newmonth":
    hist.append({"t": "2026-12-31T23:58:00Z", "used": 1236.0, "limit": 1250, "source": "oauth"})
    hist.append({"t": "2027-01-01T02:28:00Z", "used": 0.0, "limit": 1250, "source": "oauth"})
    taken, used_now = hist[-1]["t"], 0.0
else:
    before, today = TOTALS[state]
    measured = list(zip(WORKDAYS, spends))[8:]
    used = before - sum(s for _, s in measured)
    for day in range(11, 17):
        s = dict(measured).get(day, 0.0)
        hist.append({"t": iso(midnight(day) - timedelta(minutes=1)), "used": round(used, 2), "limit": 1250, "source": "oauth"})
        hist.append({"t": iso(midnight(day) + timedelta(hours=10)), "used": round(used + s * 0.6, 2), "limit": 1250, "source": "oauth"})
        used += s
    hist.append({"t": iso(midnight(17) - timedelta(minutes=1)), "used": round(before, 2), "limit": 1250, "source": "oauth"})
    taken = "2026-12-17T20:12:00Z" if state == "stale" else iso(now - timedelta(minutes=2))
    hist.append({"t": taken, "used": round(before + today, 2), "limit": 1250, "source": "oauth"})
    used_now = before + today
with open(f"{home}/history.jsonl", "w") as f:
    for h in hist:
        f.write(json.dumps(h) + "\n")
fetch = {"lastAttemptAt": iso(now - timedelta(minutes=1)) if state == "stale" else taken}
if state == "stale":
    fetch["lastError"] = "Claude Code sign-in expired (fixture)"
else:
    fetch["diagnostics"] = "Sign-in: keychain, expires Dec 18, 9:14 AM; usage endpoint HTTP 200"
json.dump({"fetch": fetch, "reading": {"takenAt": taken, "usedDollars": round(used_now, 2), "limitDollars": 1250,
                                       "source": "oauth", "resetsAt": "2027-02-01T00:00:00Z" if state == "newmonth" else "2027-01-01T00:00:00Z"}},
          open(f"{home}/reading.json", "w"))

# Logged cost from "Claude Code's logs": every workday Nov 18 to Dec 17, made-up model split.
days, tokens = [], {}
d = datetime(2026, 11, 18)
log_today = TOTALS.get(state, (0, 27))[1]
while d <= datetime(2026, 12, 17):
    key = d.strftime("%Y-%m-%d")
    if d.weekday() < 5:
        if d.month == 12 and d.day in WORKDAYS:
            dollars = spends[WORKDAYS.index(d.day)]
        elif d.month == 12 and d.day == 17:
            dollars = float(log_today)
        else:
            dollars = 31.0 + (d.day % 5) * 3
        models = [{"name": "claude-opus-4-5", "dollars": dollars * 0.64}, {"name": "claude-sonnet-4-5", "dollars": dollars * 0.30},
                  {"name": "claude-haiku-4-5", "dollars": dollars * 0.06}]
        days.append({"date": key, "dollars": dollars, "models": models})
        tokens[key] = {"input": dollars * 9000, "output": dollars * 2100, "cacheRead": dollars * 61000, "cacheWrite": dollars * 4800}
    d += timedelta(days=1)
models = {}
for x in days:
    for m in x["models"]:
        models[m["name"]] = models.get(m["name"], 0) + m["dollars"]
rep = {"at": iso(now), "days": days, "models": [{"name": k, "dollars": v} for k, v in models.items()],
       "projects": [{"name": "Project A", "dollars": 412.0}, {"name": "Project B", "dollars": 236.0}, {"name": "Project C", "dollars": 88.0}],
       "tokens": tokens}
json.dump(rep, open(f"{home}/local-report.json", "w"))
print(now_s)
