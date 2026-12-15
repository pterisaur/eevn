#!/usr/bin/env python3
"""Cap probe: reads the Enterprise monthly spend cap in dollars from the OAuth usage endpoint.

Read-only. Uses the Claude Code sign-in in the login keychain (or ~/.claude/.credentials.json).
The token stays in memory and is never printed or written. Run it on a Mac signed in to
Claude Code, in a logged-in Terminal (keychain reads are blocked over ssh), then compare with claude.ai's usage page.

    python3 probe/cap_probe.py          prints a summary
    python3 probe/cap_probe.py --json   prints the summary as JSON
    python3 probe/cap_probe.py --raw    also prints every key in the response (values hidden except extra_usage)
"""
import json
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

SERVICE = "Claude Code-credentials"
URL = "https://api.anthropic.com/api/oauth/usage"


def load_credentials():
    raw = None
    try:
        out = subprocess.run(
            ["security", "find-generic-password", "-s", SERVICE, "-w"],
            capture_output=True, text=True, timeout=30,
        )
        if out.returncode == 0 and out.stdout.strip():
            raw = out.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        pass
    if raw is None:
        f = Path.home() / ".claude" / ".credentials.json"
        if f.exists():
            raw = f.read_text()
    if raw is None:
        raise SystemExit("FAIL: no Claude Code sign-in in the keychain or ~/.claude/.credentials.json "
                         "(over ssh the keychain is locked; run this in a logged-in Terminal).")
    try:
        oauth = json.loads(raw)["claudeAiOauth"]
        return oauth["accessToken"], oauth.get("expiresAt")
    except (ValueError, KeyError, TypeError):
        raise SystemExit("FAIL: the stored sign-in is not in the expected shape (claudeAiOauth.accessToken).")


def fetch(token):
    req = urllib.request.Request(URL, headers={
        "Authorization": "Bearer " + token,
        "Accept": "application/json",
        "anthropic-beta": "oauth-2025-04-20",
        "User-Agent": "claude-cli/2.1.0 (external, cli)",
    })
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        hints = {401: "sign-in refused or expired: open Claude Code once to refresh it",
                 429: "rate limited: wait a minute and retry"}
        raise SystemExit("FAIL: usage endpoint returned HTTP %d (%s)" % (e.code, hints.get(e.code, "unexpected")))
    except (urllib.error.URLError, ValueError) as e:
        raise SystemExit("FAIL: could not read the usage endpoint: %s" % e)


def summarize(data):
    extra = data.get("extra_usage")
    if not isinstance(extra, dict):
        return {"ok": False, "reason": "no extra_usage block: the account reports no monthly spend cap"}
    if extra.get("is_enabled") is False:
        return {"ok": False, "reason": "the monthly spend cap is turned off", "extra_usage": extra}
    used = extra.get("used_credits")
    limit = extra.get("monthly_limit")
    out = {"ok": used is not None, "extra_usage": extra}
    if used is not None:
        out["used_dollars"] = round(used / 100, 2)
    if limit:
        out["limit_dollars"] = round(limit / 100, 2)
        out["percent_used"] = round(100 * used / limit, 1) if used is not None else None
    else:
        out["reason"] = "spend present but no monthly_limit: the dollar limit would have to come from the cap setting"
    return out


def main():
    token, expires = load_credentials()
    if expires and expires / 1000 <= time.time():
        raise SystemExit("FAIL: the Claude Code sign-in has expired: open Claude Code once to refresh it.")
    data = fetch(token)
    res = summarize(data)
    res["response_keys"] = sorted(data.keys())
    if "--json" in sys.argv:
        print(json.dumps(res, indent=2))
        return
    print("Enterprise cap probe")
    if res["ok"] and "limit_dollars" in res:
        print("  Spend:  $%.2f of $%.2f (%.1f%% used)" % (res["used_dollars"], res["limit_dollars"], res["percent_used"]))
        print("  Compare with claude.ai > Settings > Usage; they should match within $1.")
    else:
        print("  Result: %s" % res.get("reason", "spend only"))
        if "used_dollars" in res:
            print("  Spend:  $%.2f" % res["used_dollars"])
    print("  extra_usage block: %s" % json.dumps(res.get("extra_usage")))
    print("  Response keys: %s" % ", ".join(res["response_keys"]))


if __name__ == "__main__":
    main()
