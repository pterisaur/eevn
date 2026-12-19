---
description: Show today's Claude budget pace, re-pace the plan, or change days off (Eevn)
argument-hint: "[status | refresh | repace | repace undo | autorepace on|off | days-off add|remove|list DATE | settings get|set | hours START END | log]"
allowed-tools: Bash(~/.local/bin/eevn:*), Bash($HOME/.local/bin/eevn:*)
---

Run the Eevn CLI for the request in: `$ARGUMENTS`

- Empty or `status`: run `~/.local/bin/eevn status` and report its lines as given.
- `refresh`: run `~/.local/bin/eevn refresh` and report the result.
- `repace`: run `~/.local/bin/eevn repace --source claude`, then `~/.local/bin/eevn status`.
- `repace undo`: run `~/.local/bin/eevn repace undo --source claude`, then `~/.local/bin/eevn status`.
- `autorepace on` or `autorepace off`: run `~/.local/bin/eevn autorepace on --source claude` (or `off`). When on, the plan re-paces itself at 5 PM and as soon as today goes over, and there is no manual re-pace.
- `days-off add DATE`, `days-off remove DATE`, `days-off list` (`dayoff` also works): run `~/.local/bin/eevn days-off ... --source claude`. Dates are YYYY-MM-DD or a range like 2026-12-21..2026-12-24; add `--label TEXT` to name the days. Convert a spoken date ("next Friday") to that form first and say which date you used.
- `settings get [KEY]` or `settings set KEY VALUE`: run `~/.local/bin/eevn settings ... --source claude` (`settings keys` lists them).
- `hours START END`: run `~/.local/bin/eevn hours START END --source claude`.
- `log`: run `~/.local/bin/eevn log`.

To find days off in the person's Google Calendar and apply them after they confirm, use the `apply-days-off` skill in this plugin ("apply my days off", "sync my PTO to Eevn").

Every change is logged in Eevn with the source `claude`. If the CLI is missing, say that Eevn is not installed on this Mac. Do not edit Eevn's files directly.
