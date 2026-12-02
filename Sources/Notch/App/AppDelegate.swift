import AppKit
import SwiftUI

// The panel never resizes: SwiftUI animates the black shape inside a fixed transparent window,
// and the window only takes mouse events while the pointer is over the shape.
final class App: NSObject, NSApplicationDelegate {
    let store = Store()
    let tokens = Tokens()
    var panel: NSPanel!
    var server: Server!
    var shape = CGSize.zero      // target size of the black shape, reported by NotchView
    var notchSize = CGSize.zero
    var screen: NSScreen?

    // Menu bar (MenuBar.swift)
    var statusItem: NSStatusItem!
    var iconState: (Mood, Bool)?
    var cancellable: Any?
    var tokenPreload: Any?
    let agentPlist = NSHomeDirectory() + "/Library/LaunchAgents/dev.notch.plist"

    // Hover intent (track)
    var enteredAt: Date?
    var leftAt: Date?
    var ticker: Timer?
    var keepAwake: KeepAwakeWatcher?
    let env = ProcessInfo.processInfo.environment
    lazy var pinnedOpen = env["NOTCH_OPEN"] != nil || env["NOTCH_CLOSED"] != nil // dev: freeze open/closed, ignore pointer

    func applicationDidFinishLaunching(_ n: Notification) {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar + 1
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = env["NOTCH_OPEN"] == nil // NOTCH_CLOSED must not swallow clicks either
        panel.acceptsMouseMovedEvents = true // so the local monitor still sees moves over our own window
        layout()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.layout() }
        if store.visible { panel.orderFrontRegardless() }
        setupMenuBar()

        // Mouse moves drive hover. Global sees moves over other apps; local sees moves over our panel.
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in self?.track() }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] e in self?.track(); return e }

        if env["NOTCH_OPEN"] != nil { store.hovering = true }
        if env["NOTCH_TOKENS"] != nil { store.showTokens = true } // dev: start on token history
        // Preload token history: the first scan reads every transcript from the last 31 days (over
        // 1 GB), so do it at launch, then catch up on new bytes each time the panel opens. The token
        // view is then ready by the time its button is clicked.
        tokens.refresh()
        tokenPreload = store.$hovering.removeDuplicates().filter { $0 }.sink { [weak self] _ in self?.tokens.refresh() }
        if let out = env["NOTCH_SNAPSHOT"] { // dev: dump the window as PNG every second
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                guard let v = self?.panel.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
            }
        }
        do { server = try Server(store: store, port: UInt16(env["NOTCH_PORT"] ?? "") ?? 47474) } catch {
            NSLog("notch: cannot listen: \(error)"); exit(0)
        }
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.store.prune() }
        store.restore()
        keepAwake = KeepAwakeWatcher { [weak self] app in if self?.store.keepAwake != app { self?.store.keepAwake = app } }
    }

    // Places the panel on the notched screen. Runs again when displays change
    // (lid opened, monitor unplugged, resolution switched).
    func layout() {
        // No display at all (lid shut, nothing attached): keep the old placement until one returns.
        guard let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first else { return }
        screen = s
        let hasNotch = s.safeAreaInsets.top > 0
        let notchW = hasNotch ? s.frame.width - (s.auxiliaryTopLeftArea?.width ?? 0) - (s.auxiliaryTopRightArea?.width ?? 0) : 180
        let notchH = hasNotch ? s.safeAreaInsets.top : 24
        notchSize = CGSize(width: notchW, height: notchH)

        let f = s.frame, w: CGFloat = 640, h: CGFloat = 760
        panel.setFrame(NSRect(x: f.midX - w / 2, y: f.maxY - h, width: w, height: h), display: true)
        let root = NotchView(store: store, tokens: tokens, notchWidth: notchW, notchHeight: notchH) { [weak self] in self?.shape = $0 }
        // Update the existing view rather than replacing it, so view state (panel height, a half-answered
        // question, the token range) survives a display change.
        if let host = panel.contentView as? NSHostingView<NotchView> { host.rootView = root } else {
            panel.contentView = NSHostingView(rootView: root)
        }
    }

    // Hover intent, checked against the shape's *target* size (not the animating one),
    // so the zone never shrinks under the pointer mid-animation.
    // Open: pointer rests on the notch ~90 ms, or is pushed to the top edge. Passing through doesn't open it.
    // Close: pointer stays outside the panel (plus 16 pt slack) for ~180 ms.
    // Mouse events call this; a 60 Hz ticker runs only while a decision is pending
    // (resting pointer sends no events), then stops.
    func track() {
        guard store.visible, !pinnedOpen, let screen else { // no screen: launched with the lid shut
            // Hidden mid-decision: stop the ticker (nothing else would) and don't reappear open.
            ticker?.invalidate(); ticker = nil; enteredAt = nil; leftAt = nil
            if !pinnedOpen, store.hovering { store.hovering = false }
            return
        }
        let m = NSEvent.mouseLocation, f = screen.frame, now = Date()
        func top(_ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: f.midX - w / 2, y: f.maxY - h, width: w, height: h) }
        let target = top(shape.width, shape.height)
        let overShape = target.contains(m)
        if panel.ignoresMouseEvents == overShape { panel.ignoresMouseEvents = !overShape }

        var pending = false
        if store.hovering {
            enteredAt = nil // may be left over from a click-to-open
            if target.insetBy(dx: -16, dy: -16).contains(m) { leftAt = nil } else {
                if leftAt == nil { leftAt = now }
                if now.timeIntervalSince(leftAt!) > 0.18 { store.hovering = false; leftAt = nil } else { pending = true }
            }
        } else {
            leftAt = nil
            let zone = top(max(shape.width, notchSize.width) + 40, notchSize.height + 8)
            if zone.contains(m) {
                if enteredAt == nil { enteredAt = now }
                if m.y >= f.maxY - 2 || now.timeIntervalSince(enteredAt!) > 0.09 {
                    store.hovering = true; enteredAt = nil
                } else { pending = true }
            } else { enteredAt = nil }
        }
        if pending, ticker == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.track() }
            RunLoop.main.add(t, forMode: .common)
            ticker = t
        } else if !pending, let t = ticker {
            t.invalidate(); ticker = nil
        }
    }
}
