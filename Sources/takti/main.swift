import Foundation
import TaktiCore
import PaceCore

let usage = """
\(Brand.cliName) \(Brand.version): paces a Claude Enterprise monthly cap or a Claude weekly limit.

Usage:
  \(Brand.cliName) status [--json]          Today's allowance, what's left, and pace
  \(Brand.cliName) refresh                  Ask the app to fetch now, then print status
  \(Brand.cliName) repace                   Spread what's left evenly over the remaining workdays
  \(Brand.cliName) repace undo              Go back to the plan before the last re-pace
  \(Brand.cliName) autorepace on|off        Re-pace at the end of each workday, or when today goes over
  \(Brand.cliName) days-off add DATE|FROM..TO [--label TEXT] [--half | --worked] [--dry-run]
                                    Mark weekdays off (--half: off from the middle of work hours,
                                    counted as half a workday; --worked: worked anyway)
  \(Brand.cliName) days-off remove DATE|FROM..TO [--dry-run]
                                    Make days workdays again
  \(Brand.cliName) days-off list [--from DATE] [--to DATE] [--json]
                                    Weekday days off with label and source (default: this month and next)
  \(Brand.cliName) days-off import FILE [--match TEXT]  Days off from an .ics (all-day events) or no-work-days.json
                                    ("dayoff" works as another name for days-off)
  \(Brand.cliName) settings get [KEY] [--json]   Every setting, or one
  \(Brand.cliName) settings set KEY VALUE [--dry-run]
  \(Brand.cliName) settings keys               The settings and the values each takes
  \(Brand.cliName) feeds list [--json]         Calendars by URL, with last sync and last error
  \(Brand.cliName) feeds add NAME --use daysoff|holidays
                                    Test runs only; add calendars by URL in the app (Days off)
  \(Brand.cliName) feeds remove NAME
  \(Brand.cliName) feeds sync [NAME]           Read the calendars by URL now
  \(Brand.cliName) undo                     Undo the most recent setting change
  \(Brand.cliName) hours START END          Workday hours, e.g. 8 17 or 8:30 17
  \(Brand.cliName) log                      Recent setting changes and who made them
  \(Brand.cliName) line [--short]           The chat line, one row (--short: the text only)
  \(Brand.cliName) statusline [--light|--dark]  The terminal status line, in true color (default:
                                    the terminal's background from COLORFGBG, else dark)
  \(Brand.cliName) hook start|prompt        Claude Code hook JSON carrying the chat line
  \(Brand.cliName) alerts test [NAME]       Show an alert as a real notification, titled "(test)", with
                                    numbers from the current reading. NAME: over, low, first,
                                    second or ahead; none shows all five. Shown whatever the alert
                                    settings say; changes no setting, data or once-a-day limit.
                                    (Alert settings: first-alert 50 to 95, second-alert 80 to 200
                                    percent of today's allowance; see `settings keys`.)

Options:
  --source NAME   Who is making the change, for the log (default: $EEVN_SOURCE or "cli")
"""

if URL(fileURLWithPath: CommandLine.arguments[0]).lastPathComponent == Brand.formerCLIName {
    FileHandle.standardError.write(Data("\(Brand.formerCLIName) is now \(Brand.cliName)\n".utf8))
}

var args = Array(CommandLine.arguments.dropFirst())
var source = Env.all["EEVN_SOURCE"] ?? Env.all["TAKTI_SOURCE"] ?? "cli"
if let i = args.firstIndex(of: "--source"), i + 1 < args.count {
    source = args[i + 1]
    args.removeSubrange(i...(i + 1))
}
func flag(_ f: String) -> Bool {
    guard let i = args.firstIndex(of: f) else { return false }
    args.remove(at: i)
    return true
}
let json = flag("--json")
let short = flag("--short")
/// The status line's palette: --light or --dark, else the terminal's background from
/// COLORFGBG ("15;0" is light text on a dark background), else dark.
let light: Bool = {
    if flag("--light") { return true }
    if flag("--dark") { return false }
    return StatusLineTheme.isLight(colorfgbg: ProcessInfo.processInfo.environment["COLORFGBG"]) ?? false
}()
let dryRun = flag("--dry-run")
let worked = flag("--worked")
let half = flag("--half")
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}
let label = option("--label")
let use = option("--use")
let fromDate = option("--from")
let toDate = option("--to")

let engine = Engine()

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(Data((msg + "\n").utf8))
    exit(1)
}

func printJSON<T: Encodable>(_ v: T) {
    let data = (try? JSON.encoder.encode(v)) ?? Data()
    print(String(decoding: data, as: UTF8.self))
}

func printStatus(_ s: Status) {
    if json { printJSON(s); return }
    let d = s.display
    guard let r = s.reading else {
        print("No reading yet. " + (s.lastError == nil ? "Is \(Brand.name).app running?" : FirstRun.notice(lastError: s.lastError, attempted: true)))
        return
    }
    print(([d.headline] + d.paceLines + d.noteLines).joined(separator: " \u{2022} "))
    if !d.todayLabel.isEmpty { print(d.todayLabel) }
    print(d.caption)
    print((d.rows ?? []).filter { $0.label != "Reading" }.map { "\($0.label) \($0.value)" }.joined(separator: " \u{2022} "))
    print("Reading \(d.reading) from \(Reading.sourceLabel(r.source))\(s.stale ? " (stale)" : "")")
    if let n = d.notice { print(n) }
    if let l = s.loggedLine { print(l) }
    if s.plan?.isWeekly == true {
        if s.today?.spentBasis == .spreadOverWorkHours { print("Note: no reading near midnight, so today's use is spread from the readings around it.") }
    } else if let t = s.today, t.spentBasis != .history { print("Note: today's spend is estimated (\(t.spentBasis.rawValue)) until a full day of history exists.") }
    if let n = r.note { print("Note: \(n)") }
    if let e = s.lastError { print("Last error: \(e)") }
}

/// The chat line and its one row. Chat lines say "Claude budget" or "Claude limit", never the app name.
func chatLine(_ s: Status) -> String {
    guard !short else { return s.line }
    return ChatLine.oneLine(text: s.line, row: s.row)
}

func pastSpends(_ s: Status) -> [Double] {
    guard let p = s.plan else { return [] }
    return ChatLine.pastSpends(plan: p, series: engine.series())
}

func change(_ desc: String, _ body: (inout Settings) throws -> Void) {
    do {
        try engine.settingsStore.mutate(source: source, change: desc, body)
        Signals.post(Signals.settingsChanged)
        print("OK: \(desc) (logged as \(source))")
    } catch { fail("Failed: \(error)") }
}

func parseHour(_ s: String) -> Double? {
    let p = s.split(separator: ":")
    guard let first = p.first, let h = Double(first) else { return nil }
    let m = p.count > 1 ? (Double(p[1]) ?? 0) : 0
    return h + m / 60
}

switch args.first {
case "status", nil:
    printStatus(engine.status())
case "refresh":
    let before = engine.readingFile().fetch.lastAttemptAt
    Signals.post(Signals.refresh)
    var waited = 0.0
    while waited < 20, engine.readingFile().fetch.lastAttemptAt == before {
        try? await Task.sleep(nanoseconds: 500_000_000)
        waited += 0.5
    }
    if engine.readingFile().fetch.lastAttemptAt == before {
        FileHandle.standardError.write(Data("The app did not answer within 20 seconds; is \(Brand.name).app running? Showing the last reading.\n".utf8))
    }
    printStatus(engine.status())
case "repace":
    if args.dropFirst().first == "undo" {
        do {
            let b = try engine.undoRepace(source: source)
            Signals.post(Signals.settingsChanged)
            print("OK: plan restored\(b.map { " to the re-pace of \($0.date)" } ?? " to the \(engine.readingFile().reading?.isWeekly == true ? "week" : "month")'s even share") (logged as \(source))")
        } catch { fail("Failed: \(error)") }
        break
    }
    do {
        try engine.repace(source: source)
        Signals.post(Signals.settingsChanged)
        let s = engine.status()
        print("OK: \(engine.settingsStore.changes().last?.change ?? "re-paced") (logged as \(source))")
        print(s.line)
    } catch { fail("Failed: \(error)") }
case "autorepace":
    switch args.dropFirst().first {
    case "on", "off":
        do {
            let what = try engine.setAutoRepace(args[1] == "on", source: source)
            Signals.post(Signals.settingsChanged)
            print("OK: \(what) (logged as \(source))")
        } catch { fail("Failed: \(error)") }
    default: fail(usage)
    }
case "days-off", "dayoff":
    let sub = args.dropFirst().first
    if sub == "list" {
        let st = engine.settingsStore.load()
        let cal = engine.calendar()
        var c = Calendar(identifier: .gregorian)
        c.timeZone = cal.timeZone
        let now = Clock.now()
        let comps = c.dateComponents([.year, .month], from: now)
        let first = WorkCalendar.iso(comps.year!, comps.month!, 1)
        let nextNext = c.date(byAdding: .month, value: 2, to: c.date(from: comps)!)!
        let end = c.date(byAdding: .day, value: -1, to: nextNext)!
        let e = c.dateComponents([.year, .month, .day], from: end)
        let from = fromDate ?? first
        let through = toDate ?? WorkCalendar.iso(e.year!, e.month!, e.day!)
        guard DaysOff.isISODate(from), DaysOff.isISODate(through) else { fail("Dates are YYYY-MM-DD.") }
        let entries = DaysOffControl.list(engine: engine, settings: st, from: from, through: through)
        if json { printJSON(entries); break }
        print(entries.isEmpty ? "No weekday days off from \(from) to \(through)." :
            entries.map { "\($0.date)  \($0.half ? "half   " : $0.off ? "off    " : "working")  \($0.label)  [\($0.source)]" }.joined(separator: "\n"))
        break
    }
    if sub == "import", args.count >= 3 {
        let path = (args[2] as NSString).expandingTildeInPath
        var match: String?
        if let i = args.firstIndex(of: "--match"), i + 1 < args.count { match = args[i + 1] }
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("Could not read \(path)") }
        let days = path.hasSuffix(".json") ? DaysOff.importFile(URL(fileURLWithPath: path)) : ICSImport.days(from: text, matching: match)
        guard !days.isEmpty else { fail("No all-day events found\(match.map { " matching \"\($0)\"" } ?? "").") }
        change("imported \(days.count) days off from \((path as NSString).lastPathComponent)") { s in days.forEach { s.daysOff.add($0) } }
        break
    }
    guard args.count == 3, let spec = args.last, sub == "add" || sub == "remove" else { fail(usage) }
    do {
        let current = engine.settingsStore.load()
        let plan = sub == "add"
            ? try DaysOffControl.add(spec, label: label, worked: worked, half: half, to: current)
            : try DaysOffControl.remove(spec, from: current)
        if !plan.weekends.isEmpty { print("Skipped regular days off (never workdays): \(plan.weekends.joined(separator: ", "))") }
        if dryRun {
            print("Dry run, nothing saved. Would log: \(plan.description)")
            print("Dates: \(plan.dates.joined(separator: ", "))")
            break
        }
        change(plan.description) { $0 = plan.settings }
        if sub == "remove" {
            let now = engine.settingsStore.load()
            for d in plan.dates {
                guard let w = engine.dayWinner(d, settings: now), w.isOff else { continue }
                print("Still off: \(d), \(w.label). To work it anyway: \(Brand.cliName) days-off add \(d) --worked")
            }
        }
    } catch { fail("\(error)") }
case "settings":
    let ctx = engine.settingsContext()
    let current = engine.settingsStore.load()
    switch args.dropFirst().first {
    case "get", nil:
        if args.count >= 3 {
            guard let k = SettingsControl.key(args[2]) else { fail("No setting called \(args[2]). Run \(Brand.cliName) settings keys.") }
            let v = k.get(current, ctx)
            json ? printJSON([k.name: v]) : print(v)
        } else {
            let all = SettingsControl.values(current, ctx)
            if json {
                printJSON(Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0.value) }))
            } else {
                let w = all.map(\.key.count).max() ?? 0
                all.forEach { print($0.key.padding(toLength: w, withPad: " ", startingAt: 0) + "  " + $0.value) }
            }
        }
    case "set":
        guard args.count >= 4 else { fail("Usage: \(Brand.cliName) settings set KEY VALUE") }
        let value = args[3...].joined(separator: " ")
        do {
            if dryRun {
                let (_, desc) = try SettingsControl.applying(args[2], value, to: current, ctx)
                print("Dry run, nothing saved. Would log: \(desc)")
                break
            }
            let (next, desc) = try SettingsControl.applying(args[2], value, to: current, ctx)
            if next.autoRepace != current.autoRepace {
                // Turning auto re-pace on re-paces once, at once.
                let what = try engine.setAutoRepace(next.autoRepace, source: source)
                Signals.post(Signals.settingsChanged)
                print("OK: \(what) (logged as \(source))")
                break
            }
            change(desc) { $0 = next }
        } catch { fail("\(error)") }
    case "keys":
        SettingsControl.keys.forEach { print("\($0.name): \($0.values)") }
    default:
        fail(usage)
    }
case "feeds":
    let store = FeedStore(paths: engine.paths, secrets: FeedSecrets.forCommandLine(paths: engine.paths))
    func named(_ n: String) -> CalendarFeed {
        guard let f = store.load().first(where: { $0.name.caseInsensitiveCompare(n) == .orderedSame || $0.id == n }) else {
            fail("No calendar by URL called \(n). Run \(Brand.cliName) feeds list.")
        }
        return f
    }
    switch args.dropFirst().first {
    case "list", nil:
        let feeds = store.load()
        if json {
            let rows: [[String: String]] = feeds.map { f in
                ["name": f.name, "id": f.id, "use": f.role == .holidays ? "holidays" : "daysoff", "enabled": f.enabled ? "on" : "off",
                 "lastSync": f.lastSyncAt.map { ISO8601DateFormatter().string(from: $0) } ?? "never",
                 "daysFound": "\(f.weekdaysFound(regularDaysOff: engine.settingsStore.load().regularDaysOffSet))", "lastError": f.lastError ?? ""]
            }
            printJSON(rows)
            break
        }
        if feeds.isEmpty { print("No calendars by URL. Add one with: \(Brand.cliName) feeds add NAME --use daysoff|holidays") }
        for f in feeds {
            let sync = f.lastSyncAt.map { "synced \(Fmt.age(Clock.now().timeIntervalSince($0)))" } ?? "never synced"
            print("\(f.name)  [\(f.role == .holidays ? "public holidays" : "days off")\(f.enabled ? "" : ", off")]  \(sync), \(f.weekdaysFound(regularDaysOff: engine.settingsStore.load().regularDaysOffSet)) days found\(f.lastError.map { ". Last try failed: \($0)" } ?? "")")
        }
    case "add":
        guard args.count >= 3 else { fail("Usage: \(Brand.cliName) feeds add NAME --use daysoff|holidays (the address comes from stdin)") }
        let name = args[2...].joined(separator: " ")
        guard let use, let role: CalendarFeed.Role = use == "daysoff" ? .daysOff : use == "holidays" ? .holidays : nil else {
            fail("Say what the calendar is for: --use daysoff or --use holidays.")
        }
        if isatty(0) == 1 { FileHandle.standardError.write(Data("Paste the iCal address, then press Return:\n".utf8)) }
        let address = (readLine(strippingNewline: true) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { fail("No address on stdin. Pipe it in, for example: pbpaste | \(Brand.cliName) feeds add NAME --use \(use)") }
        do {
            let f = try store.add(name: name, address: address, role: role)
            change("calendar added by URL: \(f.name) (\(role == .holidays ? "public holidays" : "days off"))") {
                if role == .holidays { $0.holidayCalendarID = "feed:\(f.id)" }
            }
            print("The address is in the keychain. Eevn reads the calendar within a minute if it is running, or run: \(Brand.cliName) feeds sync \"\(f.name)\"")
        } catch { fail(Redact.addresses(String(describing: error))) }
    case "remove":
        guard args.count >= 3 else { fail("Usage: \(Brand.cliName) feeds remove NAME") }
        let f = named(args[2...].joined(separator: " "))
        store.remove(f.id)
        change("calendar by URL removed: \(f.name)") {
            if $0.holidayCalendarID == "feed:\(f.id)" { $0.holidayCalendarID = nil }
        }
    case "sync":
        let feeds = args.count >= 3 ? [named(args[2...].joined(separator: " "))] : store.load()
        if FeedSecrets.commandLineSyncsItself {
            let keywords = engine.settingsStore.load().dayOffKeywords
            for f in feeds { await FeedSync.sync(f, store: store, keywords: keywords, now: Clock.now()) }
        } else {
            // Only the app reads the addresses (from its own keychain items), so it syncs.
            let before = Dictionary(uniqueKeysWithValues: feeds.map { ($0.id, $0.lastAttemptAt) })
            Signals.post(Signals.feedSync, object: args.count >= 3 ? feeds.first?.id : nil)
            var waited = 0.0
            while waited < 30, store.load().contains(where: { f in before[f.id] != nil && f.lastAttemptAt == before[f.id] ?? nil }) {
                try? await Task.sleep(nanoseconds: 500_000_000)
                waited += 0.5
            }
            if waited >= 30 { FileHandle.standardError.write(Data("\(Brand.name) did not finish syncing within 30 seconds. Is it running?\n".utf8)) }
        }
        for f in feeds {
            let r = store.load().first { $0.id == f.id }
            print("\(f.name): \(r?.lastError.map { "failed: \($0)" } ?? "\(r?.weekdaysFound(regularDaysOff: engine.settingsStore.load().regularDaysOffSet) ?? 0) days found")")
        }
        Signals.post(Signals.settingsChanged)
    default:
        fail(usage)
    }
case "hours":
    guard args.count == 3, let a = parseHour(args[1]), let b = parseHour(args[2]) else { fail(usage) }
    let h = WorkHours(start: a, end: b)
    guard h.isValid else { fail("Start must be before end, within 0 to 24.") }
    change("workday hours set to \(args[1]) to \(args[2])") { $0.hours = h }
case "log":
    let f = ISO8601DateFormatter()
    let all = engine.settingsStore.changes()
    let undone = Set(all.compactMap(\.undoes))
    for c in all.suffix(20) {
        print("\(f.string(from: c.at))  \(c.source)  \(c.change)\(undone.contains(c.id) ? "  (undone)" : "")")
    }
case "undo":
    do {
        let t = try engine.settingsStore.undo(source: source)
        Signals.post(Signals.settingsChanged)
        print("OK: undid \"\(t.change)\" (logged as \(source))")
    } catch { fail("\(error)") }
case "line":
    let l = chatLine(engine.status(write: false))
    print(isatty(1) == 1 ? ChatLine.terminalForm(l) : l)
case "statusline":
    let s = engine.status(write: false)
    if let p = s.plan {
        print(ChatLine.statusLine(text: s.line, plan: p, pastSpends: pastSpends(s), dark: !light,
                                  scheme: engine.settingsStore.load().scheme))
    } else {
        print(ChatLine.monospaced(s.line))
    }
case "hook":
    // Claude Code hook output: the chat line as additional context for the session.
    let event = args.dropFirst().first == "prompt" ? "UserPromptSubmit" : "SessionStart"
    let st = engine.status(write: false)
    let lead = event == "SessionStart"
        ? "Start your first reply with this line exactly as written, on its own line, with no label or other text before it and nothing changed: "
        : ""
    let out: [String: Any] = ["hookSpecificOutput": ["hookEventName": event, "additionalContext": lead + chatLine(st)]]
    let data = try! JSONSerialization.data(withJSONObject: out, options: [.withoutEscapingSlashes])
    print(String(decoding: data, as: UTF8.self))
case "alerts":
    guard args.dropFirst().first == "test" else { fail(usage) }
    let name = args.dropFirst(2).first(where: { !$0.hasPrefix("--") })
    guard let kinds = AlertTest.parse(name) else { fail("unknown alert \"\(name ?? "")\"; use one of: \(AlertTest.names)") }
    // First what the real alerts would do now, and why any would be skipped.
    let st = engine.status(write: false)
    let set = engine.settingsStore.load()
    let fired = st.today.map { engine.firedToday(date: $0.date) } ?? []
    print("Notifications: \(st.notifications?.summary ?? "not checked yet (\(Brand.name) records this when it starts)")")
    print("The real alerts right now:")
    for k in kinds {
        let why = AlertTest.skipReason(k, status: st, settings: set, fired: fired)
        print("  \(k.rawValue): \(why.map { "skipped, \($0)" } ?? "would show")")
    }
    // Notifications come from the app, so the app posts them and answers.
    var answer: String?
    let obs = DistributedNotificationCenter.default().addObserver(forName: AlertTest.reply, object: nil, queue: nil) { n in
        answer = n.object as? String ?? ""
    }
    DistributedNotificationCenter.default().postNotificationName(
        AlertTest.request, object: name?.lowercased(), userInfo: nil, deliverImmediately: true)
    let until = Date().addingTimeInterval(5)
    while answer == nil, Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
    DistributedNotificationCenter.default().removeObserver(obs)
    let reply = answer?.split(separator: " ").first.map(String.init)
    switch reply.flatMap(AlertTest.Reply.init(rawValue:)) {
    case .posted?:
        print("OK: showed \(kinds.map(\.rawValue).joined(separator: ", ")) as test notifications")
    case .denied?:
        fail("notifications are turned off for \(Brand.name). Allow them in \(AlertTest.whereToAllow).")
    case .notDetermined?:
        fail("\(Brand.name) has not been allowed to show notifications yet. Allow them in \(AlertTest.whereToAllow).")
    case nil:
        fail("\(Brand.name) did not answer. Open \(Brand.name) (it shows the notifications), then run this again.")
    }
case "help", "-h", "--help":
    print(usage)
default:
    fail(usage)
}
