import Foundation
import PaceCore

/// Where Eevn keeps its files: ~/Library/Application Support/Takti (the folder kept
/// its name through the Eevn rename; see Brand.dataFolderName),
/// or $TAKTI_HOME when set (tests use that).
public struct Paths: Sendable {
    public let root: URL

    public init(root: URL? = nil) {
        if let root {
            self.root = root
        } else if let env = Env.all["TAKTI_HOME"], !env.isEmpty {
            self.root = URL(fileURLWithPath: env)
        } else {
            self.root = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/\(Brand.dataFolderName)")
        }
    }

    public var settings: URL { root.appendingPathComponent("settings.json") }
    public var changes: URL { root.appendingPathComponent("changes.jsonl") }
    public var history: URL { root.appendingPathComponent("history.jsonl") }
    public var reading: URL { root.appendingPathComponent("reading.json") }
    public var status: URL { root.appendingPathComponent("status.json") }
    public var localToday: URL { root.appendingPathComponent("local-today.json") }
    public var alerts: URL { root.appendingPathComponent("alerts.json") }
    /// Notification permission as the app last saw it (only the app can ask macOS).
    public var notifications: URL { root.appendingPathComponent("notifications.json") }
    public var localReport: URL { root.appendingPathComponent("local-report.json") }

    /// What the widgets draw. In a folder of its own: the widget extension is sandboxed and may
    /// read this folder only.
    public var widget: URL { root.appendingPathComponent("widget/widget.json") }

    /// Folder names used before the product was renamed, newest first. The first
    /// one found moves to the current folder the first time the default folder is used.
    static let formerFolderNames = ["Lunte", "Dagtis"]

    public var holidays: URL { root.appendingPathComponent("holidays.json") }
    public var feeds: URL { root.appendingPathComponent("feeds.json") }
    public var calendarDays: URL { root.appendingPathComponent("calendar-days.json") }
    /// The Mac calendars the app can see (names and ids only), so the CLI can resolve names.
    public var calendars: URL { root.appendingPathComponent("calendars.json") }
    /// login-item.json: what macOS last said about the open-at-login item, written by the app.
    public var loginItem: URL { root.appendingPathComponent("login-item.json") }

    public func ensure() {
        let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        if root.standardizedFileURL == support.appendingPathComponent(Brand.dataFolderName).standardizedFileURL {
            Self.migrate(support: support, to: root)
        }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// migrated.json in the data folder: written when the folder was copied from Hiljaa's,
    /// so the one-time steps (feed addresses, the login item) run once.
    public var migrated: URL { root.appendingPathComponent("migrated.json") }

    /// When `root` does not exist yet: copies Hiljaa's folder (the original stays as a
    /// backup) and writes migrated.json; with no Hiljaa folder, moves the newest older one
    /// (Lunte, then Dagtis). Returns the folder copied or moved, if any.
    @discardableResult
    public static func migrate(support: URL, to root: URL, now: Date = Date()) -> URL? {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: root.path) else { return nil }
        let hiljaa = support.appendingPathComponent(Brand.formerName)
        if fm.fileExists(atPath: hiljaa.path) {
            do { try fm.copyItem(at: hiljaa, to: root) } catch { return nil }
            try? JSON.write(RenameMarker(from: Brand.formerName, folderCopiedAt: now), to: Paths(root: root).migrated)
            return hiljaa
        }
        guard let former = formerFolderNames.map({ support.appendingPathComponent($0) })
                  .first(where: { fm.fileExists(atPath: $0.path) }) else { return nil }
        do { try fm.moveItem(at: former, to: root) } catch { return nil }
        return former
    }
}

/// migrated.json: what the move from Hiljaa has done so far.
public struct RenameMarker: Codable, Equatable, Sendable {
    public var from: String
    public var folderCopiedAt: Date
    /// Set once the feed addresses were copied in the keychain (or found missing).
    public var feedsCopiedAt: Date?
    public var feedsCopied: Int?
    /// Feeds whose old address could not be read; they show as needing their address again.
    public var feedsMissing: [String]?
    /// Set once the login item was carried over (or there was nothing to carry).
    public var loginItemCheckedAt: Date?

    public init(from: String, folderCopiedAt: Date) {
        self.from = from
        self.folderCopiedAt = folderCopiedAt
    }
}

public enum JSON {
    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }()

    public static let lineEncoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    public static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = try encoder.encode(value)
        data.append(0x0A)
        try data.write(to: url, options: .atomic)
    }

    public static func append<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var line = try lineEncoder.encode(value)
        line.append(0x0A)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            try h.seekToEnd()
            try h.write(contentsOf: line)
        } else {
            try line.write(to: url, options: .atomic)
        }
    }

    public static func readLines<T: Decodable>(_ type: T.Type, from url: URL) -> [T] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { try? decoder.decode(type, from: Data($0.utf8)) }
    }
}

// MARK: - Settings

public struct Settings: Codable, Equatable, Sendable {
    public var hours: WorkHours = .standard
    public var daysOff = DaysOff()
    /// A no-work-days.json to import days off from, read fresh on every update. None by
    /// default; set one with `eevn settings set no-work-days-file PATH`.
    public var noWorkDaysFile: String?
    /// Used only when the account reports its spend but no dollar limit.
    public var capFallbackDollars: Double = 1000
    public var baseline: Baseline?
    /// Shares of today's allowance that raise a notification, once each per day.
    public var alertThresholds: [Double] = [0.8, 1.0]
    /// Alert when spending runs more than this many workdays over plan (nil = off).
    public var driftAlertWorkdays: Double? = 1.0
    /// Auto re-pace at the end of each workday, or as soon as today goes over (off by default).
    public var autoRepace: Bool = false
    /// The calendar public holidays are read from (EventKit identifier). Nil means the
    /// default: the Mac's Holidays calendar when it is turned on. "none" turns it off.
    public var holidayCalendarID: String?
    /// Alert when the auto re-paced daily allowance drops below half the original plan.
    public var lowAllowanceAlert: Bool = true
    /// All-day or multi-day calendar events titled with one of these count as days off.
    public var dayOffKeywords: [String] = Keywords.defaults
    /// Mac calendars (EventKit identifiers) read for days off. Nil means every calendar
    /// except holiday and birthday calendars.
    public var daysOffCalendarIDs: [String]?
    /// The time zone work hours are in (IANA id). Nil means the Mac's own time zone.
    public var timeZoneID: String?
    /// Open at login, as asked for. The running app applies it (macOS only lets the app
    /// register itself). Nil means it was never set here; the app's own state stands.
    public var openAtLogin: Bool?
    /// Names for days added in Takti (date -> label), shown instead of "Day off".
    public var dayOffLabels: [String: String] = [:]
    /// Settings > Appearance. The palette id (nil: the default, blue-purple-red; old tan and teal
    /// ids still read through `Palette.scheme`).
    public var palette: String?
    /// An app icon pick saved by an earlier build ("<palette id>-light" or "-dark"). No longer a
    /// setting: read only so launch can clear it (`AppModel.clearOldIconPick`), never shown or set.
    public var appIcon: String?
    /// The menu bar shape (`MenuBarMarkState.shapeNames`). Nil: the app's older `menuBarMark`
    /// default if one was saved, else bars.
    public var menuBarMark: String?
    /// The menu bar mark's color: "palette" or "mono" (black and white). A new install starts
    /// in palette colors and saves that; a settings file saved before this choice existed has no
    /// value and reads as black and white, so an update never changes the menu bar's look.
    public var menuBarColor: String? = Settings.newInstallMenuBarColor
    public static let newInstallMenuBarColor = "palette"
    public static let existingInstallMenuBarColor = "mono"
    /// The first day of each week in the Days off calendar and This month, as a Calendar
    /// weekday (1 Sunday ... 7 Saturday). Sunday unless set.
    public var weekStart: Int = 1
    /// The regular days off each week, as Calendar weekdays, sorted. Saturday and Sunday
    /// unless set. Never all seven (that would leave no workdays).
    public var regularDaysOff: [Int] = [1, 7]

    /// The regular days off on a weekly limit, kept apart from the monthly ones: none unless
    /// chosen, since the week's limit also runs over the weekend.
    public var weeklyRegularDaysOff: [Int] = []
    /// True when the account has a weekly limit. Not saved: `SettingsStore.load` reads it from the
    /// last reading, so every part of Eevn uses the days off that go with the plan.
    public var onWeeklyPlan = false

    /// The regular days off in force for the account's plan.
    public var activeRegularDaysOff: [Int] {
        get { onWeeklyPlan ? weeklyRegularDaysOff : regularDaysOff }
        set { if onWeeklyPlan { weeklyRegularDaysOff = newValue } else { regularDaysOff = newValue } }
    }

    /// `activeRegularDaysOff` as the set the pace math uses (all seven falls back to the weekend).
    public var regularDaysOffSet: Set<Int> { WorkCalendar.validDaysOff(Set(activeRegularDaysOff)) }

    /// What the calendar calls a regular day off: "Weekend" for Saturday and Sunday.
    public var regularDayOffWord: String { regularDaysOffSet == WorkCalendar.weekend ? "Weekend" : "Regular day off" }

    /// One of the regular days off.
    public func isRegularDayOff(_ iso: String) -> Bool { WorkCalendar.isRegularDayOff(iso, regularDaysOffSet) }

    public init() {}

    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hours = try c.decodeIfPresent(WorkHours.self, forKey: .hours) ?? hours
        daysOff = try c.decodeIfPresent(DaysOff.self, forKey: .daysOff) ?? daysOff
        noWorkDaysFile = try c.decodeIfPresent(String.self, forKey: .noWorkDaysFile) ?? noWorkDaysFile
        capFallbackDollars = try c.decodeIfPresent(Double.self, forKey: .capFallbackDollars) ?? capFallbackDollars
        baseline = try c.decodeIfPresent(Baseline.self, forKey: .baseline)
        alertThresholds = try c.decodeIfPresent([Double].self, forKey: .alertThresholds) ?? alertThresholds
        if c.contains(.driftAlertWorkdays) {
            driftAlertWorkdays = try c.decodeIfPresent(Double.self, forKey: .driftAlertWorkdays)
        }
        autoRepace = try c.decodeIfPresent(Bool.self, forKey: .autoRepace) ?? autoRepace
        holidayCalendarID = try c.decodeIfPresent(String.self, forKey: .holidayCalendarID)
        lowAllowanceAlert = try c.decodeIfPresent(Bool.self, forKey: .lowAllowanceAlert) ?? lowAllowanceAlert
        dayOffKeywords = try c.decodeIfPresent([String].self, forKey: .dayOffKeywords) ?? dayOffKeywords
        daysOffCalendarIDs = try c.decodeIfPresent([String].self, forKey: .daysOffCalendarIDs)
        timeZoneID = try c.decodeIfPresent(String.self, forKey: .timeZoneID)
        openAtLogin = try c.decodeIfPresent(Bool.self, forKey: .openAtLogin)
        dayOffLabels = try c.decodeIfPresent([String: String].self, forKey: .dayOffLabels) ?? [:]
        palette = try c.decodeIfPresent(String.self, forKey: .palette)
        appIcon = try c.decodeIfPresent(String.self, forKey: .appIcon)
        menuBarMark = try c.decodeIfPresent(String.self, forKey: .menuBarMark)
        menuBarColor = try c.decodeIfPresent(String.self, forKey: .menuBarColor) ?? Settings.existingInstallMenuBarColor
        if let w = try c.decodeIfPresent(Int.self, forKey: .weekStart), (1...7).contains(w) { weekStart = w }
        if let d = try c.decodeIfPresent([Int].self, forKey: .regularDaysOff) {
            regularDaysOff = Array(WorkCalendar.validDaysOff(Set(d))).sorted()
        }
        if let d = try c.decodeIfPresent([Int].self, forKey: .weeklyRegularDaysOff), Set(d).count < 7 {
            weeklyRegularDaysOff = d.filter { (1...7).contains($0) }.sorted()
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(hours, forKey: .hours)
        try c.encode(daysOff, forKey: .daysOff)
        try c.encodeIfPresent(noWorkDaysFile, forKey: .noWorkDaysFile)
        try c.encode(capFallbackDollars, forKey: .capFallbackDollars)
        try c.encodeIfPresent(baseline, forKey: .baseline)
        try c.encode(alertThresholds, forKey: .alertThresholds)
        try c.encode(driftAlertWorkdays, forKey: .driftAlertWorkdays)
        try c.encode(autoRepace, forKey: .autoRepace)
        try c.encodeIfPresent(holidayCalendarID, forKey: .holidayCalendarID)
        try c.encode(lowAllowanceAlert, forKey: .lowAllowanceAlert)
        try c.encode(dayOffKeywords, forKey: .dayOffKeywords)
        try c.encodeIfPresent(daysOffCalendarIDs, forKey: .daysOffCalendarIDs)
        try c.encodeIfPresent(timeZoneID, forKey: .timeZoneID)
        try c.encodeIfPresent(openAtLogin, forKey: .openAtLogin)
        if !dayOffLabels.isEmpty { try c.encode(dayOffLabels, forKey: .dayOffLabels) }
        try c.encodeIfPresent(palette, forKey: .palette)
        try c.encodeIfPresent(appIcon, forKey: .appIcon)
        try c.encodeIfPresent(menuBarMark, forKey: .menuBarMark)
        try c.encodeIfPresent(menuBarColor, forKey: .menuBarColor)
        try c.encode(weekStart, forKey: .weekStart)
        try c.encode(regularDaysOff, forKey: .regularDaysOff)
        if !weeklyRegularDaysOff.isEmpty { try c.encode(weeklyRegularDaysOff, forKey: .weeklyRegularDaysOff) }
    }

    enum CodingKeys: String, CodingKey {
        case hours, daysOff, noWorkDaysFile, capFallbackDollars, baseline, alertThresholds, driftAlertWorkdays, autoRepace, holidayCalendarID, lowAllowanceAlert, dayOffKeywords, daysOffCalendarIDs, timeZoneID, openAtLogin, dayOffLabels
        case palette, appIcon, menuBarMark, menuBarColor
        case weekStart, regularDaysOff, weeklyRegularDaysOff
    }

    /// The chosen palette (the default for none or an unknown id).
    public var scheme: PaletteScheme { Palette.scheme(palette) }

    /// The work-hours time zone (the Mac's own unless set).
    public var timeZone: TimeZone { timeZoneID.flatMap(TimeZone.init(identifier:)) ?? TimeZone.current }

    public func importedDaysOff() -> Set<String> {
        guard let f = noWorkDaysFile, !f.isEmpty else { return [] }
        return DaysOff.importFile(URL(fileURLWithPath: (f as NSString).expandingTildeInPath))
    }

    /// Workdays: weekdays minus the no-work-days file, the days off from calendars
    /// (public holidays and keyword events, gathered by the engine) and days added by hand.
    /// "Work this day anyway" is `daysOff.removed`, which wins over every source.
    /// Half days: set by hand, or from a calendar event titled "half day" (`calendarHalf`).
    public func calendar(now: Date = Date(), holidays: Set<String> = [], calendarHalf: Set<String> = []) -> WorkCalendar {
        let r = daysOff.resolve(higher: holidays, file: importedDaysOff(), calendarHalf: calendarHalf,
                                regularDaysOff: regularDaysOffSet)
        return WorkCalendar(timeZone: timeZone, hours: hours, daysOff: r.off, halfDays: r.half,
                            regularDaysOff: regularDaysOffSet)
    }
}

/// holidays.json: public holidays the app read from the chosen calendar.
public struct HolidayCache: Codable, Equatable, Sendable {
    public var calendarID: String?
    public var calendarTitle: String?
    /// Date -> holiday name.
    public var days: [String: String]
    public var at: Date

    public init(calendarID: String?, calendarTitle: String?, days: [String: String], at: Date) {
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.days = days
        self.at = at
    }
}

public struct ChangeEntry: Codable, Sendable, Identifiable {
    public var id: String
    public var at: Date
    public var source: String
    public var change: String
    /// Settings as they were before this change; undo restores them.
    public var before: Settings?
    /// Set on an undo entry: the id of the change it reverted.
    public var undoes: String?

    public init(id: String = UUID().uuidString, at: Date, source: String, change: String,
                before: Settings? = nil, undoes: String? = nil) {
        self.id = id
        self.at = at
        self.source = source
        self.change = change
        self.before = before
        self.undoes = undoes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        at = try c.decode(Date.self, forKey: .at)
        source = try c.decode(String.self, forKey: .source)
        change = try c.decode(String.self, forKey: .change)
        before = try c.decodeIfPresent(Settings.self, forKey: .before)
        undoes = try c.decodeIfPresent(String.self, forKey: .undoes)
    }
}

/// All changes to settings go through `mutate`, which writes the change log.
public struct SettingsStore: Sendable {
    public let paths: Paths

    public init(paths: Paths = Paths()) { self.paths = paths }

    public func load() -> Settings {
        var s = JSON.read(Settings.self, from: paths.settings) ?? Settings()
        s.onWeeklyPlan = JSON.read(ReadingFile.self, from: paths.reading)?.reading?.isWeekly ?? false
        return s
    }

    @discardableResult
    public func mutate(source: String, change: String, _ body: (inout Settings) throws -> Void) throws -> Settings {
        let before = load()
        var s = before
        try body(&s)
        try JSON.write(s, to: paths.settings)
        try JSON.append(ChangeEntry(at: Date(), source: source, change: change, before: before), to: paths.changes)
        return s
    }

    public func changes() -> [ChangeEntry] {
        JSON.readLines(ChangeEntry.self, from: paths.changes)
    }

    /// The most recent change still in effect (undo works back through them one at a time).
    public func undoable() -> ChangeEntry? {
        let all = changes()
        let undone = Set(all.compactMap(\.undoes))
        return all.last { $0.undoes == nil && $0.before != nil && !undone.contains($0.id) }
    }

    @discardableResult
    public func undo(source: String) throws -> ChangeEntry {
        guard let target = undoable(), let before = target.before else {
            throw FetchError("Nothing to undo.")
        }
        let current = load()
        try JSON.write(before, to: paths.settings)
        let entry = ChangeEntry(at: Date(), source: source, change: "undo: \(target.change)", before: current, undoes: target.id)
        try JSON.append(entry, to: paths.changes)
        return target
    }
}
