"""Seed an Eevn home with a plausible cycle for snapshots. Not used by the app.

Readings start Dec 8 (as if the app was installed then); Dec 1-5 come from a CodexBar
report when one is given, so the chart shows both measured and estimated bars.
"""
import json
import subprocess
import sys
from datetime import datetime, timedelta, timezone

home = sys.argv[1]
report = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] else None
now = datetime.now(timezone.utc).replace(microsecond=0)

def iso(d):
    return d.strftime("%Y-%m-%dT%H:%M:%SZ")

# Spend per Denver date from Dec 8 on (weekends small).
daily = {8: 52, 9: 71, 10: 44, 11: 96, 12: 12}
used = 290.0  # spend before Dec 8
hist = []
for day, dollars in daily.items():
    start = datetime(2026, 12, day, 7, 0, tzinfo=timezone.utc)  # midnight Denver
    hist.append({"t": iso(start - timedelta(minutes=1)), "used": round(used, 2), "limit": 1250, "source": "oauth"})
    for frac in (0.3, 0.6, 1.0):
        t = start + timedelta(hours=8 + 9 * frac)
        if t > now:
            break
        hist.append({"t": iso(t), "used": round(used + dollars * frac, 2), "limit": 1250, "source": "oauth"})
    used += dollars
last = hist[-1]
with open(f"{home}/history.jsonl", "w") as f:
    for h in hist:
        f.write(json.dumps(h) + "\n")
reading = {"fetch": {"lastAttemptAt": last["t"]},
           "reading": {"takenAt": last["t"], "usedDollars": last["used"], "limitDollars": 1250, "source": "oauth"}}
json.dump(reading, open(f"{home}/reading.json", "w"))
json.dump({"noWorkDaysFile": ""}, open(f"{home}/settings.json", "w"))

if report:
    d = json.load(open(report))[0]
    keep = {"daily": [x for x in d["daily"] if x["date"] <= "2026-12-07"]}
    days = [{"date": x["date"], "dollars": x["totalCost"],
             "models": [{"name": m["modelName"], "dollars": m["cost"]} for m in x.get("modelBreakdowns", [])]}
            for x in keep["daily"]]
    models = {}
    for x in d["daily"]:
        for m in x.get("modelBreakdowns", []):
            models[m["modelName"]] = models.get(m["modelName"], 0) + m["cost"]
    # Project names are replaced so a snapshot never shows real ones.
    projects = [{"name": f"Project {chr(65 + i)}", "dollars": p["totalCost"]}
                for i, p in enumerate(sorted(d["projects"], key=lambda p: -p["totalCost"]))]
    rep = {"at": iso(now), "days": days,
           "models": [{"name": k, "dollars": v} for k, v in sorted(models.items(), key=lambda kv: -kv[1])],
           "projects": projects}
    json.dump(rep, open(f"{home}/local-report.json", "w"))
print(home)
