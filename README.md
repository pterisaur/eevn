# Takti

Takti is a macOS menu bar app that paces a Claude plan's monthly spend cap by workdays. It shows how much of today's share is left, whether the month is behind, on or ahead of pace, and a small chart of each day's spend. Weekends, holidays and days off don't count as workdays, so the pace isn't thrown off by days you don't work.

It also comes with a `takti` command line tool and a Claude Code plugin. The plugin adds a short pace line at the start of each session and on each prompt, plus a `/pace` command.

Takti is an unofficial project. It is not made by, affiliated with or endorsed by Anthropic.

## Beta for testers (0.2.5-beta)

This is a beta. Expect rough edges, and please report what you find.

**What it is.** Takti sits in the menu bar and shows how much of today's share of your own monthly Claude spend cap is left, and whether the month is behind, on or ahead of pace. It counts only workdays, so weekends, holidays and your days off don't throw the pace off.

**What you need**

- A Mac with Apple silicon running macOS 14 (Sonoma) or later.
- Claude Code installed and signed in on that Mac, with a Claude Enterprise account that has a monthly spend cap on your own usage. Without a cap, Takti has nothing to pace and shows "–".

**Install**

1. Double-click **Takti.zip**, then drag **Takti.app** into **Applications** before opening it.
2. Open Takti from Applications. macOS blocks the first open because the app isn't signed by an Apple-registered developer. Click **Done** (not Move to Trash).
3. Open **System Settings › Privacy & Security**, scroll to **Security**, click **Open Anyway**, enter your Mac password, then click **Open Anyway** again.
4. The Takti icon appears in the menu bar. Full steps, including what to do if you don't see the icon: [docs/INSTALL.md](docs/INSTALL.md).

**Report issues** to the person who sent you the beta, with what you expected, what happened, and a screenshot if you can. If you have access to this repository, you can open a GitHub issue instead.

**Heads-up.** Takti reads your usage from an undocumented Claude endpoint, the same one Claude Code uses for its own usage display. Anthropic can change it at any time without notice, and Takti may stop showing numbers until it's updated.

## What it needs

- macOS 14 or later, on Apple silicon.
- Claude Code installed and signed in on the same Mac, with an account on a Claude Enterprise or Team plan that has a monthly dollar spend cap. Takti reads the cap and the spend from that sign-in. It only reads; it never changes anything on the account.
- To build: Xcode or the Swift toolchain (Swift 5.10 or later).

## Build

```bash
swift test
scripts/bundle.sh
```

`scripts/bundle.sh` builds `build/Takti.app` and the `build/takti` command line tool. It signs them with a local certificate named "Hiljaa Local Signing" when that certificate is in your keychain, and signs them ad hoc otherwise. To use it, copy `Takti.app` to Applications and `takti` to a folder on your PATH.

Keep `takti` outside the app bundle: on a case-insensitive disk, `Takti.app/Contents/MacOS/takti` is the app itself.

Alerts come from the app, so allow Takti in System Settings › Notifications. `takti alerts test` shows each alert as a test notification and says whether notifications are allowed and why any real alert would be skipped right now.

For an app icon, put a 1024 x 1024 PNG at `Icon/appicon-1024.png`, or point `TAKTI_ICON` at one, before running `scripts/bundle.sh`.

## Where its data lives

Settings, history and the change log are in `~/Library/Application Support/Takti`. Addresses of calendars added by URL are kept only in the login keychain. Set `TAKTI_HOME` to a temporary folder to run against test data instead.

## License

MIT; see [LICENSE](LICENSE). Third-party notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
