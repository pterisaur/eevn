import TaktiCore
import PaceCore
import ServiceManagement
import SwiftUI

/// Settings, as on the "Settings and days off" comps: grouped boxes; each setting has a
/// label, a one-line description, a typeable field with its unit and a stepper beside it.
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var s: TaktiCore.Settings { model.settings }

    /// The content background of Settings and every Details tab: the window color.
    static func contentBackground(dark: Bool) -> Color { WindowColors.window(dark) }

    /// "Denver" for America/Denver: the last part of the zone's name.
    static func zoneName(_ tz: TimeZone) -> String {
        (tz.identifier.split(separator: "/").last.map(String.init) ?? tz.identifier).replacingOccurrences(of: "_", with: " ")
    }

    @State private var installMessage: String? = Env.all["TAKTI_SMOKE"] == "1" && Env.all["TAKTI_SHOW_INSTALL"] == "1" ? CommandInstall.install() : nil
    @State private var changelogOpen = false
    @ObservedObject var route: SettingsRoute

    var section: SettingsSection { route.section }

    init(model: AppModel, route: SettingsRoute) {
        self.model = model
        self.route = route
    }

    /// A standalone pane (snapshots): its own route, not the window's.
    init(model: AppModel, section: SettingsSection = LaunchCheck.settingsSection) {
        self.init(model: model, route: SettingsRoute(section))
    }

    /// Above the content: the title bar's area plus 8 pt, in the content background, so rows
    /// never scroll under the centered title.
    static let titleStrip: CGFloat = 36

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(selection: $route.section)
                .frame(width: 180)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Color(hex: scheme == .dark ? 0x232323 : 0xEBEBEB))
            Divider()
            VStack(spacing: 0) {
                if section == .daysOff {
                    DaysOffView(model: model, topInset: Self.titleStrip)
                } else {
                    Self.contentBackground(dark: scheme == .dark).frame(height: Self.titleStrip)
                    ScrollView { pane }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Self.contentBackground(dark: scheme == .dark))
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 980, minHeight: 610)
        .environment(\.palette, model.settings.scheme)
        .navigationTitle(section.title)
        .sheet(isPresented: $changelogOpen) { ChangelogSheet(model: model) { changelogOpen = false } }
        // Permission can change in System Settings while Eevn runs.
        .task { await model.checkNotificationPermission() }
    }

    /// The selected section's boxes.
    var pane: some View {
            VStack(alignment: .leading, spacing: 24) {
                switch section {
                case .general:
                if let n = model.hiddenIconNote {
                    Text(n).font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                group("General") {
                    SettingRow("Open at login", "Starts Eevn in the menu bar when you log in to this Mac.") {
                        // Shows macOS's own login item state, not only the saved request.
                        Toggle("", isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) }))
                            .toggleStyle(CompSwitchStyle(name: "Open at login"))
                    }
                    if model.loginItem?.needsApproval == true {
                        HStack(spacing: 8) {
                            Text("macOS is waiting for you to allow Eevn in Login Items.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                                .controlSize(.small)
                        }
                    }
                    SettingRow("Command line and Claude Code", "Installs the eevn command and the Claude Code plugin (pace line, /pace, the apply-days-off skill).") {
                        Button(CommandInstall.isInstalled ? "Reinstall" : "Install") { installMessage = CommandInstall.install() }
                    }
                    if let m = installMessage {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(m).fixedSize(horizontal: false, vertical: true)
                            Text("Then, in Claude Code, run these one at a time:")
                            CommandBlock(commands: CommandInstall.claudeCommands)
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 12)
                    }
                }
                group("Connection") {
                    VStack(spacing: 6) {
                        if let plan = planRow { ConnectionRow("Plan", plan) }
                        ConnectionRow("Source", connection.source)
                            .help(Redact.addresses(model.status.diagnostics ?? ""))
                        ConnectionRow("Sign-in", connection.signIn)
                        ConnectionRow("Last request", connection.request)
                        if let e = model.status.lastError {
                            // No cap is a plain fact about the account, not an error.
                            let noCap = FirstRun.noCap(e)
                            Text(noCap ? "\(Brand.name) needs a Claude account with a monthly spend cap or a weekly limit."
                                : Redact.addresses(FirstRun.notice(lastError: e, attempted: true)))
                                .font(.system(size: 11)).foregroundStyle(noCap ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
                Button("Changelog\u{2026}") { changelogOpen = true }
                    .buttonStyle(HoverLinkStyle())
                    .font(.system(size: 12))
                case .pacing:
                group("Work hours (\(Self.zoneName(s.timeZone)) time)") {
                    SettingRow("Start of workday", "Today\u{2019}s allowance starts burning at this time.") {
                        EntryField(text: Fmt.hour(s.hours.start), width: 84, parse: Self.parseHour) { v in setHour(\.start, "start", v) }
                        stepper(s.hours.start, 0...23.5, 0.5) { setHour(\.start, "start", $0) }
                    }
                    SettingRow("End of workday", "By this time, today\u{2019}s allowance is fully used.") {
                        EntryField(text: Fmt.hour(s.hours.end), width: 84, parse: Self.parseHour) { v in setHour(\.end, "end", v) }
                        stepper(s.hours.end, 0.5...24, 0.5) { setHour(\.end, "end", $0) }
                    }
                }
                group("Work week") {
                    SettingRow("Week starts on", "The first column of the Days off calendar.") {
                        WeekStartPopup(day: s.weekStart) { d in
                            model.change("week starts on \(Weekdays.name(d))") { $0.weekStart = d }
                        }
                    }
                    SettingRow("Regular days off", weekly ? "These days are skipped. Holidays and days you add come on top." : "These days are never workdays. Holidays and days you add come on top.") {
                        DayToggles(off: Set(s.activeRegularDaysOff)) { days in
                            model.change("regular days off set to \(Weekdays.list(days))") { $0.activeRegularDaysOff = days }
                        }
                    }
                }
                group("Pacing") {
                    SettingRow("Auto re-pace", weekly ? "Spreads what\u{2019}s left over the remaining days at the end of each day, or as soon as you go over today\u{2019}s allowance. Hides the Re-pace button." : "Spreads what\u{2019}s left over the remaining workdays at the end of each day, or as soon as you go over today\u{2019}s budget. Hides the Re-pace button.") {
                        Toggle("", isOn: Binding(get: { s.autoRepace }, set: { on in
                            model.setAutoRepace(on)
                        }))
                        .toggleStyle(CompSwitchStyle(name: "Auto re-pace"))
                    }
                }
                // The weekly limit is the account's own; there is no amount to set.
                if !weekly { group("Cap") {
                    SettingRow("Monthly cap fallback", "Used only when the account reports spend but not its limit.") {
                        EntryField(text: Money.short(s.capFallbackDollars), width: 84, parse: { Double($0.filter { $0.isNumber || $0 == "." }) }) { setCap($0) }
                        unit("per month")
                        stepper(s.capFallbackDollars, 100...10000, 50) { setCap($0) }
                    }
                } }
                group("Alerts") {
                    if let n = model.notificationState, !n.allowsAlerts {
                        // Why alerts are silent, with the way to fix it.
                        HStack(spacing: 8) {
                            Text(n.state == "denied" ? "Notifications are off for Eevn, so alerts can\u{2019}t show."
                                 : n.state == "error" ? "macOS didn\u{2019}t let Eevn ask to show notifications, so alerts can\u{2019}t show."
                                 : "Eevn isn\u{2019}t allowed to show notifications yet, so alerts can\u{2019}t show.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .help(n.error ?? "")
                            Spacer(minLength: 8)
                            Button("Open Notifications") { AppModel.openNotificationSettings() }
                                .controlSize(.small)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                    SettingRow("First alert", "A notification when today\u{2019}s \(weekly ? "use" : "spend") reaches this share of today\u{2019}s allowance.") {
                        EntryField(text: "\(threshold(0))", width: 84, parse: { Double($0.filter(\.isNumber)) }) { setThreshold(0, "first alert", Int($0)) }
                        unit("% of today")
                        stepper(Double(threshold(0)), 50...95, 5) { setThreshold(0, "first alert", Int($0)) }
                    }
                    SettingRow("Second alert", "A second notification, usually at or past the full allowance.") {
                        EntryField(text: "\(threshold(1))", width: 84, parse: { Double($0.filter(\.isNumber)) }) { setThreshold(1, "second alert", Int($0)) }
                        unit("% of today")
                        stepper(Double(threshold(1)), 80...200, 10) { setThreshold(1, "second alert", Int($0)) }
                    }
                    SettingRow("Ahead-of-pace alert", "Notify when total \(weekly ? "use" : "spend") gets ahead of pace.") {
                        Toggle("", isOn: Binding(get: { s.driftAlertWorkdays != nil }, set: { on in
                            model.change(on ? "ahead-of-pace alert on" : "ahead-of-pace alert off") { $0.driftAlertWorkdays = on ? 1.0 : nil }
                        }))
                        .toggleStyle(CompSwitchStyle(name: "Ahead-of-pace alert"))
                    }
                    SettingRow("Alert when ahead by", "Measured in \(weekly ? "days of use" : "workdays of spending"). 1.0 means a full day ahead.") {
                        let w = s.driftAlertWorkdays ?? 1.0
                        EntryField(text: String(format: "%.1f", w), width: 84, parse: { Double($0) }) { setDrift($0) }
                        unit(weekly ? "days" : "workdays")
                        stepper(w, 0.5...5, 0.5) { setDrift($0) }
                    }
                    .disabled(s.driftAlertWorkdays == nil)
                    .opacity(s.driftAlertWorkdays == nil ? 0.5 : 1)
                    if s.autoRepace {
                        SettingRow("Low allowance alert", "Notify when auto re-pace drops the daily allowance below half the plan.") {
                            Toggle("", isOn: Binding(get: { s.lowAllowanceAlert }, set: { on in
                                model.change(on ? "low allowance alert on" : "low allowance alert off") { $0.lowAllowanceAlert = on }
                            }))
                            .toggleStyle(CompSwitchStyle(name: "Low allowance alert"))
                        }
                    }
                }
                case .daysOff:
                EmptyView()
                case .appearance:
                AppearancePane(model: model)
                }
                if let e = model.lastActionError {
                    Text(e).foregroundStyle(.red).font(.caption).padding(.top, 8)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 24)
            .frame(minWidth: 0)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 2)
            VStack(spacing: 0) {
                _VariadicView.Tree(DividedLayout()) { content() }
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(WindowColors.group(scheme == .dark)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: scheme == .dark ? 0x3A3A3C : 0xDCDCDC), lineWidth: 0.5))
        }
    }

    func unit(_ t: String) -> some View { Text(t).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize() }

    func stepper(_ value: Double, _ range: ClosedRange<Double>, _ step: Double, _ set: @escaping (Double) -> Void) -> some View {
        Stepper("", value: Binding(get: { value }, set: { set(min(max($0, range.lowerBound), range.upperBound)) }), in: range, step: step)
            .labelsHidden()
    }

    // MARK: Values

    func threshold(_ i: Int) -> Int { Int((((i == 0 ? s.alertThresholds.first : s.alertThresholds.last) ?? 1) * 100).rounded()) }

    func setThreshold(_ i: Int, _ name: String, _ v: Int) {
        var t = s.alertThresholds.count >= 2 ? s.alertThresholds : [0.8, 1.0]
        t[i == 0 ? 0 : t.count - 1] = Double(v) / 100
        model.change("\(name) set to \(v)%") { $0.alertThresholds = t.sorted() }
    }

    func setHour(_ kp: WritableKeyPath<WorkHours, Double>, _ name: String, _ v: Double) {
        var h = s.hours
        h[keyPath: kp] = (v * 2).rounded() / 2
        guard h.isValid else { return }
        model.change("work hours \(name) set to \(Fmt.hour(h[keyPath: kp]))") { $0.hours = h }
    }

    func setDrift(_ v: Double) {
        let w = min(max((v * 10).rounded() / 10, 0.5), 5)
        model.change("ahead-of-pace alert at \(String(format: "%.1f", w)) \(weekly ? "days" : "workdays")") { $0.driftAlertWorkdays = w }
    }

    func setCap(_ v: Double) {
        let c = min(max(v.rounded(), 100), 10000)
        model.change("cap fallback set to \(Money.full(c))") { $0.capFallbackDollars = c }
    }

    /// "8", "8:30", "8:30 pm", "17:00" -> hours.
    static func parseHour(_ text: String) -> Double? {
        let t = text.lowercased().trimmingCharacters(in: .whitespaces)
        let pm = t.contains("p"), am = t.contains("a")
        let nums = t.split(whereSeparator: { !$0.isNumber }).compactMap { Double($0) }
        guard var h = nums.first, h <= 24 else { return nil }
        let m = nums.count > 1 ? nums[1] : 0
        if pm, h < 12 { h += 12 }
        if am, h == 12 { h = 0 }
        return h + m / 60
    }

    // MARK: Connection

    var weekly: Bool { s.onWeeklyPlan }

    /// "Max 20x \u{2022} weekly limit": read from the account, never chosen here.
    var planRow: String? {
        guard let r = model.status.reading else { return nil }
        let kind = r.plan == .weekly ? "weekly limit" : "monthly cap"
        return r.planName.map { "\($0) \u{2022} \(kind)" } ?? kind.capitalizedFirst
    }

    var connection: (source: String, signIn: String, request: String) {
        let d = model.status.diagnostics ?? ""
        func match(_ pattern: String) -> String? {
            guard let r = d.range(of: pattern, options: .regularExpression) else { return nil }
            return String(d[r])
        }
        // Only when it was saved, as in the comp; the rest of the fetch details go in the tooltip.
        let origin = match("saved [A-Z][a-z]{2} [0-9]{1,2}(, [0-9]{1,2}:[0-9]{2} ?[AP]M)?")
        // Claude Code renews its own sign-in whenever it runs; Eevn only warns when the
        // sign-in has actually expired and the readings have gone stale because of it.
        let expired = d.contains("expired, not sent") && model.status.stale
        let signIn = expired ? "Expired, so readings are stale. Run Claude Code once to renew it."
            : "Claude Code\u{2019}s sign-in, renewed when Claude Code runs"
        let http = match("HTTP [0-9]{3}")
        let src: String
        if let r = model.status.reading {
            let label = Reading.sourceLabel(r.source).capitalizedFirst
            src = r.source == "oauth" ? "Account (Claude Code sign-in\(origin.map { ", \($0)" } ?? ""))" : label
        } else {
            src = FirstRun.noCap(model.status.lastError) ? "No spend cap or weekly limit on this account" : "No reading yet"
        }
        let age = model.status.display.reading
        let request = [http ?? (d.contains("unreachable") ? "Unreachable" : nil), age == "Never" ? nil : age]
            .compactMap { $0 }.joined(separator: " \u{2022} ")
        return (src, signIn, request.isEmpty ? "\u{2013}" : request)
    }
}

/// A setting: label and one-line description on the left, controls on the right.
/// Commands to run elsewhere: one per line, each with its own Copy button (Claude Code runs
/// one slash command at a time).
struct CommandBlock: View {
    let commands: [String]
    @State private var copied: String?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(commands, id: \.self) { c in
                if c != commands.first { Divider() }
                HStack(spacing: 8) {
                    Text(c).font(.system(size: 11, design: .monospaced)).foregroundStyle(.primary)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(copied == c ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(c, forType: .string)
                        copied = c
                    }
                    .controlSize(.small)
                    .accessibilityLabel("Copy \(c)")
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
            }
        }
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
    }
}

struct SettingRow<Trailing: View>: View {
    let title: String
    let detail: String
    let trailing: Trailing

    init(_ title: String, _ detail: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.detail = detail
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) { trailing }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 53)
        .accessibilityElement(children: .contain)
    }
}

struct ConnectionRow: View {
    let label: String
    let value: String
    init(_ label: String, _ value: String) { self.label = label; self.value = value }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .combine)
    }
}

/// A right-aligned text field that commits on Return or when it loses focus, and shows
/// the saved value again when the input can't be read.
struct EntryField: View {
    let text: String
    let width: CGFloat
    let parse: (String) -> Double?
    let commit: (Double) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $draft)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .font(.system(size: 13).monospacedDigit())
            .frame(width: width)
            .focused($focused)
            .onAppear { draft = text }
            .onChange(of: text) { _, v in if !focused { draft = v } }
            .onChange(of: focused) { _, f in if !f { save() } }
            .onSubmit { save() }
    }

    func save() {
        if let v = parse(draft) { commit(v) }
        draft = text
    }
}

/// The comps' switch: 32 by 18 pt, dark when on in light mode and light when on in dark mode.
struct CompSwitchStyle: ToggleStyle {
    /// Names the switch for TAKTI_SNAPSHOT_HOVER_ID (snapshots only).
    var hoverID: String? = nil
    let name: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let dark = scheme == .dark
        let on = configuration.isOn
        return Button { configuration.isOn.toggle() } label: {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule().fill(on ? Color(hex: dark ? 0xE8E3E0 : 0x3A3A3C) : Color.primary.opacity(dark ? 0.22 : 0.14))
                Circle().fill(on ? Color(hex: dark ? 0x262626 : 0xF5F5F5) : Color(hex: dark ? 0x8E8E93 : 0xFFFFFF))
                    .shadow(color: .black.opacity(on ? 0 : 0.15), radius: 0.5, y: 0.5)
                    .frame(width: 14, height: 14).padding(2)
            }
            .frame(width: 32, height: 18)
            .hoverFill(Capsule(), filled: on, id: hoverID)
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityLabel(name)
    }
}

/// Puts a hairline between the rows of a settings box.
struct DividedLayout: _VariadicView_MultiViewRoot {
    @ViewBuilder
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        ForEach(children) { child in
            child
            if child.id != last { Divider().padding(.leading, 14) }
        }
    }
}
