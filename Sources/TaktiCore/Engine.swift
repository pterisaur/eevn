import Foundation
import PaceCore

/// Cross-process signals between the CLI and the app.
public enum Signals {
    public static let refresh = Notification.Name("\(Brand.bundleID).refresh")
    public static let settingsChanged = Notification.Name("\(Brand.bundleID).settingsChanged")
    /// The command line asks the app to sync calendars by URL now (object: one feed id, or nil
    /// for all). Only the app reads their addresses from the keychain.
    public static let feedSync = Notification.Name("\(Brand.bundleID).feedSync")

    public static func post(_ name: Notification.Name, object: String?) {
        DistributedNotificationCenter.default().postNotificationName(name, object: object, userInfo: nil, deliverImmediately: true)
    }

    public static func post(_ name: Notification.Name) {
        DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: nil, deliverImmediately: true)
    }
}

/// Notification permission, written by the app (it alone can ask macOS) and read into
/// status.json, so `eevn status --json` and `eevn alerts test` can say why alerts are silent.
public struct NotificationState: Codable, Equatable, Sendable {
    /// authorized, provisional, denied, notDetermined, or error.
    public var state: String
    /// The error from the request, when there was one (domain, code and message).
    public var error: String?
    public var checkedAt: Date

    public init(state: String, error: String? = nil, checkedAt: Date = Date()) {
        self.state = state
        self.error = error
        self.checkedAt = checkedAt
    }

    /// Alerts can show.
    public var allowsAlerts: Bool { state == "authorized" || state == "provisional" }

    /// One line for people: what it means and, when alerts are silent, where to allow them.
    public var summary: String {
        switch state {
        case "authorized": return "notifications allowed"
        case "provisional": return "notifications allowed quietly (they go to Notification Center only)"
        case "denied": return "notifications are turned off for \(Brand.name); allow them in \(AlertTest.whereToAllow)"
        case "notDetermined": return "\(Brand.name) has not been allowed to show notifications yet; allow them in \(AlertTest.whereToAllow)"
        default: return "the notification permission request failed (\(error ?? "no detail")); alerts cannot show"
        }
    }
}

public struct AlertState: Codable, Equatable, Sendable {
    public var date: String
    public var fired: [Double]
}

/// Reads and writes Eevn's files. Used by the app (which also fetches) and the CLI (which never fetches).
public struct Engine: Sendable {
    public let paths: Paths
    public var settingsStore: SettingsStore { SettingsStore(paths: paths) }

    public init(paths: Paths = Paths()) {
        self.paths = paths
        paths.ensure()
    }

    public func readingFile() -> ReadingFile { JSON.read(ReadingFile.self, from: paths.reading) ?? ReadingFile() }
    public func history() -> [HistoryEntry] { JSON.readLines(HistoryEntry.self, from: paths.history) }
    /// What the local scan needs: Eevn's time zone and the cap cycle's start.
    public func localScanWindow(now: Date = Clock.now()) -> (timeZone: TimeZone, cycleStart: Date, weekly: Bool) {
        let r = readingFile().reading
        return (settingsStore.load().timeZone, LocalReport.cycleStart(reading: r, now: now), r?.isWeekly ?? false)
    }

    public func localReport() -> LocalReport? { JSON.read(LocalReport.self, from: paths.localReport) }
    /// The report of the cycle being paced; nil when the last scan covers another one (the account
    /// changed plans, or a new week began). The monthly report keeps showing while it is replaced.
    public func currentReport(now: Date = Clock.now()) -> LocalReport? {
        guard let r = localReport() else { return nil }
        let w = localScanWindow(now: now)
        if w.weekly || r.since != nil { return r.since.map { abs($0.timeIntervalSince(w.cycleStart)) < 120 } == true ? r : nil }
        return r
    }
    public func saveLocalReport(_ r: LocalReport) { try? JSON.write(r, to: paths.localReport) }

    /// Public holidays the app read from the chosen calendar (holidays.json).
    public func holidayCache() -> HolidayCache? { JSON.read(HolidayCache.self, from: paths.holidays) }
    public func saveHolidayCache(_ c: HolidayCache) { try? JSON.write(c, to: paths.holidays) }
    public func calendarDaysCache() -> CalendarDaysCache? { JSON.read(CalendarDaysCache.self, from: paths.calendarDays) }
    public func saveCalendarDaysCache(_ c: CalendarDaysCache) { try? JSON.write(c, to: paths.calendarDays) }
    /// The feed list (no addresses: those stay in the keychain).
    public func feeds() -> [CalendarFeed] { JSON.read([CalendarFeed].self, from: paths.feeds) ?? [] }

    /// Public holidays by date, from the chosen source: a feed ("feed:<id>"), the Mac
    /// calendar cached in holidays.json, or nothing ("none"). A chosen feed replaces the
    /// Mac's holidays; it is never added to them.
    public func holidayDays(settings: Settings? = nil) -> [String: String] {
        let s = settings ?? settingsStore.load()
        let choice = s.holidayCalendarID
        if choice == "none" { return [:] }
        // Weekends are never days off, so a holiday on a Saturday is not one.
        if let id = choice, id.hasPrefix("feed:"), let f = feeds().first(where: { "feed:\($0.id)" == id }) {
            return f.days.compactMapValues(\.first).filter { !s.isRegularDayOff($0.key) }
        }
        // A removed feed (for example after undoing its removal's settings) falls back to the default.
        return (holidayCache()?.days ?? [:]).filter { !s.isRegularDayOff($0.key) }
    }

    /// Days off from calendars: keyword events in the Mac calendars and the enabled
    /// days-off feeds. Date -> "title (calendar)".
    public func calendarDaysOff() -> [String: [String]] {
        var out = calendarDaysCache()?.days ?? [:]
        for f in feeds() where f.role == .daysOff && f.enabled {
            for (d, titles) in f.days { out[d, default: []] += titles.map { "\($0) (\(f.name))" } }
        }
        // A multi-day event over a weekend covers only its weekdays.
        let s = settingsStore.load()
        return out.filter { !s.isRegularDayOff($0.key) }
    }

    /// Calendar days whose every day-off event is titled with "half day": workdays that
    /// count as half of one, not days off.
    public func calendarHalfDays() -> Set<String> {
        Set(calendarDaysOff().filter { !$0.value.isEmpty && $0.value.allSatisfy(Self.saysHalfDay) }.keys)
    }

    /// True when an event's title (not its calendar name, in "title (calendar)") says half day.
    public static func saysHalfDay(_ entry: String) -> Bool {
        var title = entry
        if entry.hasSuffix(")"), let i = entry.range(of: " (", options: .backwards) { title = String(entry[..<i.lowerBound]) }
        return title.range(of: "half[ -]?day", options: [.regularExpression, .caseInsensitive]) != nil
    }

    public var holidays: Set<String> {
        Set(holidayDays().keys).union(Set(calendarDaysOff().keys).subtracting(calendarHalfDays()))
    }

    /// The work calendar with every source of days off applied.
    public func calendar(now: Date = Clock.now()) -> WorkCalendar {
        settingsStore.load().calendar(now: now, holidays: holidays, calendarHalf: calendarHalfDays())
    }

    /// Today's local Claude Code estimate: from the full report when there is one.
    public func localToday(now: Date = Clock.now()) -> LocalToday? {
        let today = calendar(now: now).clock(now).date
        if let rep = localReport(), let d = rep.dollars(on: today) ?? (rep.days.isEmpty ? nil : 0) {
            return LocalToday(date: today, dollars: d, at: rep.at)
        }
        return JSON.read(LocalToday.self, from: paths.localToday)
    }

    /// The cycle's days for the chart.
    public func series(now: Date = Clock.now()) -> [DayPoint] {
        guard let r = readingFile().reading else { return [] }
        return DailySeries.build(reading: r, history: history(), local: localReport(),
                                 calendar: calendar(now: now), now: now)
    }

    /// The ahead-of-pace alert's key in alerts.json.
    public static let driftKey: Double = -1

    /// True when spending runs more than `workdays` over plan and that alert has not been
    /// shown today. Records nothing: the app records it once the notification was accepted.
    public func driftPending(_ st: Status, workdays: Double?) -> Bool {
        guard let w = workdays, !st.stale, let t = st.today, let p = st.plan, !p.autoRepace, p.workdaysDelta > w else { return false }
        return !firedToday(date: t.date).contains(Self.driftKey)
    }

    /// The alerts already shown today (share thresholds, and driftKey for ahead of pace).
    public func firedToday(date: String) -> [Double] {
        guard let s = JSON.read(AlertState.self, from: paths.alerts), s.date == date else { return [] }
        return s.fired
    }

    /// Records alerts as shown today; call only once macOS accepted the notification.
    public func recordFired(_ keys: [Double], date: String) {
        guard !keys.isEmpty else { return }
        var state = JSON.read(AlertState.self, from: paths.alerts) ?? AlertState(date: date, fired: [])
        if state.date != date { state = AlertState(date: date, fired: []) }
        state.fired += keys.filter { !state.fired.contains($0) }
        try? JSON.write(state, to: paths.alerts)
    }

    /// True once per day when spending first runs more than `workdays` over plan (and records it).
    public func driftDue(_ st: Status, workdays: Double?) -> Bool {
        guard driftPending(st, workdays: workdays), let t = st.today else { return false }
        recordFired([Self.driftKey], date: t.date)
        return true
    }

    /// Status from the files as they are now. Writes status.json when `write` is set.
    @discardableResult
    public func status(now: Date = Clock.now(), write: Bool = true) -> Status {
        let file = readingFile()
        var s = StatusBuilder.build(file: file, settings: settingsStore.load(), history: history(),
                                    localToday: localToday(now: now), series: series(now: now),
                                    holidays: holidays, calendarHalf: calendarHalfDays(), now: now)
        s.diagnostics = file.fetch.diagnostics.map(Redact.addresses)
        if let rep = currentReport(now: now) {
            let cal = calendar(now: now)
            let begin = LocalReport.cycleStart(reading: file.reading, now: now)
            let weekly = file.reading?.isWeekly ?? false
            let since = weekly ? cal.clock(begin).date : ISO8601DateFormatter.dateOnly.string(from: begin)
            s.logged = Status.LoggedInfo.build(report: rep, today: cal.clock(now).date, since: since)
            if weekly { s.logged?.weekly = true }
        }
        s.lastError = s.lastError.map(Redact.addresses)
        s.notifications = JSON.read(NotificationState.self, from: paths.notifications)
        if write { try? JSON.write(s, to: paths.status) }
        return s
    }

    /// Record a fetch attempt: a good reading goes to reading.json and history.jsonl.
    public func record(_ result: Result<Reading, Error>, diagnostics: String? = nil, now: Date = Clock.now()) {
        var file = readingFile()
        file.fetch.lastAttemptAt = now
        if let diagnostics { file.fetch.diagnostics = diagnostics }
        switch result {
        case .success(var r):
            // A weekly account can leave out the reset until the new week is first used.
            if r.isWeekly, r.resetsAt == nil, let old = file.reading, old.isWeekly, var t = old.resetsAt {
                while t <= r.takenAt { t = t.addingTimeInterval(WeekCycle.length) }
                r.resetsAt = t
            }
            // Never replace a newer reading with an older one.
            if let kept = file.reading, kept.takenAt > r.takenAt {
                file.fetch.lastError = nil
                break
            }
            file.reading = r
            file.fetch.lastError = nil
            var h = HistoryEntry(t: r.takenAt, used: r.usedDollars, limit: r.limitDollars, source: r.source)
            if r.isWeekly { h.plan = .weekly; h.resetsAt = r.resetsAt }
            try? JSON.append(h, to: paths.history)
        case .failure(let e):
            file.fetch.lastError = String(describing: e)
        }
        try? JSON.write(file, to: paths.reading)
    }

    public func saveLocalToday(_ l: LocalToday) { try? JSON.write(l, to: paths.localToday) }

    /// Re-pace: what is left of the cap spreads evenly over every remaining workday,
    /// today included. Burned days, cap used and workdays left do not change.
    @discardableResult
    public func repace(source: String, now: Date = Clock.now()) throws -> Baseline {
        let st = status(now: now, write: false)
        guard let r = st.reading, let t = st.today, let p = st.plan else {
            throw FetchError("No reading yet, so there is nothing to re-pace from.")
        }
        guard !p.autoRepace else { throw FetchError("Auto re-pace is on; it re-paces by itself.") }
        guard t.isWorkday else { throw FetchError(p.isWeekly ? "Today is a day off; re-pace on a day that counts." : "Today is not a workday; re-pace on a workday.") }
        let b = Baseline(date: t.date, spendBefore: p.spendBeforeToday, resetsAt: r.resetsAt, setAt: now,
                         spentAtRepace: p.spentToday, fractionAtRepace: p.dayFraction)
        let left = p.futureWorkdays.reduce(p.todayWeight) { $0 + p.weight($1) }
        let newShare = left > 0 ? max(0, r.limitDollars - p.spendBeforeToday) / left : 0
        let delta = Rounded.delta(old: p.share, new: newShare)
        let amt = Amount(p)
        let sign = delta >= 0 ? "+" : "-"
        try settingsStore.mutate(source: source, change: "re-paced \(t.date): \(sign)\(amt.whole(abs(delta))) a day (\(amt.whole(p.share)) to \(amt.whole(newShare)))") {
            $0.baseline = b
        }
        return b
    }

    /// Turns auto re-pace on or off. Turning it on re-paces once at once (what is left of
    /// the cap over every remaining workday, today included, with the pace mark starting
    /// from today's spend now); after that the 5 PM and went-over rules apply. One change
    /// entry, so one undo reverts both.
    @discardableResult
    public func setAutoRepace(_ on: Bool, source: String, now: Date = Clock.now()) throws -> String {
        let s = settingsStore.load()
        guard on != s.autoRepace else { return "auto re-pace is already \(on ? "on" : "off")" }
        guard on else {
            // If turning it on re-paced, the plan goes back to what it was before that.
            let all = settingsStore.changes()
            let undone = Set(all.compactMap(\.undoes))
            let live = all.filter { $0.undoes == nil && !undone.contains($0.id) }
            let i = live.lastIndex { $0.change.hasPrefix("auto re-pace turned on;") }
            // Only while that re-pace is still the latest one (a manual re-pace is blocked while on).
            let restore = i.flatMap { i in live[(i + 1)...].contains { $0.change.hasPrefix("re-paced ") } ? nil : live[i].before }
                .map { b in (b.baseline, true) }
            if let restore, restore.1 {
                try settingsStore.mutate(source: source, change: "auto re-pace turned off; plan back to before it was turned on") {
                    $0.autoRepace = false
                    $0.baseline = restore.0
                }
                return "auto re-pace turned off; plan back to before it was turned on"
            }
            try settingsStore.mutate(source: source, change: "auto re-pace turned off") { $0.autoRepace = false }
            return "auto re-pace turned off"
        }
        var change = "auto re-pace turned on"
        var baseline: Baseline?
        let st = status(now: now, write: false)
        if let r = st.reading, let t = st.today, let p = st.plan, t.isWorkday, !p.capUsedUp {
            baseline = Baseline(date: t.date, spendBefore: p.spendBeforeToday, resetsAt: r.resetsAt, setAt: now,
                                spentAtRepace: p.spentToday, fractionAtRepace: p.dayFraction)
            let left = p.futureWorkdays.reduce(p.todayWeight) { $0 + p.weight($1) }
            let newShare = left > 0 ? max(0, r.limitDollars - p.spendBeforeToday) / left : 0
            change += "; re-paced \(t.date): \(Amount(p).whole(newShare)) a day (was \(Amount(p).whole(p.share)))"
        }
        try settingsStore.mutate(source: source, change: change) {
            $0.autoRepace = true
            if let baseline { $0.baseline = baseline }
        }
        return change
    }

    /// Undo the latest re-pace: the plan goes back to what it was before it.
    @discardableResult
    public func undoRepace(source: String) throws -> Baseline? {
        let all = settingsStore.changes()
        let undone = Set(all.compactMap(\.undoes))
        guard let last = all.last(where: { $0.undoes == nil && !undone.contains($0.id) && $0.change.hasPrefix("re-paced ") }),
              let before = last.before else { throw FetchError("No re-pace to undo.") }
        if settingsStore.undoable()?.id == last.id {
            try settingsStore.undo(source: source)
        } else {
            try settingsStore.mutate(source: source, change: "undo: \(last.change)") { $0.baseline = before.baseline }
        }
        return before.baseline
    }

    /// Thresholds newly crossed today (each fires once per day). Never fires on stale data.
    public func dueAlerts(_ st: Status, thresholds: [Double]) -> [Double] {
        let due = pendingAlerts(st, thresholds: thresholds)
        if let t = st.today { recordFired(due, date: t.date) }
        return due
    }

    /// Thresholds crossed today and not yet shown. Records nothing: the app records them
    /// once the notification was accepted, so a dropped notification is tried again.
    public func pendingAlerts(_ st: Status, thresholds: [Double]) -> [Double] {
        guard !st.stale, let t = st.today, t.isWorkday, let used = t.allowanceUsedPercent else { return [] }
        let fired = firedToday(date: t.date)
        return thresholds.sorted().filter { used / 100 >= $0 && !fired.contains($0) }
    }
}
