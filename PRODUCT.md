# Product

<!-- impeccable:product-schema 1 -->

> Written 2026-12-12 without a live interview: this build runs unattended on the personal Mac, and the impeccable question tool does not reach the owner from here. Every fact below comes from the approved proposal PRD-202 ("Build workday-paced Claude usage tracker", Notion) and its answered open questions, unless marked *(inferred)*. Review and correct in place.

## Platform

ios

<!-- The real platform is macOS: a native SwiftUI menu bar app (MenuBarExtra), macOS 14+. "ios" is recorded only because it is the nearest Apple-native value this schema accepts; follow the macOS Human Interface Guidelines, not iPhone sizing. -->

## Users

One person first: someone on a Claude Enterprise or Team plan with a monthly dollar spend cap that resets at the start of each month. She uses Claude heavily all workday (Claude Code in the terminal and the Desktop Code tab, plus claude.ai chat) and wants to use as much of the budget as possible without running out before reset. She glances at the number many times a day between tasks, and Claude sessions read it too. After the first version works, the repo is shared publicly for other people on capped Claude plans *(audience beyond her is a goal, not yet confirmed users)*.

## Product Purpose

Answer one question at a glance, every workday: how many dollars can I spend today so the monthly budget runs out at reset and not before. Weekends, holidays and PTO are excluded, so the pace is honest on workdays and does not drift in her favor on days off. Going over shrinks every remaining workday evenly; underspending grows them. She is warned when she drifts.

Success: the menu bar number matches the real cap within $1 over a full workday, and she stops being surprised by the budget.

## Positioning

General usage trackers (CodexBar and similar) pace a cap by calendar time, which reads as "ahead of pace" on every workday and quietly in her favor on weekends. Takti paces by workdays only, with each workday filling between work hours, and always re-paces today's allowance from what is actually left. It is also readable and controllable by Claude itself (status JSON, a command line, a Claude Code plugin), so Claude can plan its own spend.

## Operating Context

- Lives in the macOS menu bar; the popover is opened briefly between tasks. A Details window holds the chart, cost breakdown, Settings and the change log.
- Data: the account's spend and limit from the same sign-in Claude Code uses (Mac keychain), read every 5 minutes; CodexBar's numbers as fallbacks. The cap covers every Claude surface; the per-model and per-project breakdown covers Claude Code on that Mac only and is labeled as an estimate.
- Days off come from her Google Calendar "No work" events (a no-work-days file), plus PTO she adds, an optional US holiday preset and .ics import.
- Claude sessions read the pace at session start and on each prompt, and can re-pace, add days off and change hours; every change is logged with who made it and can be undone.
- Work hours default to 8am to 5pm America/Denver.

## Capabilities and Constraints

- Read-only toward the account: never changes anything on the Enterprise account and never sends usage data anywhere.
- Must keep showing the last known numbers when a fetch fails, clearly marked stale, and never alert off stale data.
- Alerts: 80% and 100% of today's allowance, and drifting more than one workday ahead of plan; each at most once a day.
- Terminology: **allowance** (today's re-paced spendable amount), **left today**, **plan** (the workday plan line), **ahead/behind plan** in dollars and in workdays, **re-pace** (restart the plan line from today), **day off**, **cap**, **reset**.
- First release is unsigned (others right-click to open); no Apple Developer account.
- Out of scope: other providers, 5-hour and weekly windows, personal plans, widgets, sounds, confetti, share cards, Windows and Linux.
- Name: Takti, chosen by the owner on 2026-12-14. German for a slow match, the slow-burning fuse that carries a flame at a steady rate (said LOON-teh). It lives in one constant.

## Brand Commitments

- The About page tells the name's story: a slow match burns at a steady, known rate, the way the budget should.
- Keep "Claude" out of the product name (Anthropic's mark). Credit CodexBar (MIT) in the README.
- No gamification, no confetti, no celebratory tone. Plain, factual language; no jargon.

## Evidence on Hand

- A working native build (popover, chart, Settings, change log) in `Sources/TaktiApp/`, with seeded snapshots via `scripts/snapshot.sh`.
- Design comps and test fixtures use dummy numbers and never real project names.
- No users, testimonials or adoption figures exist; do not invent any.

## Product Principles

1. The headline is one number: dollars left today. Everything else supports it.
2. Honest over flattering: workdays only, stale data says it is stale, estimates say they are estimates.
3. Glanceable first, explorable second: the menu bar and popover answer in under two seconds; detail lives one click deeper.
4. Claude is a first-class reader and operator, with the same rules and the same log as the person.
5. Quiet by default: alerts are rare, specific and actionable.

## Accessibility & Inclusion

Status is never color alone: every pace color ships with text (left or over, ahead or behind) *(inferred from the dataviz rules the proposal names; no specific user need was stated)*. Native macOS accessibility (VoiceOver labels, contrast in light and dark, larger text) is a release requirement per the proposal's audit step.
