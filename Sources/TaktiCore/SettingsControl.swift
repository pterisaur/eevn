import Foundation
import PaceCore

// The `eevn settings` and `eevn days-off` commands. Every change goes through
// SettingsStore.mutate, the same logged path the app uses, so undo and the change log work.

/// A Mac calendar the app can see: name, account and id only, never its events.
public struct CalendarInfo: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var account: String
    public var isHolidays: Bool
    public var isBirthdays: Bool

    public init(id: String, title: String, account: String, isHolidays: Bool = false, isBirthdays: Bool = false) {
        self.id = id
        self.title = title
        self.account = account
        self.isHolidays = isHolidays
        self.isBirthdays = isBirthdays
    }
}

/// calendars.json, written by the app whenever it reads the Mac's calendars.
public struct CalendarList: Codable, Equatable, Sendable {
    public var calendars: [CalendarInfo]
    public var at: Date

    public init(calendars: [CalendarInfo], at: Date) {
        self.calendars = calendars
        self.at = at
    }
}

/// What a setting's name may refer to: the Mac calendars and the calendars by URL.
public struct SettingsContext: Sendable {
    public var calendars: [CalendarInfo]
    public var feeds: [CalendarFeed]
    /// What macOS last said about the login item (from login-item.json), if the app has reported.
    public var loginItem: LoginItemState?

    public init(calendars: [CalendarInfo] = [], feeds: [CalendarFeed] = [], loginItem: LoginItemState? = nil) {
        self.calendars = calendars
        self.feeds = feeds
        self.loginItem = loginItem
    }
}

/// The login item's status as macOS reported it (SMAppService.mainApp.status), written by the
/// app each time it applies open at login, so the command line (and ssh) can see it.
public struct LoginItemState: Codable, Equatable, Sendable {
    /// enabled, requiresApproval, notRegistered or notFound.
    public var status: String
    public var at: Date

    public init(status: String, at: Date) {
        self.status = status
        self.at = at
    }

    public static let enabled = "enabled"
    public static let requiresApproval = "requiresApproval"
    public static let notRegistered = "notRegistered"
    public static let notFound = "notFound"

    public var needsApproval: Bool { status == Self.requiresApproval }

    public enum Action: Equatable, Sendable { case register, unregister, none }

    /// What the app does to make macOS match the setting, run on launch and after every
    /// settings change. On: register unless macOS already has it (enabled) or is waiting for
    /// the person's approval (requiresApproval); notFound and notRegistered both register,
    /// so a status that lags a fresh install is retried instead of kept. Off: unregister
    /// anything macOS still holds. Unset (never chosen): leave macOS alone.
    public static func action(want: Bool?, status: String) -> Action {
        guard let want else { return .none }
        let held = status == enabled || status == requiresApproval
        if want { return held ? .none : .register }
        return held ? .unregister : .none
    }

    /// The one-line pointer the popover shows while macOS waits for approval.
    public static let approvalHint = "Open at login is waiting for approval in System Settings > General > Login Items."
}

public struct SettingKey: Sendable {
    public let name: String
    /// The values it takes, for help and errors.
    public let values: String
    public let get: @Sendable (Settings, SettingsContext) -> String
    /// Applies a value and returns the change log's description.
    public let set: @Sendable (inout Settings, String, SettingsContext) throws -> String
}

public enum SettingsControl {
    public static let keys: [SettingKey] = [
        SettingKey(name: "work-start", values: "a time, like 8, 8:30 or 9am (rounded to the half hour)",
                   get: { s, _ in Fmt.hour(s.hours.start) },
                   set: { s, v, _ in try setHour(&s, \.start, "start", v) }),
        SettingKey(name: "work-end", values: "a time, like 17, 17:30 or 5pm (rounded to the half hour)",
                   get: { s, _ in Fmt.hour(s.hours.end) },
                   set: { s, v, _ in try setHour(&s, \.end, "end", v) }),
        SettingKey(name: "time-zone", values: "an IANA time zone, like Europe/Berlin, or default",
                   get: { s, _ in s.timeZone.identifier },
                   set: { s, v, _ in
                       if v.lowercased() == "default" { s.timeZoneID = nil; return "work hours time zone set to the default (this Mac's)" }
                       guard let tz = TimeZone(identifier: v) else { throw FetchError("\(v) isn't a time zone. Use an IANA name, like Europe/Berlin.") }
                       s.timeZoneID = tz.identifier
                       return "work hours time zone set to \(tz.identifier)"
                   }),
        SettingKey(name: "week-start", values: "a day of the week, like sunday or monday",
                   get: { s, _ in Weekdays.name(s.weekStart) },
                   set: { s, v, _ in
                       guard let d = Weekdays.parse(v) else { throw FetchError("\(v) isn't a day of the week. Use a name, like sunday or monday.") }
                       s.weekStart = d
                       return "week starts on \(Weekdays.name(d))"
                   }),
        SettingKey(name: "regular-days-off", values: "regular days off, like sat,sun or fri (never all seven; none for a seven-day week)",
                   get: { s, _ in Weekdays.list(s.activeRegularDaysOff) },
                   set: { s, v, _ in
                       let days = try Weekdays.parseList(v)
                       s.activeRegularDaysOff = days
                       return "regular days off set to \(Weekdays.list(days))"
                   }),
        SettingKey(name: "auto-repace", values: "on or off",
                   get: { s, _ in onOff(s.autoRepace) },
                   set: { s, v, _ in
                       s.autoRepace = try parseOnOff(v)
                       return s.autoRepace ? "auto re-pace turned on" : "auto re-pace turned off"
                   }),
        SettingKey(name: "first-alert", values: "a share of today's allowance, 50 to 95 (percent)",
                   get: { s, _ in "\(percent(s.alertThresholds.first ?? 0.8))%" },
                   set: { s, v, _ in try setThreshold(&s, first: true, v) }),
        SettingKey(name: "second-alert", values: "a share of today's allowance, 80 to 200 (percent)",
                   get: { s, _ in "\(percent(s.alertThresholds.last ?? 1.0))%" },
                   set: { s, v, _ in try setThreshold(&s, first: false, v) }),
        SettingKey(name: "ahead-alert", values: "on or off",
                   get: { s, _ in onOff(s.driftAlertWorkdays != nil) },
                   set: { s, v, _ in
                       let on = try parseOnOff(v)
                       s.driftAlertWorkdays = on ? (s.driftAlertWorkdays ?? 1.0) : nil
                       return on ? "ahead-of-pace alert on" : "ahead-of-pace alert off"
                   }),
        SettingKey(name: "ahead-by", values: "workdays, 0.5 to 5 (also turns the ahead-of-pace alert on)",
                   get: { s, _ in s.driftAlertWorkdays.map { String(format: "%.1f workdays", $0) } ?? "off" },
                   set: { s, v, _ in
                       guard let w = Double(v.replacingOccurrences(of: "workdays", with: "").trimmingCharacters(in: .whitespaces)),
                             (0.5...5).contains(w) else { throw FetchError("Use a number of workdays from 0.5 to 5.") }
                       let r = (w * 10).rounded() / 10
                       s.driftAlertWorkdays = r
                       return "ahead-of-pace alert at \(String(format: "%.1f", r)) workdays"
                   }),
        SettingKey(name: "low-allowance-alert", values: "on or off",
                   get: { s, _ in onOff(s.lowAllowanceAlert) },
                   set: { s, v, _ in
                       s.lowAllowanceAlert = try parseOnOff(v)
                       return s.lowAllowanceAlert ? "low allowance alert on" : "low allowance alert off"
                   }),
        SettingKey(name: "cap-fallback", values: "dollars per month, 100 to 10000",
                   get: { s, _ in Money.short(s.capFallbackDollars) },
                   set: { s, v, _ in
                       guard let d = Double(v.filter { $0.isNumber || $0 == "." }), (100...10000).contains(d) else {
                           throw FetchError("Use a dollar amount from 100 to 10000.")
                       }
                       s.capFallbackDollars = d.rounded()
                       return "cap fallback set to \(Money.short(s.capFallbackDollars))"
                   }),
        SettingKey(name: "open-at-login", values: "on or off (the running app applies it)",
                   get: { s, ctx in openAtLoginText(request: s.openAtLogin, macOS: ctx.loginItem) },
                   set: { s, v, _ in
                       let on = try parseOnOff(v)
                       s.openAtLogin = on
                       return on ? "open at login turned on" : "open at login turned off"
                   }),
        SettingKey(name: "days-off-calendars", values: "Mac calendar names or ids, comma separated, or default, or none",
                   get: { s, ctx in
                       guard let ids = s.daysOffCalendarIDs else { return "default (every calendar except holidays and birthdays)" }
                       if ids.isEmpty { return "none" }
                       return ids.map { id in ctx.calendars.first { $0.id == id }?.title ?? id }.joined(separator: ", ")
                   },
                   set: { s, v, ctx in
                       switch v.lowercased() {
                       case "default", "all":
                           s.daysOffCalendarIDs = nil
                           return "reads days off from every calendar except holidays and birthdays"
                       case "none", "default":
                           s.daysOffCalendarIDs = []
                           return "stopped reading days off from Mac calendars"
                       default:
                           let found = try list(v).map { try calendar($0, ctx) }
                           s.daysOffCalendarIDs = found.map(\.id)
                           return "reads days off from \(found.map(\.title).joined(separator: ", "))"
                       }
                   }),
        SettingKey(name: "day-off-keywords", values: "words, comma separated (an event titled with one counts as a day off)",
                   get: { s, _ in s.dayOffKeywords.joined(separator: ", ") },
                   set: { s, v, _ in
                       var seen = Set<String>()
                       let words = list(v).filter { seen.insert($0.lowercased()).inserted }
                       guard !words.isEmpty else { throw FetchError("Give at least one word.") }
                       s.dayOffKeywords = words
                       return "day-off words set to \(words.joined(separator: ", "))"
                   }),
        SettingKey(name: "public-holidays", values: "a Mac calendar or a calendar by URL (name or id), default, or none",
                   get: { s, ctx in holidayLabel(s.holidayCalendarID, ctx) },
                   set: { s, v, ctx in
                       switch v.lowercased() {
                       case "default":
                           s.holidayCalendarID = nil
                           return "public holidays calendar set to default"
                       case "none":
                           s.holidayCalendarID = "none"
                           return "public holidays calendar set to None"
                       default:
                           if let f = ctx.feeds.first(where: { $0.name.caseInsensitiveCompare(v) == .orderedSame || $0.id == v }) {
                               guard f.role == .holidays else {
                                   throw FetchError("\(f.name) was added for days off. Add it again with --use holidays to use it for public holidays.")
                               }
                               s.holidayCalendarID = "feed:\(f.id)"
                               return "public holidays calendar set to \(f.name)"
                           }
                           let c = try calendar(v, ctx)
                           s.holidayCalendarID = c.id
                           return "public holidays calendar set to \(c.title)"
                       }
                   }),
        SettingKey(name: "no-work-days-file", values: "a path to a no-work-days.json, or none",
                   get: { s, _ in (s.noWorkDaysFile ?? "").isEmpty ? "none" : s.noWorkDaysFile! },
                   set: { s, v, _ in
                       switch v.lowercased() {
                       case "none":
                           s.noWorkDaysFile = ""
                           return "no-work-days file turned off"
                       default:
                           let path = (v as NSString).expandingTildeInPath
                           guard FileManager.default.fileExists(atPath: path) else { throw FetchError("No file at \(v).") }
                           s.noWorkDaysFile = path
                           return "no-work-days file set to \((path as NSString).lastPathComponent)"
                       }
                   }),
        // Appearance. The change log shows in the app's Changes tab, where no color or shape
        // name may appear, so these descriptions name only the setting.
        SettingKey(name: "palette", values: "a palette id (\(Palette.schemes.map(\.id).joined(separator: ", "))), or default",
                   get: { s, _ in s.scheme.id },
                   set: { s, v, _ in
                       let raw = v.lowercased()
                       if raw == "default" { s.palette = nil; return "palette set to the default" }
                       let id = Palette.schemeAliases[raw] ?? raw
                       guard Palette.schemes.contains(where: { $0.id == id }) else {
                           throw FetchError("No palette called \(v). Palettes: \(Palette.schemes.map(\.id).joined(separator: ", ")).")
                       }
                       s.palette = id
                       return "palette changed"
                   }),
        SettingKey(name: "menu-bar-shape", values: MenuBarMarkState.shapeNames.joined(separator: ", "),
                   get: { s, _ in MenuBarMarkState.shapeName(setting: s.menuBarMark, legacy: nil) },
                   set: { s, v, _ in
                       let n = MenuBarMarkState.shapeName(saved: v.lowercased())
                       guard n == v.lowercased() || v.lowercased() == "metronome" else {
                           throw FetchError("Use one of: \(MenuBarMarkState.shapeNames.joined(separator: ", ")).")
                       }
                       s.menuBarMark = n
                       return "menu bar shape changed"
                   }),
        SettingKey(name: "menu-bar-color", values: "palette or mono (black and white)",
                   get: { s, _ in MenuBarMarkState.usesPaletteColors(s.menuBarColor) ? "palette" : "mono" },
                   set: { s, v, _ in
                       switch v.lowercased() {
                       case "palette", "color", "default": s.menuBarColor = "palette"; return "menu bar icon in palette colors"
                       case "mono", "black and white", "bw": s.menuBarColor = "mono"; return "menu bar icon in black and white"
                       default: throw FetchError("Use palette or mono.")
                       }
                   }),
    ]

    public static func key(_ name: String) -> SettingKey? {
        keys.first { $0.name == name.lowercased() }
    }

    /// Every setting's current value, in the order of the Settings window.
    public static func values(_ s: Settings, _ ctx: SettingsContext) -> [(key: String, value: String)] {
        keys.map { ($0.name, $0.get(s, ctx)) }
    }

    /// Applies a value to a copy of the settings, without saving (dry runs and tests).
    public static func applying(_ name: String, _ value: String, to s: Settings, _ ctx: SettingsContext) throws -> (Settings, String) {
        guard let k = key(name) else {
            throw FetchError("No setting called \(name). Settings: \(keys.map(\.name).joined(separator: ", ")).")
        }
        var copy = s
        let desc = try k.set(&copy, value.trimmingCharacters(in: .whitespaces), ctx)
        return (copy, desc)
    }

    /// Sets a value through the logged store. Returns the change's description.
    @discardableResult
    public static func set(_ name: String, _ value: String, store: SettingsStore, source: String, _ ctx: SettingsContext) throws -> String {
        let (next, desc) = try applying(name, value, to: store.load(), ctx)
        try store.mutate(source: source, change: desc) { $0 = next }
        return desc
    }

    // MARK: Parsing

    static func onOff(_ b: Bool) -> String { b ? "on" : "off" }

    /// "on (macOS: enabled)": the request, then what macOS last reported for the login item.
    public static func openAtLoginText(request: Bool?, macOS: LoginItemState?) -> String {
        let req = request.map(onOff) ?? "not set here (the app's own setting stands)"
        guard let m = macOS else { return "\(req) (macOS: not reported yet; open the app to apply it)" }
        if m.needsApproval {
            return "\(req) (macOS: \(m.status); approve it in System Settings > General > Login Items)"
        }
        return "\(req) (macOS: \(m.status))"
    }

    static func parseOnOff(_ v: String) throws -> Bool {
        switch v.lowercased() {
        case "on", "true", "yes", "1": return true
        case "off", "false", "no", "0": return false
        default: throw FetchError("Use on or off.")
        }
    }

    static func percent(_ v: Double) -> Int { Int((v * 100).rounded()) }

    /// "8", "8:30", "17", "5pm", "8:30 am" -> hours since midnight.
    public static func parseHour(_ raw: String) -> Double? {
        var v = raw.lowercased().replacingOccurrences(of: " ", with: "")
        var add = 0.0
        if v.hasSuffix("am") || v.hasSuffix("pm") {
            add = v.hasSuffix("pm") ? 12 : 0
            v.removeLast(2)
            guard let h = Double(v.split(separator: ":").first ?? ""), (1...12).contains(h) else { return nil }
            if h == 12 { add -= 12 }
        }
        let p = v.split(separator: ":")
        guard let first = p.first, let h = Double(first), p.count <= 2 else { return nil }
        let m = p.count > 1 ? Double(p[1]) : 0
        guard let m, (0..<60).contains(m) else { return nil }
        let out = h + add + m / 60
        return (0...24).contains(out) ? out : nil
    }

    static func setHour(_ s: inout Settings, _ kp: WritableKeyPath<WorkHours, Double>, _ name: String, _ v: String) throws -> String {
        guard let raw = parseHour(v) else { throw FetchError("\(v) isn't a time. Use 8, 8:30, 17:30 or 5pm.") }
        let h = (raw * 2).rounded() / 2 // the window's half-hour steps
        var hours = s.hours
        hours[keyPath: kp] = h
        guard hours.isValid else { throw FetchError("The workday must start before it ends.") }
        s.hours = hours
        return "work hours \(name) set to \(Fmt.hour(h))"
    }

    static func setThreshold(_ s: inout Settings, first: Bool, _ v: String) throws -> String {
        let range = first ? 50...95 : 80...200 // the window's stepper ranges
        guard let p = Int(v.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)), range.contains(p) else {
            throw FetchError("Use a percent from \(range.lowerBound) to \(range.upperBound).")
        }
        var t = s.alertThresholds.count >= 2 ? s.alertThresholds : [0.8, 1.0]
        t[first ? 0 : t.count - 1] = Double(p) / 100
        s.alertThresholds = t.sorted()
        return "\(first ? "first" : "second") alert set to \(p)%"
    }

    static func list(_ v: String) -> [String] {
        v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// A Mac calendar by id, or by name when only one calendar has it.
    static func calendar(_ v: String, _ ctx: SettingsContext) throws -> CalendarInfo {
        if let c = ctx.calendars.first(where: { $0.id == v }) { return c }
        let named = ctx.calendars.filter { $0.title.caseInsensitiveCompare(v) == .orderedSame }
        if named.count == 1 { return named[0] }
        if named.count > 1 {
            throw FetchError("More than one calendar is called \(v): " + named.map { "\($0.id) (\($0.account))" }.joined(separator: ", ") + ". Use the id.")
        }
        if ctx.calendars.isEmpty {
            throw FetchError("Eevn hasn't listed your Mac calendars yet. Open Eevn, grant calendar access under Days off, then try again.")
        }
        throw FetchError("No calendar called \(v). Calendars: \(ctx.calendars.map(\.title).joined(separator: ", ")).")
    }

    static func holidayLabel(_ id: String?, _ ctx: SettingsContext) -> String {
        guard let id else { return "default (the Mac's Holidays calendar, when it is turned on)" }
        if id == "none" { return "none" }
        if id.hasPrefix("feed:") {
            return ctx.feeds.first { "feed:\($0.id)" == id }.map { "\($0.name) (calendar by URL)" } ?? "default (the calendar by URL it named was removed)"
        }
        return ctx.calendars.first { $0.id == id }.map { "\($0.title) (Mac calendar)" } ?? id
    }
}

// MARK: - Days off

public enum DaysOffControl {
    /// "2026-12-21" or "2026-12-21..2026-12-24" -> every date in it, in order (at most 366).
    public static func dates(_ spec: String) throws -> [String] {
        let parts = spec.components(separatedBy: "..")
        guard parts.count <= 2, parts.allSatisfy(DaysOff.isISODate) else {
            throw FetchError("\(spec) isn't a date or a range. Use 2026-12-21 or 2026-12-21..2026-12-24.")
        }
        guard let a = WorkCalendar.parseISO(parts[0]), let b = WorkCalendar.parseISO(parts.last!) else { return [] }
        guard a <= b else { throw FetchError("The range ends before it starts.") }
        var out: [String] = []
        var d = a
        while d <= b {
            out.append(isoDay(d))
            guard out.count <= 366 else { throw FetchError("Ranges are limited to a year.") }
            d = utc.date(byAdding: .day, value: 1, to: d)!
        }
        return out
    }

    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }()

    static func isoDay(_ d: Date) -> String {
        let c = utc.dateComponents([.year, .month, .day], from: d)
        return WorkCalendar.iso(c.year!, c.month!, c.day!)
    }

    /// The default weekend (Saturday and Sunday); the plans below use the settings' own days off.
    public static func isWeekend(_ iso: String) -> Bool { WorkCalendar.isRegularDayOff(iso) }

    /// What an add or remove would do.
    public struct Plan: Sendable {
        public var dates: [String]
        public var weekends: [String]
        public var description: String
        public var settings: Settings
    }

    static func span(_ days: [String]) -> String {
        guard let f = days.first, let l = days.last else { return "" }
        return f == l ? f : "\(f) to \(l)"
    }

    /// Days off added in Eevn (weekdays only; weekends are never workdays), with an
    /// optional label. `worked`: the days are worked anyway, whatever marks them off.
    /// `half`: half days, off from the midpoint of work hours (each counts as 0.5 workday).
    public static func add(_ spec: String, label: String?, worked: Bool, half: Bool = false, to s: Settings) throws -> Plan {
        let all = try dates(spec)
        let days = all.filter { !s.isRegularDayOff($0) }
        let weekends = all.filter { s.isRegularDayOff($0) }
        guard !days.isEmpty else { throw FetchError("\(spec) has only regular days off, which are never workdays.") }
        guard !(worked && half) else { throw FetchError("Use --half or --worked, not both.") }
        var next = s
        let name = label?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        if half {
            for d in days {
                next.daysOff.addHalf(d)
                next.dayOffLabels[d] = name
            }
            let ends = Fmt.hour(s.hours.start + (s.hours.end - s.hours.start) / 2)
            return Plan(dates: days, weekends: weekends,
                        description: "half day\(days.count == 1 ? "" : "s") added: \(span(days)) (off after \(ends))\(name.map { " (\($0))" } ?? "")",
                        settings: next)
        }
        for d in days {
            if worked {
                next.daysOff.remove(d)
                next.daysOff.workAnyway(d)
                next.dayOffLabels[d] = nil
            } else {
                next.daysOff.add(d)
                if let name { next.dayOffLabels[d] = name }
            }
        }
        let what = worked ? "working anyway" : "day\(days.count == 1 ? "" : "s") off added"
        return Plan(dates: days, weekends: weekends,
                    description: "\(what): \(span(days))\(name.map { !worked ? " (\($0))" : "" } ?? "")", settings: next)
    }

    /// Deletes days added in Eevn (whole or half) and their labels. A date that a public
    /// holiday, a calendar or the no-work-days file also takes off stays off; `add --worked`
    /// works it anyway.
    public static func remove(_ spec: String, from s: Settings) throws -> Plan {
        let all = try dates(spec)
        let days = all.filter { !s.isRegularDayOff($0) }
        guard !days.isEmpty else { throw FetchError("\(spec) has only regular days off, which are never workdays.") }
        var next = s
        for d in days {
            next.daysOff.remove(d)
            next.dayOffLabels[d] = nil
        }
        return Plan(dates: days, weekends: all.filter { s.isRegularDayOff($0) },
                    description: "day\(days.count == 1 ? "" : "s") off removed: \(span(days))", settings: next)
    }

    public struct Entry: Codable, Equatable, Sendable {
        public var date: String
        public var label: String
        public var source: String
        /// False for a day marked "work this day anyway".
        public var off: Bool
        /// A half day: a workday that counts as 0.5, off from the midpoint of work hours.
        public var half: Bool = false
    }

    /// Weekday days off between two dates, with each one's label and where it came from.
    public static func list(engine: Engine, settings s: Settings, from: String, through: String) -> [Entry] {
        let holidays = engine.holidayDays(settings: s)
        let calendarDays = engine.calendarDaysOff()
        let imported = s.importedDaysOff()
        let holidaySource: String = {
            guard let id = s.holidayCalendarID else { return "public holidays (\(engine.holidayCache()?.calendarTitle ?? "Mac calendar"))" }
            if id.hasPrefix("feed:") { return "public holidays (\(engine.feeds().first { "feed:\($0.id)" == id }?.name ?? "calendar by URL"))" }
            return "public holidays (\(engine.holidayCache()?.calendarTitle ?? "Mac calendar"))"
        }()
        let calendarHalf = engine.calendarHalfDays()
        let candidates = Set(holidays.keys).union(calendarDays.keys).union(imported).union(s.daysOff.added)
            .union(s.daysOff.removed).union(s.daysOff.half)
        return candidates.filter { $0 >= from && $0 <= through && !s.isRegularDayOff($0) }.sorted().compactMap { d in
            guard let w = DayWinner.resolve(d, holidays: holidays, calendar: calendarDays, calendarHalf: calendarHalf,
                                            file: imported, daysOff: s.daysOff, labels: s.dayOffLabels) else { return nil }
            let label = w.kind == .calendar || w.kind == .calendarHalf ? calendarDays[d]!.joined(separator: "; ")
                : (w.kind == .file ? "Day off" : w.label)
            if w.worked {
                return Entry(date: d, label: label, source: "working anyway (set in Eevn)", off: false)
            }
            let source: String
            switch w.kind {
            case .holiday: source = holidaySource
            case .calendar, .calendarHalf: source = "calendar"
            case .file: source = "no-work-days file"
            case .added, .addedHalf: source = "added in Eevn"
            }
            return Entry(date: d, label: label, source: source, off: true, half: w.isHalf)
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Engine

extension Engine {
    public func calendarList() -> CalendarList? { JSON.read(CalendarList.self, from: paths.calendars) }
    public func saveCalendarList(_ l: CalendarList) { try? JSON.write(l, to: paths.calendars) }

    public func settingsContext() -> SettingsContext {
        SettingsContext(calendars: calendarList()?.calendars ?? [], feeds: feeds(), loginItem: loginItem())
    }

    public func loginItem() -> LoginItemState? { JSON.read(LoginItemState.self, from: paths.loginItem) }
    public func saveLoginItem(_ l: LoginItemState) { try? JSON.write(l, to: paths.loginItem) }
}
