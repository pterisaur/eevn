import AppKit
import EventKit
import TaktiCore
import PaceCore
import ServiceManagement
import SwiftUI
import UserNotifications

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var status: Status
    @Published private(set) var refreshing = false
    /// Set when the menu bar icon can't be seen; Settings shows it at the top.
    @Published var hiddenIconNote: String?
    @Published private(set) var menuImage: NSImage = NSImage()
    @Published private(set) var menuAccessibility = ""
    @Published var openAtLogin: Bool = SMAppService.mainApp.status == .enabled
    /// What macOS last said about the login item; the popover points to System Settings
    /// while it waits for approval.
    @Published private(set) var loginItem: LoginItemState?
    @Published private(set) var series: [DayPoint] = []
    @Published private(set) var chart: ChartModel?
    @Published private(set) var report: LocalReport?
    @Published private(set) var loggedCost: LoggedCost?
    @Published private(set) var settings = TaktiCore.Settings()
    @Published private(set) var changes: [ChangeEntry] = []
    @Published private(set) var calendars: [CalendarChoice] = []
    @Published private(set) var calendarAccess = false
    @Published var lastActionError: String?

    struct CalendarChoice: Identifiable, Hashable {
        let id: String
        let title: String
        let isHolidays: Bool
        /// The account it comes from ("Exchange • work account", "iCloud").
        var account: String = ""
        var isBirthdays: Bool = false
        /// The calendar's own color, for its days-off bars.
        var color: NSColor? = nil
    }

    enum CalendarAccess { case unknown, granted, denied }
    @Published private(set) var calendarAuth: CalendarAccess = .unknown
    @Published private(set) var feeds: [CalendarFeed] = []
    @Published private(set) var lastCalendarSync: Date?
    @Published private(set) var syncingCalendars = false
    /// Smoke runs and tests never touch the keychain: addresses stay in memory there.
    lazy var feedStore = FeedStore(paths: engine.paths, secrets: smoke ? MemoryFeedSecrets() as FeedSecretStore : ToolFeedSecrets())

    let engine = Engine()
    private let fetcher = UsageFetcher()
    private let store = EKEventStore()
    private var fetchTimer: Timer?
    private var tickTimer: Timer?
    private var scanTimer: Timer?
    private var lastLocalScan: Date = .distantPast
    private var observers: [NSObjectProtocol] = []

    static let fetchInterval: TimeInterval = 5 * 60

    /// TAKTI_SMOKE=1: a test launch that reads only the files under TAKTI_HOME,
    /// with no keychain read, no network, no calendar access and no notification prompt.
    let smoke = Env.all["TAKTI_SMOKE"] == "1"

    init() {
        DisplayFont.register()
        status = engine.status(write: false)
        recompute()
        clearOldIconPick()
        loadFixtureCalendars()
        // Test aid: a fixed notification permission for snapshots (smoke runs never ask macOS).
        if smoke, let n = Env.all["TAKTI_NOTIFICATIONS"] { notificationState = NotificationState(state: n, error: nil) }
        if !smoke {
            carryOverFromHiljaa()
            applyOpenAtLogin()
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            Task { await loadCalendars() }
            Task { await moveKeychainItemsOnce(); await syncFeedsForKeywords() }
        }

        let dnc = DistributedNotificationCenter.default()
        observers.append(dnc.addObserver(forName: Signals.refresh, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        })
        observers.append(dnc.addObserver(forName: Signals.settingsChanged, object: nil, queue: .main) { [weak self] _ in
            // A change from the command line: re-read everything it may have touched.
            Task { @MainActor in
                guard let self else { return }
                self.recompute()
                self.applyOpenAtLogin()
                self.removeOrphanFeedItems()
                await self.loadCalendars()
                await self.syncFeedsForKeywords()
            }
        })
        observers.append(dnc.addObserver(forName: Signals.feedSync, object: nil, queue: .main) { [weak self] n in
            let only = n.object as? String
            Task { @MainActor in
                guard let self else { return }
                self.removeOrphanFeedItems()
                await self.syncFeeds(force: true, only: only)
            }
        })
        observers.append(dnc.addObserver(forName: AlertTest.request, object: nil, queue: .main) { [weak self] n in
            let names = n.object as? String
            Task { @MainActor in await self?.postTestAlerts(names) }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.renderMenu() }
        })

        fetchTimer = Timer.scheduledTimer(withTimeInterval: Self.fetchInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.recompute() }
        }
        if !smoke {
            // The local log scan runs at launch and on its own 30-minute timer, without waiting
            // for an account reading.
            Task { await scanLocalIfNeeded(force: true) }
            scanTimer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
                Task { @MainActor in await self?.scanLocalIfNeeded(force: true) }
            }
        }
        if smoke {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                let visible = NSApp.windows.filter(\.isVisible)
                FileHandle.standardError.write(Data("visible windows: \(visible.count) \(visible.map { $0.className + ":" + $0.title })\n".utf8))
            }
        }
        if smoke, GlyphSheet.runIfRequested() {
            // Draws the menu bar mark sheet and quits.
        } else if smoke, UICheck.runIfRequested(self) {
            // The UI check drives the app and quits.
        } else if smoke, LagCheck.runIfRequested(self) {
            // The palette lag check drives the app and quits.
        } else if smoke, Env.all["TAKTI_SNAPSHOT"] != nil {
            Snapshot.runIfRequested(self)
        } else if smoke, let p = Env.all["TAKTI_POPLOG"] {
            PopLog.start(p)
        } else {
            Task { await refresh() }
        }
    }

    func refresh() async {
        guard !refreshing else { return }
        if smoke {
            recompute()
            return
        }
        refreshing = true
        defer { refreshing = false }
        // When the account gives spend but no limit, the last known cap is used, else the setting.
        let cap = status.reading?.limitDollars ?? engine.settingsStore.load().capFallbackDollars
        let result = await fetcher.fetch(capFallbackDollars: cap)
        engine.record(result, diagnostics: await fetcher.diagnostics)
        recompute()
        // A new week, or a plan Eevn just learned about, needs its own scan now.
        let rescan = engine.localScanWindow().weekly && engine.currentReport() == nil && Date().timeIntervalSince(lastLocalScan) > 300
        Task { await scanLocalIfNeeded(force: rescan) }
        Task { await loadCalendars() }
        Task { await syncFeeds() }
    }

    private var scanning = false

    /// The local Claude Code scan (logged cost, chart backfill): Eevn's own transcript scan,
    /// at most every 30 minutes.
    func scanLocalIfNeeded(force: Bool = false) async {
        guard !scanning, force || Date().timeIntervalSince(lastLocalScan) > 1800 else { return }
        scanning = true
        defer { scanning = false }
        lastLocalScan = Date()
        let window = engine.localScanWindow()
        if let rep = await Task.detached(operation: { LocalReport.run(timeZone: window.timeZone, cycleStart: window.cycleStart, weekly: window.weekly) }).value {
            engine.saveLocalReport(rep)
            recompute()
        }
    }

    /// The app icon is no longer a setting: it always follows the palette. An icon pick saved by
    /// an earlier build is cleared once, and `AppIcon.apply` (run by `recompute`) has already
    /// put back the bundle's icon or the palette's.
    func clearOldIconPick() {
        guard settings.appIcon != nil else { return }
        change("app icon pick cleared; the icon follows the palette") { $0.appIcon = nil }
    }

    func recompute() {
        let now = Clock.now()
        let st = engine.status(now: now)
        status = st
        settings = engine.settingsStore.load()
        changes = engine.settingsStore.changes()
        feeds = engine.feeds()
        series = engine.series(now: now)
        report = engine.currentReport(now: now)
        chart = st.plan.map { ChartModel.build(plan: $0, series: series) }
            ?? st.display.firstRunDays.map { ChartModel.placeholder(days: $0, today: st.display.firstRunToday) }
        if let r = st.reading {
            let cal = engine.calendar(now: now)
            loggedCost = LoggedCost.build(report: report, today: cal.clock(now).date,
                                          cycleStart: cal.cycleFirstDate(resetsAt: r.resetsAt), capUsed: r.plan == .weekly ? nil : r.usedDollars)
        } else {
            loggedCost = nil
        }
        renderMenu()
        guard !smoke else { return }
        WidgetSync.update(self)
        checkAlerts(st)
    }

    func renderMenu() {
        let dark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        Theme.palette = settings.scheme
        menuImage = MenuBarImage.render(status, settings: settings, dark: dark)
        AppIcon.apply(settings, dark: dark)
        menuAccessibility = MenuBarImage.accessibility(status)
    }

    func repace() {
        do {
            try engine.repace(source: "app")
            lastActionError = nil
        } catch {
            lastActionError = String(describing: error)
        }
        recompute()
    }

    func undoRepace() {
        do {
            try engine.undoRepace(source: "app")
            lastActionError = nil
        } catch {
            lastActionError = String(describing: error)
        }
        recompute()
    }

    /// Every settings change from the app goes through the logged store.
    func change(_ desc: String, _ body: (inout TaktiCore.Settings) -> Void) {
        do {
            try engine.settingsStore.mutate(source: "app", change: desc) { body(&$0) }
            lastActionError = nil
        } catch {
            lastActionError = String(describing: error)
        }
        recompute()
    }

    /// Turning auto re-pace on re-paces once, at once (Engine.setAutoRepace).
    func setAutoRepace(_ on: Bool) {
        do {
            try engine.setAutoRepace(on, source: "app")
            lastActionError = nil
        } catch {
            lastActionError = String(describing: error)
        }
        recompute()
    }

    func undo() {
        do {
            try engine.settingsStore.undo(source: "app")
            lastActionError = nil
        } catch {
            lastActionError = String(describing: error)
        }
        recompute()
        applyOpenAtLogin()
        Task {
            await loadCalendars()
            await syncFeedsForKeywords()
        }
    }

    /// The day-off words the feeds were last read with. A change (from the app, the
    /// command line or an undo) re-reads every feed, since matches depend on the words.
    private var feedKeywords: [String]?

    func syncFeedsForKeywords() async {
        let words = settings.dayOffKeywords
        let changed = feedKeywords != nil && feedKeywords != words
        feedKeywords = words
        await syncFeeds(force: changed)
    }

    var undoable: ChangeEntry? { engine.settingsStore.undoable() }

    func importICS(_ url: URL, match: String?) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            lastActionError = "Could not read \(url.lastPathComponent)."
            return
        }
        let days = url.pathExtension == "json" ? DaysOff.importFile(url) : ICSImport.days(from: text, matching: match)
        guard !days.isEmpty else {
            lastActionError = "No all-day events found in \(url.lastPathComponent)."
            return
        }
        change("imported \(days.count) days off from \(url.lastPathComponent)") { s in days.forEach { s.daysOff.add($0) } }
    }

    // MARK: Calendars (EventKit) and calendars by URL

    /// Reads the Mac's calendars: the chosen holidays calendar's all-day events into
    /// holidays.json, and keyword events in the calendars read for days off into
    /// calendar-days.json (last month through three months ahead). Read only.
    func loadCalendars(ask: Bool = false) async {
        guard !smoke else { return }
        let status = EKEventStore.authorizationStatus(for: .event)
        var granted = status == .fullAccess
        if !granted, status == .notDetermined, ask {
            granted = (try? await store.requestFullAccessToEvents()) ?? false
        }
        calendarAccess = granted
        calendarAuth = granted ? .granted : (status == .notDetermined && !ask ? .unknown : .denied)
        guard granted else { calendars = calendarAuth == .denied ? savedCalendars() : []; return }
        let all = store.calendars(for: .event)
        calendars = all.map {
            CalendarChoice(id: $0.calendarIdentifier, title: $0.title, isHolidays: Self.isHolidays($0),
                           account: Self.accountName($0), isBirthdays: $0.type == .birthday, color: $0.color)
        }
        .sorted { ($0.isHolidays ? 0 : 1, $0.title) < ($1.isHolidays ? 0 : 1, $1.title) }
        saveCalendarList()
        let choice = settings.holidayCalendarID
        let cal: EKCalendar? = choice == "none" || (choice?.hasPrefix("feed:") ?? false) ? nil
            : (choice.flatMap { id in all.first { $0.calendarIdentifier == id } } ?? all.first(where: Self.isHolidays))
        let now = Date()
        let start = Calendar.current.date(byAdding: .month, value: -1, to: now)!
        let end = Calendar.current.date(byAdding: .month, value: 3, to: now)!
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone.current
        func each(_ e: EKEvent, _ body: (String) -> Void) {
            var d = e.startDate!
            while d < e.endDate {
                body(f.string(from: d))
                d = Calendar.current.date(byAdding: .day, value: 1, to: d)!
            }
        }
        var days: [String: String] = [:]
        if let cal {
            for e in store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: [cal])) where e.isAllDay {
                each(e) { days[$0] = e.title ?? "Holiday" }
            }
        }
        let cache = HolidayCache(calendarID: cal?.calendarIdentifier, calendarTitle: cal?.title, days: days, at: now)
        if cache.days != engine.holidayCache()?.days || cache.calendarID != engine.holidayCache()?.calendarID {
            engine.saveHolidayCache(cache)
        }

        // Days off: all-day or multi-day events titled with a keyword.
        let readIDs = Set(daysOffCalendarIDs)
        let read = all.filter { readIDs.contains($0.calendarIdentifier) }
        var off: [String: [String]] = [:]
        if !read.isEmpty {
            for e in store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: read)) {
                let multiDay = e.endDate.timeIntervalSince(e.startDate) >= 20 * 3600
                guard e.isAllDay || multiDay, Keywords.matches(e.title ?? "", settings.dayOffKeywords) else { continue }
                let label = "\(e.title ?? "Day off") (\(e.calendar.title))"
                each(e) { if !(off[$0]?.contains(label) ?? false) { off[$0, default: []].append(label) } }
            }
        }
        let offCache = CalendarDaysCache(days: off, at: now)
        if offCache.days != engine.calendarDaysCache()?.days { engine.saveCalendarDaysCache(offCache) }
        lastCalendarSync = now
        recompute()
    }

    /// The calendars read for days off: the saved choice, else every calendar except
    /// holidays and birthdays.
    var daysOffCalendarIDs: [String] {
        settings.daysOffCalendarIDs ?? calendars.filter { !$0.isHolidays && !$0.isBirthdays }.map(\.id)
    }

    func setReadsDaysOff(_ id: String, _ on: Bool) {
        var ids = daysOffCalendarIDs
        ids.removeAll { $0 == id }
        if on { ids.append(id) }
        let title = calendars.first { $0.id == id }?.title ?? "calendar"
        change(on ? "reads days off from \(title)" : "stopped reading days off from \(title)") { $0.daysOffCalendarIDs = ids }
        Task { await loadCalendars() }
    }

    func grantCalendarAccess() {
        Task { await loadCalendars(ask: true) }
    }

    func syncNow() {
        Task {
            syncingCalendars = true
            await loadCalendars()
            await syncFeeds(force: true)
            syncingCalendars = false
        }
    }

    static func accountName(_ c: EKCalendar) -> String {
        guard let src = c.source else { return "" }
        switch src.sourceType {
        case .local: return "On this Mac"
        case .exchange: return "Exchange \u{2022} \(src.title)"
        case .calDAV: return src.title == "iCloud" ? "iCloud" : "\(src.title)"
        case .subscribed: return "Subscribed"
        case .birthdays: return "Contacts"
        default: return src.title
        }
    }

    /// The Mac's built-in Holidays calendar (a subscribed calendar named for holidays).
    static func isHolidays(_ c: EKCalendar) -> Bool {
        c.type == .subscription && c.title.localizedCaseInsensitiveContains("holiday")
    }

    var holidayCalendarTitle: String? {
        if let id = settings.holidayCalendarID, id.hasPrefix("feed:") {
            return feeds.first { "feed:\($0.id)" == id }?.name
        }
        return engine.holidayCache()?.calendarTitle
    }
    var holidayNames: [String: String] { engine.holidayDays(settings: settings) }
    var calendarDaysOff: [String: [String]] { engine.calendarDaysOff() }

    func setHolidayCalendar(_ id: String?) {
        let name = id == "none" ? "None" : (id?.hasPrefix("feed:") ?? false)
            ? (feeds.first { "feed:\($0.id)" == id }?.name ?? "calendar by URL")
            : (calendars.first { $0.id == id }?.title ?? "default")
        change("public holidays calendar set to \(name)") { $0.holidayCalendarID = id }
        Task { await loadCalendars() }
    }

    /// Adds a calendar by its iCal address. The address goes to the keychain only.
    @discardableResult
    func addFeed(name: String, address: String, role: CalendarFeed.Role) -> String? {
        do {
            let f = try feedStore.add(name: name, address: address, role: role)
            change("calendar added by URL: \(f.name) (\(role == .holidays ? "public holidays" : "days off"))") {
                if role == .holidays { $0.holidayCalendarID = "feed:\(f.id)" }
            }
            Task { await syncFeeds(only: f.id) }
            return nil
        } catch {
            return Redact.addresses(String(describing: error))
        }
    }

    func removeFeed(_ id: String) {
        let name = feeds.first { $0.id == id }?.name ?? "calendar"
        feedStore.remove(id)
        change("calendar by URL removed: \(name)") {
            if $0.holidayCalendarID == "feed:\(id)" { $0.holidayCalendarID = nil }
        }
        Task { await loadCalendars() }
    }

    func setFeedEnabled(_ id: String, _ on: Bool) {
        feedStore.update(id) { $0.enabled = on }
        let name = feeds.first { $0.id == id }?.name ?? "calendar"
        change(on ? "reads days off from \(name)" : "stopped reading days off from \(name)") { _ in }
    }

    /// Deletes Eevn's keychain items for calendars no longer in the list (a calendar removed
    /// from the command line, which never touches the keychain). Eevn made these items, so
    /// deleting them asks nothing.
    func removeOrphanFeedItems() {
        // Only with a list that was read: a missing or unreadable feeds.json must not look
        // like "no calendars" and delete every address.
        guard !smoke, let feeds = JSON.read([CalendarFeed].self, from: engine.paths.feeds) else { return }
        let keep = Set(feeds.map(\.id))
        let store = ToolFeedSecrets()
        for id in store.ids() where !keep.contains(id) { store.remove(id) }
    }

    /// Once: moves calendar addresses from the items earlier builds saved (labeled "Takti
    /// calendar address") to items saved through macOS's keychain tool, which later updates
    /// read without asking. macOS may ask once per address. On Deny that calendar asks for its
    /// address again, and Eevn never asks again (keychain-moved.json is written first). Only
    /// with a calendar list that was read, so a missing feeds.json never deletes an address.
    func moveKeychainItemsOnce() async {
        guard !smoke, let feeds = JSON.read([CalendarFeed].self, from: engine.paths.feeds) else { return }
        let paths = engine.paths
        let ids = feeds.map(\.id)
        _ = await Task.detached(priority: .userInitiated) {
            KeychainMove.run(paths: paths, feedIDs: ids, from: LegacyFeedItems(), to: ToolFeedSecrets())
        }.value
    }

    /// Fetches each calendar by URL every 6 hours (or now, when forced). Never in smoke runs.
    func syncFeeds(force: Bool = false, only: String? = nil) async {
        guard !smoke else { return }
        let keywords = settings.dayOffKeywords
        for f in engine.feeds() where (only == nil || f.id == only) && (force || only != nil || f.due(now: Date())) {
            await FeedSync.sync(f, store: feedStore, keywords: keywords)
        }
        lastCalendarSync = Date()
        recompute()
    }

    func setKeywords(_ words: [String], _ desc: String) {
        change(desc) { $0.dayOffKeywords = words }
        Task {
            await loadCalendars()
            await syncFeedsForKeywords()
        }
    }

    /// Smoke runs with TAKTI_FIXTURE_CALENDARS=1 show demo calendars so the Days off
    /// pane can be rendered without calendar access.
    func loadFixtureCalendars(_ mode: String? = Env.all["TAKTI_FIXTURE_CALENDARS"]) {
        guard smoke else { return }
        calendars = []
        switch mode {
        case "1":
            calendarAccess = true
            calendarAuth = .granted
            calendars = [
                CalendarChoice(id: "fx-holidays", title: "Holidays", isHolidays: true, account: "Mac\u{2019}s built-in"),
                CalendarChoice(id: "fx-work", title: "Work", isHolidays: false, account: "Exchange \u{2022} work account"),
                CalendarChoice(id: "fx-personal", title: "Personal", isHolidays: false, account: "iCloud"),
                CalendarChoice(id: "fx-family", title: "Family", isHolidays: false, account: "Google \u{2022} personal account"),
                CalendarChoice(id: "fx-birthdays", title: "Birthdays", isHolidays: false, account: "iCloud", isBirthdays: true),
            ]
            lastCalendarSync = Clock.now().addingTimeInterval(-120)
            saveCalendarList()
        case "denied":
            calendarAccess = false
            calendarAuth = .denied
            calendars = savedCalendars()
            lastCalendarSync = Clock.now().addingTimeInterval(-3 * 3600)
        default:
            calendarAuth = .unknown
        }
    }

    // MARK: Alerts

    private func checkAlerts(_ st: Status) {
        guard let p = st.plan else { return }
        if p.autoRepace {
            // Auto mode: when today goes over (that is also when it re-paces), and when the
            // daily allowance drops below half the original plan.
            if p.mode == .autoWentOver, engine.pendingAlerts(st, thresholds: [1.0]).contains(1.0) { notifyOver(st) }
            if settings.lowAllowanceAlert, p.share < p.originalShare / 2 { notifyLow(st) }
            return
        }
        // Every share crossed and not yet shown is recorded once the top one is accepted.
        let due = engine.pendingAlerts(st, thresholds: settings.alertThresholds)
        if let top = due.max() { notify(top, st, record: due) }
        if engine.driftPending(st, workdays: settings.driftAlertWorkdays) { notifyDrift(st) }
    }

    /// Posts a notification. Only when permission allows alerts and macOS accepted it are
    /// `record` (the alerts.json keys) marked as shown today, so a dropped alert is tried again.
    private func post(_ id: String, _ a: AlertText, record: [Double] = [], date: String? = nil, done: (@MainActor () -> Void)? = nil) {
        // Not posted (and not recorded, so it is tried again) until permission is known to allow it.
        guard notificationState?.allowsAlerts == true else {
            Self.log("notification \(id) held: alerts not allowed (\(notificationState?.state ?? "permission not checked yet"))")
            return
        }
        let c = UNMutableNotificationContent()
        c.title = a.title
        c.body = a.body
        let req = UNNotificationRequest(identifier: "\(Brand.bundleID).\(id)", content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req) { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    Self.log("notification \(id) not accepted: \(Self.describe(error))")
                    return
                }
                guard self.notificationState?.allowsAlerts == true else {
                    Self.log("notification \(id) accepted but alerts are not allowed (\(self.notificationState?.state ?? "unknown"))")
                    return
                }
                if let date { self.engine.recordFired(record, date: date) }
                done?()
            }
        }
    }

    // MARK: Notification permission

    @Published private(set) var notificationState: NotificationState?

    static func log(_ s: String) {
        NSLog("Eevn: %@", s)
    }

    static func describe(_ e: Error) -> String {
        let n = e as NSError
        return "\(n.domain) \(n.code): \(n.localizedDescription)"
    }

    /// Asks macOS for permission (it prompts only the first time), then records the answer.
    /// Called once the app has finished launching.
    func requestNotificationPermission() async {
        guard !smoke else { return }
        do {
            let ok = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            Self.log("notification permission request answered: \(ok)")
            await checkNotificationPermission()
        } catch {
            Self.log("notification permission request failed: \(Self.describe(error))")
            saveNotificationState(NotificationState(state: "error", error: Self.describe(error)))
        }
    }

    /// Reads the current permission without asking (Settings opening, the app coming forward).
    func checkNotificationPermission() async {
        guard !smoke else { return }
        let s = await UNUserNotificationCenter.current().notificationSettings()
        let state: String
        switch s.authorizationStatus {
        case .authorized: state = "authorized"
        case .provisional: state = "provisional"
        case .denied: state = "denied"
        case .notDetermined: state = "notDetermined"
        default: state = "authorized"
        }
        // Keep an earlier request error while macOS still reports nothing decided.
        if state == "notDetermined", notificationState?.state == "error" { return }
        saveNotificationState(NotificationState(state: state))
    }

    private func saveNotificationState(_ n: NotificationState) {
        if notificationState?.state != n.state || notificationState?.error != n.error {
            Self.log("notification permission: \(n.state)\(n.error.map { " (\($0))" } ?? "")")
        }
        let wasAllowed = notificationState?.allowsAlerts == true
        notificationState = n
        try? JSON.write(n, to: engine.paths.notifications)
        // Alerts held while permission was unknown are checked again now.
        if n.allowsAlerts && !wasAllowed { recompute() } else { engine.status() }
    }

    /// Opens System Settings › Notifications at Eevn's entry (or the list, on older systems).
    static func openNotificationSettings() {
        let id = Brand.bundleID
        let urls = ["x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)",
                    "x-apple.systempreferences:com.apple.preference.notifications"]
        for u in urls { if let url = URL(string: u), NSWorkspace.shared.open(url) { return } }
    }

    private var lowAlertDay: String?

    private func notifyLow(_ st: Status) {
        guard let p = st.plan, lowAlertDay != p.today else { return }
        let day = p.today
        post("low.\(day)", .low(share: Rounded.whole(p.share), originalShare: Rounded.whole(p.originalShare), weekly: p.isWeekly)) { [weak self] in
            self?.lowAlertDay = day
        }
    }

    private func notifyOver(_ st: Status) {
        guard let p = st.plan, let t = Rounded.today(p) else { return }
        post("over.\(p.today)", .over(spent: t.spent, allowance: t.allowance, futureShare: Rounded.whole(p.futureShare), weekly: p.isWeekly, todayUsed: st.todayUsedPercent),
             record: [1.0], date: st.today?.date)
    }

    private func notifyDrift(_ st: Status) {
        guard let p = st.plan else { return }
        post("drift.\(p.today)", .ahead(workdays: p.workdaysDelta, weekly: p.isWeekly), record: [Engine.driftKey], date: st.today?.date)
    }

    private func notify(_ threshold: Double, _ st: Status, record: [Double]) {
        guard let p = st.plan, let t = Rounded.today(p) else { return }
        post("\(p.today).\(threshold)", .used(threshold, spent: t.spent, left: t.left, allowance: t.allowance, weekly: p.isWeekly, todayUsed: st.todayUsedPercent),
             record: record, date: st.today?.date)
    }

    /// `eevn alerts test [name]`: posts the samples whatever the settings say, outside the
    /// once-a-day bookkeeping (nothing is saved), and answers the command line with what happened.
    func postTestAlerts(_ names: String?) async {
        let kinds = AlertTest.parse(names) ?? AlertTest.Kind.allCases
        if notificationState == nil || notificationState?.state == "notDetermined" { await requestNotificationPermission() }
        await checkNotificationPermission()
        let reply: AlertTest.Reply
        switch notificationState?.state {
        case "denied": reply = .denied
        case "notDetermined", "error": reply = .notDetermined
        default: reply = .posted
        }
        if reply == .posted {
            let n = AlertTest.Numbers(plan: status.plan, thresholds: settings.alertThresholds)
            for k in kinds { post("test.\(k.rawValue).\(Date().timeIntervalSince1970)", AlertTest.text(k, n)) }
        }
        DistributedNotificationCenter.default().postNotificationName(
            AlertTest.reply, object: "\(reply.rawValue) \(kinds.count)", userInfo: nil, deliverImmediately: true)
    }

    /// Saved as a setting (logged, undoable, settable from the command line), then applied.
    func setOpenAtLogin(_ on: Bool) {
        change(on ? "open at login turned on" : "open at login turned off") { $0.openAtLogin = on }
        applyOpenAtLogin()
    }

    /// Once, after the data folder was copied from Hiljaa's: copies the feed addresses to
    /// Eevn's keychain items (macOS may ask once per item, since Hiljaa saved them), and turns
    /// open at login on when Hiljaa was opening at login. Eevn can't remove Hiljaa's own
    /// login item; that stays in System Settings > General > Login Items until removed there.
    func carryOverFromHiljaa() {
        let paths = engine.paths
        FormerFeeds.copy(paths: paths, from: KeychainFeedSecrets(service: KeychainFeedSecrets.formerService), to: ToolFeedSecrets())
        guard var m = JSON.read(RenameMarker.self, from: paths.migrated), m.loginItemCheckedAt == nil else { return }
        if JSON.read(LoginItemState.self, from: paths.loginItem)?.status == LoginItemState.enabled, settings.openAtLogin == nil {
            change("open at login carried over from \(Brand.formerName)") { $0.openAtLogin = true }
        }
        m.loginItemCheckedAt = Date()
        try? JSON.write(m, to: paths.migrated)
    }

    /// Makes the login item match the setting. Only the app can register itself.
    /// Makes macOS's login item match the setting (see `LoginItemState.action`). Runs on
    /// launch and after every settings change. Right after an install macOS can report
    /// notFound or refuse the first register, so a register that does not take is retried
    /// a few times (3, 10, 30 and 90 seconds later) before the error is shown.
    func applyOpenAtLogin(attempt: Int = 0) {
        guard !smoke else { return }
        defer { reportLoginItem() }
        loginRetry?.cancel()
        let act = LoginItemState.action(want: settings.openAtLogin, status: Self.loginStatus())
        var failure: Error?
        do {
            switch act {
            case .register: try SMAppService.mainApp.register()
            case .unregister: try SMAppService.mainApp.unregister()
            case .none: break
            }
        } catch { failure = error }
        openAtLogin = SMAppService.mainApp.status == .enabled
        let still = LoginItemState.action(want: settings.openAtLogin, status: Self.loginStatus())
        guard act == .register, still == .register else { return }
        let waits: [UInt64] = [3, 10, 30, 90]
        if attempt < waits.count {
            loginRetry = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: waits[attempt] * 1_000_000_000)
                guard !Task.isCancelled else { return }
                self?.applyOpenAtLogin(attempt: attempt + 1)
            }
        } else if let failure {
            lastActionError = "Couldn't change open at login: \(failure.localizedDescription)"
        }
    }

    private var loginRetry: Task<Void, Never>?

    static func loginStatus() -> String {
        switch SMAppService.mainApp.status {
        case .enabled: return LoginItemState.enabled
        case .requiresApproval: return LoginItemState.requiresApproval
        case .notRegistered: return LoginItemState.notRegistered
        case .notFound: return LoginItemState.notFound
        @unknown default: return "unknown"
        }
    }

    /// Writes macOS's login item status to login-item.json for the command line.
    func reportLoginItem() {
        let s = Self.loginStatus()
        let state = LoginItemState(status: s, at: Date())
        loginItem = state
        engine.saveLoginItem(state)
    }

    /// calendars.json: names and ids of the calendars the app sees, so the command line
    /// can take calendar names.
    /// With access turned off, the calendars last seen, so their choices stay visible
    /// next to the days found at the last sync.
    func savedCalendars() -> [CalendarChoice] {
        (engine.calendarList()?.calendars ?? []).map {
            CalendarChoice(id: $0.id, title: $0.title, isHolidays: $0.isHolidays, account: $0.account, isBirthdays: $0.isBirthdays)
        }
    }

    func saveCalendarList() {
        let list = CalendarList(calendars: calendars.map {
            CalendarInfo(id: $0.id, title: $0.title, account: $0.account, isHolidays: $0.isHolidays, isBirthdays: $0.isBirthdays)
        }, at: Clock.now())
        if list.calendars != engine.calendarList()?.calendars { engine.saveCalendarList(list) }
    }
}
