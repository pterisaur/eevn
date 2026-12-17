import AppKit
import TaktiCore

/// Test aids for a launch check, test runs only (TAKTI_SMOKE=1 with TAKTI_HOME):
/// - TAKTI_OPEN_SETTINGS=<section> (general, pacing, budget, appearance; the older names
///   workHours, alerts, cap and connection open the pane that holds them) opens Details on that Settings section at launch.
/// - TAKTI_DOCK=1 shows the app in the Dock, so the Dock tile shows the app icon the
///   settings call for (Takti is a menu bar app and normally has no Dock tile).
/// - TAKTI_APPEARANCE=light or dark draws the app in that appearance.
@MainActor
enum LaunchCheck {
    nonisolated static var testRun: Bool { Env.all["TAKTI_SMOKE"] == "1" && !(Env.all["TAKTI_HOME"] ?? "").isEmpty }

    /// The Settings section to open first (General unless a test run asks for another).
    nonisolated static var settingsSection: SettingsSection {
        guard testRun, let raw = Env.all["TAKTI_OPEN_SETTINGS"], let s = SettingsSection.named(raw) else { return .general }
        return s
    }

    static func runIfRequested(_ model: AppModel) {
        guard testRun else { return }
        switch Env.all["TAKTI_APPEARANCE"] {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        if Env.all["TAKTI_APPEARANCE"] != nil { model.recompute() }
        if Env.all["TAKTI_DOCK"] == "1" {
            NSApp.setActivationPolicy(.regular)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                AppIcon.apply(model.settings, dark: dark, force: true)
            }
        }
        if Env.all["TAKTI_OPEN_SETTINGS"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { DetailsFront.show(model: model, tab: 2) }
        }
    }
}
