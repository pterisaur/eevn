<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Eevn app icon">
</p>

<h1 align="center">Eevn</h1>

<p align="center">A Mac menu bar app that paces your Claude budget across the days you actually work.</p>

<p align="center">
  <img src="docs/images/popover-monthly-light.png" width="400" alt="Eevn's menu bar popover: $27 left today of $54, on pace, with a bar for each workday of the month">
</p>

Most usage trackers spread your Claude budget over every day of the month, so weekends, holidays and vacation all count as days you should have been spending. Eevn spreads it only over your workdays, leaving out weekends, holidays and the days off on your calendar. "On pace" then means you are on track for the days you'll actually be working, and a week off doesn't make you look far ahead.

## What it does

- **Paces an Enterprise monthly cap in dollars.** It shows today's share, what's left, and whether you are behind, on or ahead of pace.
- **Paces a weekly limit, such as Max, in percent.** It splits the week into daily shares and also shows any per-model limit your plan reports.
- **Takes days off from your calendars.** Add a calendar's address and holidays or vacation days come off the workday count, or mark days off yourself.
- **Lives in the menu bar and on the desktop.** A small pace mark in the menu bar, a popover with the month at a glance, and desktop widgets in three sizes.
- **Shows pace inside Claude Code.** The included plugin puts a pace line at the top of each session, and `/pace` gives the details.

## Screenshots

| Monthly cap | Weekly limit | Dark mode |
|---|---|---|
| <img src="docs/images/popover-monthly-light.png" width="260" alt="Popover for a monthly dollar cap"> | <img src="docs/images/popover-weekly-light.png" width="260" alt="Popover for a weekly limit: 55% of today left, 8% of the week, on pace"> | <img src="docs/images/popover-monthly-dark.png" width="260" alt="Popover in dark mode"> |

**This month.** Each workday's spend against its share, with cost estimated from Claude Code's logs on your Mac.

<img src="docs/images/this-month-light.png" alt="This month window: a bar chart of daily spend, the monthly cap, and logged cost by model and by project">

**Settings.** Work hours, your regular days off, and how Eevn re-paces what's left.

<img src="docs/images/settings-pacing-light.png" width="700" alt="Pacing settings: start and end of workday, week start, regular days off, auto re-pace">

**Widgets.** Small, medium and large, in light and dark.

<img src="docs/images/widgets.png" alt="Eevn's desktop widgets in three sizes, light and dark">

All screenshots use sample data.

## What you need

- A Mac with Apple silicon running macOS 14 or later.
- Claude Code installed and signed in on that Mac, with an account that has a monthly spending cap or a weekly limit. Eevn reads your usage through that sign-in. It only reads; it never changes anything on your account.

Eevn paces your own usage only. It doesn't track a team or an organization.

## Install

1. Download **Eevn.zip** from this repository's [Releases](../../releases) page and double-click it.
2. Drag **Eevn.app** into your **Applications** folder before you open it.
3. Open Eevn. It isn't signed by an Apple-registered developer, so macOS blocks the first open. Click **Done**, not Move to Trash.
4. Open **System Settings**, then **Privacy & Security**, and scroll down to **Security**. Next to the line about Eevn, click **Open Anyway**.
5. Enter your Mac password or use Touch ID, then click **Open Anyway** once more.

The Eevn icon appears in the menu bar. [docs/INSTALL.md](docs/INSTALL.md) has the full guide: first-run setup, what to do if you don't see the icon, and how to uninstall.

## The `eevn` command and the Claude Code plugin

1. In Eevn, open **Details**, then **Settings**. Under General, next to **Command line and Claude Code**, click **Install**. This adds the `eevn` command to `~/.local/bin` and gets the plugin ready.
2. In Claude Code, run these two commands, one at a time:

```
/plugin marketplace add ~/.local/share/eevn
```

```
/plugin install eevn@eevn
```

3. Start a new Claude Code session. The pace line shows at the top, and `/pace` works.

Some commands to start with:

| Command | What it does |
|---|---|
| `eevn status` | Today's share, what's left, and pace |
| `eevn days-off add 2027-07-05` | Marks a day off |
| `eevn repace` | Spreads what's left evenly over the remaining workdays |
| `eevn undo` | Undoes the last setting change |
| `eevn help` | Lists every command |

## Privacy

- Eevn runs only on your Mac. It has no server and no analytics.
- It reads your own Claude Code sign-in and asks Claude's usage endpoint for your numbers. It reads Claude Code's log files on your Mac to estimate cost. Nothing else is sent anywhere.
- Calendar addresses you add are kept in your Mac's keychain and are only used to download those calendars.

## Build from source

You need Xcode. This version was built and tested with Xcode 27.3. The app icon that follows the macOS icon style needs Xcode 26 or later; if it can't be compiled, the build falls back to a plain icon.

```bash
zsh scripts/test.sh
```

```bash
zsh scripts/bundle.sh
```

`scripts/bundle.sh` builds `build/Eevn.app` and the `build/eevn` command. Drag the app into Applications, then install the command from Settings as above.

The build is signed ad hoc, so macOS may ask again for calendar and keychain access after each rebuild. To avoid that, set `EEVN_SIGN_ID` to the name of a code signing certificate in your keychain. `zsh scripts/package-share.sh` makes the release zip, `dist/Eevn.zip`.

## Good to know

- **The usage endpoint is undocumented.** Eevn reads your usage from a Claude endpoint that Anthropic doesn't document. It can change without notice, and Eevn may stop showing numbers until it's updated.
- **Eevn is not affiliated with or endorsed by Anthropic.** Claude is a trademark of Anthropic.

## Credits and license

Parts of how Eevn reads usage are adapted from [CodexBar](https://github.com/steipete/CodexBar) by [steipete](https://github.com/steipete) (Peter Steinberger), under the MIT License. The bundled font is Bricolage Grotesque, under the SIL Open Font License 1.1. [NOTICE](NOTICE) has the details.

Eevn is released under the MIT License. See [LICENSE](LICENSE).
