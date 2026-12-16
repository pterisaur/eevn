import AppKit
import Darwin
import TaktiCore

/// Launch-time helpers for the shared build: one running copy, an offer to move into
/// Applications, and a note when the menu bar icon can't be seen. None of them run in test
/// runs (TAKTI_SMOKE=1), which start extra copies on purpose.
@MainActor
enum FirstLaunch {
    static var testRun: Bool { Env.all["TAKTI_SMOKE"] == "1" }

    // MARK: One running copy

    /// When another Takti is already running, asks it to show itself (the same "reopen" a
    /// second click in Finder sends) and returns true, so this copy quits instead of adding a
    /// second menu bar icon.
    static func handOffToRunningCopy() -> Bool {
        if testRun { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        guard let other = NSRunningApplication.runningApplications(withBundleIdentifier: Brand.bundleID)
            .first(where: { $0.processIdentifier != me && !$0.isTerminated }),
              let url = other.bundleURL else { return false }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in }
        return true
    }

    // MARK: Move to Applications

    private static let declinedKey = "moveToApplicationsDeclined"

    /// The app's own folder location; for a copy macOS is running from a temporary place
    /// (App Translocation, for a downloaded app opened where it was unzipped), the original.
    static func originalBundleURL() -> URL {
        let here = Bundle.main.bundleURL
        typealias IsTr = @convention(c) (CFURL, UnsafeMutablePointer<Bool>, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Bool
        typealias Orig = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard let lib = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let a = dlsym(lib, "SecTranslocateIsTranslocatedURL"),
              let b = dlsym(lib, "SecTranslocateCreateOriginalPathForURL") else { return here }
        var translocated = false
        guard unsafeBitCast(a, to: IsTr.self)(here as CFURL, &translocated, nil), translocated,
              let o = unsafeBitCast(b, to: Orig.self)(here as CFURL, nil)?.takeRetainedValue() else { return here }
        return o as URL
    }

    /// Offers once to move Takti into Applications (the common LetsMove pattern). Returns true
    /// when it moved Takti and is relaunching it from there, so this copy should quit.
    static func offerMoveToApplications() -> Bool {
        if testRun || UserDefaults.standard.bool(forKey: declinedKey) { return false }
        let src = originalBundleURL()
        if AppPlacement.isInApplications(src.path) { return false }
        let alert = NSAlert()
        alert.messageText = "Move \(Brand.name) to your Applications folder?"
        alert.informativeText = "\(Brand.name) is running from \(src.deletingLastPathComponent().path). From Applications it can open at login, and macOS won\u{2019}t run it from a temporary copy."
        alert.addButton(withTitle: "Move to Applications")
        alert.addButton(withTitle: "Not Now")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else {
            UserDefaults.standard.set(true, forKey: declinedKey)
            return false
        }
        let fm = FileManager.default
        let system = URL(fileURLWithPath: "/Applications")
        let folder = fm.isWritableFile(atPath: system.path) ? system
            : fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        let dest = folder.appendingPathComponent(src.lastPathComponent)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if fm.fileExists(atPath: dest.path) { try fm.trashItem(at: dest, resultingItemURL: nil) }
            do { try fm.moveItem(at: src, to: dest) } catch { try fm.copyItem(at: src, to: dest) }
            // Already opened with the person's OK; clearing the download flag on the moved copy
            // stops macOS running it from a temporary copy again (what LetsMove does too).
            clearQuarantine(dest)
        } catch {
            let fail = NSAlert()
            fail.messageText = "Couldn\u{2019}t move \(Brand.name)"
            fail.informativeText = "\(error.localizedDescription)\n\nDrag \(Brand.name) into Applications in Finder, then open it from there."
            fail.runModal()
            return false
        }
        relaunch(dest)
        return true
    }

    static func clearQuarantine(_ url: URL) {
        let name = "com.apple.quarantine"
        removexattr(url.path, name, XATTR_NOFOLLOW)
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { return }
        for case let f as URL in e { removexattr(f.path, name, XATTR_NOFOLLOW) }
    }

    /// Opens `url` once this process has exited.
    static func relaunch(_ url: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"", url.path]
        try? p.run()
    }

    // MARK: Hidden menu bar icon

    private static let hiddenNoteKey = "hiddenIconNoteShown"
    static let hiddenNote = "\(Brand.name) is running, but its menu bar icon is hidden. See \u{201C}Don\u{2019}t see the icon?\u{201D} in INSTALL.md."

    static func iconIsHidden(_ item: NSStatusItem) -> Bool {
        let screens = NSScreen.screens.map { s -> AppPlacement.Screen in
            var notch: ClosedRange<CGFloat>?
            if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, l.maxX < r.minX {
                notch = (s.frame.minX + l.maxX)...(s.frame.minX + r.minX)
            }
            return AppPlacement.Screen(frame: s.frame, notch: notch)
        }
        return AppPlacement.iconIsHidden(visible: item.isVisible, frame: item.button?.window?.frame, screens: screens)
    }

    /// A few seconds after launch (menu bar managers move new items right away), opens
    /// Settings once, ever, with a one-line note when the icon can't be seen.
    static func checkIconSoon(_ item: NSStatusItem, model: AppModel) {
        if testRun || UserDefaults.standard.bool(forKey: hiddenNoteKey) { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            guard iconIsHidden(item) else { return }
            UserDefaults.standard.set(true, forKey: hiddenNoteKey)
            model.hiddenIconNote = hiddenNote
            DetailsFront.show(model: model, tab: 2)
        }
    }
}
