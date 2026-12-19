# Installing Eevn

## What Eevn does

Eevn lives in your Mac's menu bar and helps you spread your monthly Claude spending cap across your workdays. It reads how much of the cap you have used, works out a fair share for today, and shows whether you are ahead of or behind that pace. Days off (vacation, holidays) are left out, so their share moves to the days you work.

It also comes with:

- an `eevn` command for Terminal (`takti`, its earlier name, still works);
- a Claude Code plugin that shows a short pace line when a Claude Code session starts, adds a `/pace` command, and adds a skill that can read your days off from your calendar.

## What you need

- A Mac with Apple silicon (M1 or later) running macOS 14 or later.
- **Claude Code, signed in with your company's Claude Enterprise account.** Eevn reads your cap through Claude Code's sign-in on this Mac. Personal Claude plans have no monthly spending cap, so there is nothing for Eevn to pace.
- **If you only use Cowork (Claude in the desktop app) and not Claude Code:** install Claude Code and sign in once with the same Enterprise account. You don't have to use it day to day; Eevn only needs the sign-in. Cowork's own usage still counts toward the same cap.
- **On a company-managed Mac:** your IT team may block apps that don't come from them or from the App Store. If the steps below don't offer "Open Anyway", ask IT before going further.

## Install

1. Double-click **Eevn.zip**. You get a **Eevn** folder.
2. Drag **Eevn.app** from that folder into your **Applications** folder **before you open it**. If you open it where it was unzipped, macOS runs it from a temporary copy, and Open at login won't stick. (If you do open it from elsewhere, Eevn offers to move itself to Applications.)
3. Open Eevn from Applications. The first time, macOS stops it; follow the next section.

## Opening Eevn the first time

Eevn is not signed by an Apple-registered developer, so macOS can't check it and blocks the first open. You allow it once:

1. Open **Eevn** from Applications. macOS shows **"Eevn.app" Not Opened** with the text *Apple could not verify "Eevn.app" is free of malware that may harm your Mac or compromise your privacy.* Click **Done**, not Move to Trash.
   - If you clicked Move to Trash: open the Trash, right-click Eevn, choose **Put Back**, then continue with step 2.
2. Open **System Settings**, then **Privacy & Security**.
3. Scroll down to the **Security** section. You'll see a line saying Eevn was blocked. Click **Open Anyway**.
4. macOS asks for your Mac login password (or Touch ID). Enter it.
5. macOS asks once more whether to open Eevn. Click **Open Anyway**.

After this, Eevn opens normally. An Eevn icon (small vertical bars) appears in the menu bar. If you don't see it, read the next section.

## Don't see the icon?

Eevn has no Dock icon; it lives only in the menu bar. If it's running but you can't see it:

- **Menu bar managers** (Bartender, Ice, Thaw, Hidden Bar and similar) may put new items in their hidden section. Reveal that section and drag Eevn out of it.
- **MacBooks with a notch** hide icons that don't fit beside the notch. Quit a few other menu bar apps, or hold Command (⌘) and drag Eevn further right.
- **Open Eevn again** from Applications. It opens its Details window, or Settings with a note if the icon is hidden. Opening it again never starts a second copy.

**After each update** (a new Eevn.zip), macOS may ask you to do the Open Anyway steps again, and Eevn may ask again for Calendar access and for keychain access. Choose **Allow** or **Always Allow** each time.

## First-run setup

Click the Eevn icon in the menu bar to open its panel.

1. **Your cap.** Within a few seconds the panel shows your cap used and today's share. If it says Claude Code isn't signed in, open Claude Code, sign in with your Enterprise account, then click **Refresh**. If it says the account has no monthly spend cap, you are signed in with a personal account; sign in with the Enterprise one instead.
2. **Notifications.** Eevn asks to show notifications, for alerts like "you're ahead of pace". Click **Allow**. You can change this later in System Settings, Notifications, Eevn.
3. **Open at login.** Click **Details**, then **Settings**, and turn on **Open at login** so Eevn starts when you log in. If macOS asks, allow Eevn in System Settings, General, Login Items.
4. **Days off.** In Details, open **Days off**:
   - Click **Grant calendar access** if you want Eevn to find days off (events named OOO, PTO, vacation and similar) and public holidays in the Calendar app. Eevn only reads your calendars and never changes them.
   - Or add days by hand, or add a calendar by its secret iCal address with **Add calendar by URL**.
5. **Work hours.** In Settings, set when your workday starts and ends. Today's share is used up gradually over those hours.

## The `eevn` command and the Claude Code plugin

1. In Eevn, click **Details**, then **Settings**. Under General, next to **Command line and Claude Code**, click **Install**. This puts the `eevn` command in your home folder and gets the plugin ready.
2. In Claude Code, run these two commands (Eevn shows them too):

```
/plugin marketplace add ~/.local/share/takti
/plugin install takti@takti
```

The plugin is still called `takti` (Eevn's earlier name), so setups made before the rename keep working.

3. Start a new Claude Code session. You'll see a pace line at the top, and `/pace` works.

### Apply my days off

With the plugin installed, ask Claude Code something like **"apply my days off"** or **"sync my PTO to Eevn"**. Claude reads your calendar with whatever calendar tool your session has, shows you the days it found, and adds only the ones you confirm. It never puts calendar addresses in the chat.

## Uninstall

1. Click the Eevn icon, then **Quit**.
2. Drag **Eevn.app** from Applications to the Trash.
3. To remove the command and plugin, in Claude Code run `/plugin uninstall takti@takti`, then delete these from your home folder: `.local/bin/eevn`, `.local/bin/takti` and `.local/share/takti`. If Eevn linked the command into `/opt/homebrew/bin` or `/usr/local/bin`, delete `eevn` and `takti` there too.
4. To remove Eevn's saved settings and history, delete the folder **Takti** (Eevn's earlier name) in your home folder's `Library/Application Support`.
5. To remove saved calendar addresses, open the **Keychain Access** app, search for `com.pterisaur.takti`, and delete the items it finds.

## Privacy

What Eevn reads on your Mac:

- Claude Code's sign-in, to ask Anthropic for your cap. It reads it with the Mac's own `security` tool and never saves a copy.
- Claude Code's local session logs (in your home folder's `.claude` folder) and Cowork's local session logs, to estimate cost by day and by project. These stay on your Mac.
- Your calendars, only if you grant Calendar access, to find days off and holidays.
- If you have them installed, the local files of two other usage apps (TokenTracker and CodexBar), as a backup reading.

What Eevn sends over the internet:

- One request to Anthropic (`api.anthropic.com`) to read your cap usage, using your Claude Code sign-in. This is the same information Claude shows you in its own usage settings.
- Requests to the calendar addresses you add yourself with Add calendar by URL.

Nothing else is sent: no analytics, no tracking, and nothing goes to the person who shared Eevn with you. If CodexBar is installed and Eevn has no session logs to read, Eevn runs CodexBar's command line tool for a cost estimate; CodexBar then works under its own privacy terms.

Eevn saves its settings and history in your home folder's `Library/Application Support/Takti` (the folder kept Eevn's earlier name). Calendar addresses you add are kept in your login keychain, because they work like passwords.
