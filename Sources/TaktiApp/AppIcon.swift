import AppKit
import TaktiCore

/// Settings > Appearance > App icon, applied to the running app. The icons are the SVGs that
/// design/icon-infinity/draw.py writes, copied into Contents/Resources/AppIcons by bundle.sh
/// (TAKTI_ICONS points at another folder, such as design/icon-infinity/out, for a build run
/// from the command line). The bundle's own AppIcon.icns is the default palette's icon; a
/// chosen icon, or "Match palette" with another palette or the dark appearance, is set on
/// NSApplication.applicationIconImage (which also redraws the Dock tile when one shows), and
/// set again at every launch, so it survives updates without touching the signed bundle.
@MainActor
enum AppIcon {
    /// The icon on screen now, by id, so a refresh that changes nothing redraws nothing.
    private(set) static var shown: String?

    static func folders() -> [URL] {
        var dirs: [URL] = []
        if let dev = Env.all["TAKTI_ICONS"] { dirs.append(URL(fileURLWithPath: dev)) }
        if let r = Bundle.main.resourceURL { dirs.append(r.appendingPathComponent("AppIcons")) }
        return dirs
    }

    static func file(_ name: String) -> URL? {
        folders().map { $0.appendingPathComponent(name) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The icon as an image: the small, solid drawing at 16 and 32 px, the full one above.
    static func image(_ c: AppIconChoice) -> NSImage? {
        guard let big = file(c.fileName()).flatMap(NSImage.init(contentsOf:)) else { return nil }
        let small = file(c.fileName(small: true)).flatMap(NSImage.init(contentsOf:)) ?? big
        let out = NSImage(size: NSSize(width: 512, height: 512))
        for px in [16, 32, 64, 128, 256, 512, 1024] {
            if let rep = render(px <= 32 ? small : big, px: px) { out.addRepresentation(rep) }
        }
        return out
    }

    static func render(_ svg: NSImage, px: Int) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: 512, height: 512)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        svg.draw(in: NSRect(x: 0, y: 0, width: 512, height: 512))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// Shows the icon the settings call for. Run at launch and whenever the settings or the
    /// system appearance change.
    static func apply(_ s: TaktiCore.Settings, dark: Bool, force: Bool = false) {
        // The bundle's own icon (Assets.car) follows Icon and widget style; nothing goes over it.
        if AppIconChoice.usesBundleIcon(saved: s.appIcon, palette: s.palette) {
            guard force || shown != "bundle" else { return }
            NSApp.applicationIconImage = nil
            NSApp.dockTile.display()
            shown = "bundle"
            setOnBundle(nil)
            return
        }
        // Anything else is a fixed image: a pick, or another palette's icon for the current
        // light or dark appearance (re-applied when it changes). It cannot follow Clear or Tinted.
        let c = AppIconChoice.resolve(saved: s.appIcon, palette: s.palette, darkAppearance: dark)
        guard force || c.id != shown, let img = image(c) else { return }
        NSApp.applicationIconImage = img
        NSApp.dockTile.display()
        shown = c.id
        setOnBundle(img)
    }

    /// Takti has no Dock tile, so the running app's icon alone is close to invisible. The icon
    /// is also set on the app itself (Finder, Applications, Launchpad), and cleared again when
    /// it matches the bundle's own icon. Skipped in test runs. Tested 2026-12-16 on a copy: a
    /// custom icon adds `Icon\r` and Finder info to the bundle root, so
    /// `codesign --verify --deep --strict` fails ("Finder information, or similar detritus
    /// not allowed"); the non-strict check passes, the app relaunches, and clearing the icon
    /// makes the strict check pass again. Builds are verified before any icon is set.
    static func setOnBundle(_ img: NSImage?) {
        guard Env.all["TAKTI_SMOKE"] != "1" || Env.all["TAKTI_BUNDLE_ICON"] == "1" else { return }
        let path = Bundle.main.bundlePath
        guard path.hasSuffix(".app") else { return }
        NSWorkspace.shared.setIcon(img, forFile: path, options: [])
    }
}
