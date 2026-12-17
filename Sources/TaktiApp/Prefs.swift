import Foundation
import TaktiCore

/// Where the app keeps its own small preferences (the "Logged cost" toggle, first-launch
/// notes, the legacy menu bar shape). Normal use reads and writes the app's own domain. Test
/// runs (TAKTI_SMOKE=1) use a separate suite that is emptied at launch, so a snapshot, smoke
/// or launch check never changes the owner's real preferences.
enum Prefs {
    static let testSuite = "com.pterisaur.takti.testruns"

    nonisolated(unsafe) static let defaults: UserDefaults = {
        guard Env.all["TAKTI_SMOKE"] == "1", let d = UserDefaults(suiteName: testSuite) else { return .standard }
        d.removePersistentDomain(forName: testSuite)
        return d
    }()
}
