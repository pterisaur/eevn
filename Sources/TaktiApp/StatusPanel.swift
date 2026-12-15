import AppKit
import Combine
import SwiftUI
import TaktiCore

/// The menu bar panel: a borderless, non-activating panel drawn by Takti, so it has the comp's
/// 12 pt corners, its own soft shadow, and no edge at all. The window is larger than the
/// content by the shadow's room (PanelChrome margins); the content sits inset in it.
final class TaktiPanel: NSPanel {
    let host: NSHostingView<AnyView>
    let clip = NSView()
    let shadowView = NSView()
    let material = NSVisualEffectView()
    var onEscape: () -> Void = {}

    init(content: AnyView) {
        host = NSHostingView(rootView: content)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        animationBehavior = .utilityWindow

        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor
        root.setAccessibilityRole(.popover)
        root.setAccessibilityLabel(Brand.name)
        contentView = root

        // The shadow: a path only, no fill and no border. Set through NSView.shadow, because
        // AppKit resets shadow values set straight on a layer it manages.
        shadowView.wantsLayer = true
        let s = NSShadow()
        s.shadowColor = NSColor.black.withAlphaComponent(CGFloat(PanelChrome.shadowOpacity))
        s.shadowBlurRadius = PanelChrome.shadowRadius
        s.shadowOffset = NSSize(width: 0, height: -PanelChrome.shadowOffsetY)
        shadowView.shadow = s
        if let l = shadowView.layer {
            l.backgroundColor = NSColor.clear.cgColor
            l.borderWidth = PanelChrome.borderWidth
        }
        root.addSubview(shadowView)

        // The content, clipped to the 12 pt corners. The popover's own background paints over
        // the system popover material, which shows only while the content first lays out.
        clip.wantsLayer = true
        if let l = clip.layer {
            l.cornerRadius = PanelChrome.cornerRadius
            l.cornerCurve = .continuous
            l.masksToBounds = true
            l.borderWidth = PanelChrome.borderWidth
        }
        material.material = .popover
        material.state = .active
        material.blendingMode = .behindWindow
        clip.addSubview(material)
        host.sizingOptions = []
        clip.addSubview(host)
        root.addSubview(clip)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape() }

    /// The last content height that was measured, for when the hidden panel's content
    /// measures as nothing (it can, after the panel was ordered out).
    private(set) var lastHeight: CGFloat = 0

    /// The content's height now: measured if the content gives one, otherwise the last one.
    func contentHeight() -> CGFloat {
        host.layoutSubtreeIfNeeded()
        let h = host.fittingSize.height
        return h > 1 ? h : lastHeight
    }

    /// Lays the pieces out for a content height.
    func layoutContent(height: CGFloat) {
        if height > 1 { lastHeight = height }
        let c = PanelGeometry.contentInWindow(windowSize: frame.size)
        let inner = CGRect(x: c.minX, y: c.minY, width: c.width, height: height)
        clip.frame = inner
        material.frame = clip.bounds
        host.frame = clip.bounds
        shadowView.frame = inner
        shadowView.layer?.shadowPath = CGPath(roundedRect: shadowView.bounds, cornerWidth: PanelChrome.cornerRadius,
                                              cornerHeight: PanelChrome.cornerRadius, transform: nil)
    }

    /// Fits the window to a content height, its top edge kept in place.
    func fitContent(height h: CGFloat) {
        let want = h + PanelChrome.marginTop + PanelChrome.marginBottom
        if abs(frame.height - want) > 0.5 {
            setFrame(PanelGeometry.resized(frame, height: want), display: true, animate: false)
        }
        layoutContent(height: h)
    }

    /// Places the panel for content of this size under the anchor (a screen rect).
    func place(anchor: CGRect, visible: CGRect, contentSize: CGSize) {
        let c = PanelGeometry.contentFrame(anchor: anchor, size: contentSize, visible: visible)
        setFrame(PanelGeometry.windowFrame(content: c), display: false)
        layoutContent(height: contentSize.height)
    }
}

/// The status item and its panel: open and close (PanelState), placement, and the monitors
/// that close it on an outside click, Escape, another menu, a Space or screen change.
@MainActor
final class PanelController: NSObject {
    let model: AppModel
    let item: NSStatusItem
    private(set) lazy var panel: TaktiPanel = {
        let p = TaktiPanel(content: AnyView(PopoverView(model: model)))
        p.onEscape = { [weak self] in self?.handle(.escape) }
        return p
    }()
    private(set) var state = PanelState.closed
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var sink: AnyCancellable?
    private weak var previousKey: NSWindow?

    init(model: AppModel) {
        self.model = model
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        if let b = item.button {
            b.target = self
            b.action = #selector(iconClicked)
            b.sendAction(on: [.leftMouseDown, .rightMouseDown])
            b.imagePosition = .imageLeft
        }
        item.autosaveName = "takti-status"
        updateItem()
        sink = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateItem() }
        }
        DispatchQueue.main.async { [weak self] in self?.hideOtherItems() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.hideOtherItems() }
    }

    /// Takti shows one item: any other status item in this process (the never-inserted
    /// MenuBarExtra's, which saved visibility from an older build can bring back) is hidden.
    func hideOtherItems() {
        for w in NSApp.windows where String(describing: type(of: w)).contains("StatusBarWindow") {
            guard w.responds(to: NSSelectorFromString("statusItem")),
                  let s = w.value(forKey: "statusItem") as? NSStatusItem, s !== item, s.isVisible else { continue }
            s.isVisible = false
        }
    }

    /// The same label MenuBarExtra drew: the template mark, then the amount in monospaced digits.
    func updateItem() {
        guard let b = item.button else { return }
        b.image = model.menuImage
        b.image?.isTemplate = true
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
        b.attributedTitle = NSAttributedString(string: model.status.menuText, attributes: [.font: font])
        b.setAccessibilityLabel(model.menuAccessibility)
    }

    @objc func iconClicked() { handle(.iconClick) }

    /// The event behind the last open or close (the self-check reports it).
    private(set) var lastChange: PanelEvent?

    func handle(_ e: PanelEvent) {
        let next = state.next(e)
        guard next != state else { return }
        lastChange = e
        next == .open ? open() : close()
    }

    /// The status item's screen frame and that screen's visible frame.
    func anchor() -> (CGRect, CGRect)? {
        guard let b = item.button, let w = b.window else { return nil }
        let r = w.convertToScreen(b.convert(b.bounds, to: nil))
        let screen = w.screen ?? NSScreen.screens.first { $0.frame.intersects(r) } ?? NSScreen.main
        guard let vis = screen?.visibleFrame else { return nil }
        return (r, vis)
    }

    func open() {
        guard let (r, vis) = anchor() else { return }
        previousKey = NSApp.keyWindow
        panel.place(anchor: r, visible: vis, contentSize: CGSize(width: PanelChrome.width, height: panel.contentHeight()))
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(panel.host)
        state = .open
        item.button?.highlight(true)
        // VoiceOver: the window is announced by its role (popover), and its cursor moves into
        // the content.
        NSAccessibility.post(element: panel, notification: .focusedWindowChanged)
        NSAccessibility.post(element: panel.contentView as Any, notification: .layoutChanged,
                             userInfo: [.uiElements: [panel.host]])
        startMonitors()
    }

    func close() {
        stopMonitors()
        panel.orderOut(nil)
        state = .closed
        item.button?.highlight(false)
        // Focus goes back where it was: another Takti window, or (the panel never activates
        // the app) the app that was in front.
        if let w = previousKey, w.isVisible { w.makeKey() }
        previousKey = nil
        // VoiceOver's cursor goes back to the status item.
        if let b = item.button {
            NSAccessibility.post(element: b, notification: .layoutChanged, userInfo: [.uiElements: [b]])
        }
    }

    /// The element VoiceOver is sent to on open (the panel's content) and on close (the item).
    var accessibilityTarget: Any? { state == .open ? panel.host : item.button }

    private func startMonitors() {
        // Clicks in other apps, the desktop, or another menu bar item.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown],
                                                     handler: { [weak self] _ in
            Task { @MainActor in self?.handle(.outsideClick) }
        }) { monitors.append(m) }
        // Clicks in Takti's own other windows; not the panel, not the status item (it toggles).
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] ev in
            guard let self else { return ev }
            if ev.window === self.panel {
                // The transparent margin around the content (room for the shadow) is outside.
                if !self.panel.clip.frame.contains(ev.locationInWindow) { self.handle(.outsideClick); return nil }
            } else if ev.window !== self.item.button?.window {
                self.handle(.outsideClick)
            }
            return ev
        }) { monitors.append(m) }
        // Escape, when SwiftUI keeps cancelOperation from reaching the panel.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] ev in
            guard let self, ev.keyCode == 53, ev.window === self.panel else { return ev }
            self.handle(.escape)
            return nil
        }) { monitors.append(m) }
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handle(.spaceChanged) }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handle(.otherAppActivated) }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handle(.screensChanged) }
        })
        // Another Takti window coming forward (Details, Settings).
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] n in
            Task { @MainActor in
                guard let self, let w = n.object as? NSWindow, w !== self.panel, !(w is NSPanel && w.className.contains("StatusBar")) else { return }
                self.handle(.outsideClick)
            }
        })
        // A menu opening: Takti's own (NSMenu), or any app's, menu bar items included (the
        // system-wide menu tracking notification).
        observers.append(NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handle(.otherMenuOpened) }
        })
        distributed.append(DistributedNotificationCenter.default().addObserver(forName: Self.menuTracking, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handle(.otherMenuOpened) }
        })
    }

    static let menuTracking = Notification.Name("com.apple.HIToolbox.beginMenuTrackingNotification")
    private var distributed: [NSObjectProtocol] = []

    private func stopMonitors() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) }
        observers = []
        distributed.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        distributed = []
    }
}

/// Brings the Details window in front. The menu bar panel never activates Takti, and since
/// macOS 14 an app that is not active may not take focus on its own, so the window is also
/// ordered to the front directly, then made key.
@MainActor
enum DetailsFront {
    static func window() -> NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("details") == true && $0.isVisible }
    }

    static func bring() {
        NSApp.activate()
        for delay in [0.0, 0.15, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard let w = window() else { return }
                w.orderFrontRegardless()
                w.makeKey()
            }
        }
    }
}
