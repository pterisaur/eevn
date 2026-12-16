---
name: apply-days-off
description: Find days off (OOO, PTO, vacation, company holidays) in the person's Google Calendar and apply them to Takti, the Claude budget pacing app, after they confirm. Also changes Takti settings. Use when the person says "apply my days off", "sync my PTO to Takti", "add my vacation to Takti", "mark my OOO days in Takti", "update Takti's days off", or asks to change a Takti setting (work hours, alerts, keywords, public holidays calendar, auto re-pace).
allowed-tools: Bash(takti:*), Bash(~/.local/bin/takti:*), Bash($HOME/.local/bin/takti:*), Bash(command -v takti)
---

# Apply days off to Takti

Takti spreads the monthly Claude budget over workdays. Days off are not workdays, so the budget for them moves to the other days. This skill reads the person's calendar, shows what it found, and writes only what they confirm.

## 0. Find the command

Run `command -v takti`. If that prints nothing, use `~/.local/bin/takti` if it exists. Call the result `TAKTI` below.

If neither exists, stop and say: The takti command isn't installed on this Mac. Open Takti, choose Details, then Settings, and under General click Install next to "Command line and Claude Code". If Takti itself isn't installed, ask whoever shared it for Takti.zip. Do nothing else.

## 1. Pick the calendars

Use whatever calendar tool this session has (a Google Calendar connector or another calendar tool). Never assume a particular connector, account, calendar name or calendar id.

- If no calendar tool is available, say so and offer the other routes: Takti already reads macOS Calendar under Days off, and it can read a Google calendar by its secret iCal address (step 5).
- List the person's calendars. If it isn't clear which to read (more than one plausible work or personal calendar, or a separate company holidays calendar), ask which ones, with the calendar names as choices. Don't guess.

## 2. Find the days

Read this month and next month. Check Takti's work-hours time zone with `TAKTI settings get time-zone`; every install starts on America/Denver, so if the calendar tool reports a different zone for the person, ask whether to change it (`TAKTI settings set time-zone ZONE --source claude`) before going on.

- Keep all-day events and events that cover a whole day or more.
- Keep events whose title contains one of Takti's day-off words, matched as whole words in any case. Get the words with `TAKTI settings get day-off-keywords`. The defaults are OOO, PTO, No work, Out of office, Vacation, Holiday.
- Also keep events that say the person works only part of the day: the title says "half day", "half-day" or "half PTO", or a timed out-of-office event starts at or after the middle of work hours and runs to the end of the day. Mark these as half-day candidates. Get work hours with `TAKTI settings get work-start` and `TAKTI settings get work-end`; a half day ends at the midpoint (12:30 PM for 8 AM to 5 PM).
- From a calendar the person named as a company holidays calendar, keep every all-day event.
- Skip declined events, canceled events, and events on someone else's calendar that only show free or busy.
- Weekends never count, so leave Saturdays and Sundays out.

## 3. Compare with what Takti has

Run `TAKTI days-off list --json --from FIRST_OF_THIS_MONTH --to LAST_OF_NEXT_MONTH`. Drop any date Takti already has off, whatever the source. A row with `"half": true` is already a half day: drop a half-day candidate on that date, but keep a full day off there (it replaces the half day).

## 4. Show, confirm, write

Show the new dates as a short table: date, weekday, label (the event title), the calendar it came from, and whether it is a full day or a half day. Put back-to-back dates with the same label on one row as a range. For each half-day candidate, offer it as a half day (off after the midpoint of work hours, counted as half a workday) and let the person choose half day, full day off, or skip. Then ask the person to confirm all of it, some of it, or none.

Only after a clear yes, write each confirmed row:

```
TAKTI days-off add 2026-12-21..2026-12-24 --label "Winter break" --source claude
```

- For a confirmed half day: `TAKTI days-off add 2026-12-24 --half --label "Leaving early" --source claude`.
- Use `--dry-run` first if the person wants to see exactly what would change.
- For a public holiday the person will work anyway: `TAKTI days-off add DATE --worked --source claude`.
- To undo a day: `TAKTI days-off remove DATE --source claude`. To undo the last change of any kind: `TAKTI undo --source claude`.

Finish by running `TAKTI status` and reporting its first line, so the person sees the new daily budget.

## 5. Settings

`TAKTI settings get` lists every setting; `TAKTI settings keys` lists what each one accepts. Change one with:

```
TAKTI settings set KEY VALUE --source claude
```

Keys: work-start, work-end, time-zone, auto-repace, first-alert, second-alert, ahead-alert, ahead-by, low-allowance-alert, cap-fallback, open-at-login, days-off-calendars, day-off-keywords, public-holidays, no-work-days-file.

- Say what you will change before changing it, and report the line the command prints.
- Calendar names in `days-off-calendars` and `public-holidays` are the ones Takti lists; if the command says Takti hasn't listed the calendars yet, tell the person to open Takti and grant calendar access under Days off.
- Calendars by URL: `TAKTI feeds list` shows them with their last sync and last error, `TAKTI feeds sync` reads them now, `TAKTI feeds remove NAME` removes one. To add one, the person uses Takti itself: Details, Days off, Add calendar by URL, and pastes the secret iCal address there (the command line can't add one, since only the app keeps those addresses in the keychain). Never ask them to paste that address into the chat, and never put it in a command line.

## Rules

- Every write uses `--source claude`, so Takti's change log shows it came from Claude.
- Never write a day off the person did not confirm.
- Never edit Takti's files directly; always go through `TAKTI`.
