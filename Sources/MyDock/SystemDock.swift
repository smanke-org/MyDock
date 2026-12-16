import AppKit
import CoreGraphics

/// Watches the macOS Dock when it hides automatically. While it slides out on a display, the
/// bars on that edge move aside, so the Dock doesn't cover MyDock and MyDock doesn't cover it.
///
/// The visible frame doesn't change when a hidden Dock shows, so the signal is the Dock's own
/// window: while it is out, the Dock owns an on-screen window at the Dock level that spans the
/// display it is on. Reading window bounds needs no permission. Its height isn't in that window,
/// so it comes from the Dock's icon size (measured on macOS 27: 48 pt icons → 63 pt from the edge).
@MainActor
final class SystemDock {
    static let shared = SystemDock()

    enum Edge: String { case bottom, left, right }

    /// The display (CGDirectDisplayID) the Dock is showing on, if it is out right now.
    private(set) var shownOn: CGDirectDisplayID?
    var onChange: (() -> Void)?

    private var monitor: Any?
    private var localMonitor: Any?
    private var poll: Timer?

    private var prefs: UserDefaults? { UserDefaults(suiteName: "com.apple.dock") }
    var autoHides: Bool { prefs?.bool(forKey: "autohide") ?? false }
    var edge: Edge { Edge(rawValue: prefs?.string(forKey: "orientation") ?? "bottom") ?? .bottom }

    /// How far the shown Dock reaches in from its edge, with a little air.
    var inset: CGFloat {
        let tile = CGFloat(prefs?.double(forKey: "tilesize") ?? 0).nonZero ?? 48
        var size = tile
        if prefs?.bool(forKey: "magnification") == true {
            size = max(size, CGFloat(prefs?.double(forKey: "largesize") ?? 0))
        }
        return size + 15 + 4
    }

    func start() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { _ in
            MainActor.assumeIsolated { SystemDock.shared.pointerMoved() }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { event in
            MainActor.assumeIsolated { SystemDock.shared.pointerMoved() }
            return event
        }
    }

    /// Only near the Dock's edge (or while it is out) is it worth looking at the window list.
    private func pointerMoved() {
        guard autoHides else {
            if shownOn != nil { set(nil) }
            return
        }
        guard poll == nil else { return }
        let p = NSEvent.mouseLocation
        let reach = inset + 24
        let near = NSScreen.screens.contains { s in
            let f = s.frame
            guard f.contains(p) else { return false }
            switch edge {
            case .bottom: return p.y <= f.minY + reach
            case .left: return p.x <= f.minX + reach
            case .right: return p.x >= f.maxX - reach
            }
        }
        if near || shownOn != nil { startPolling() }
    }

    private func startPolling() {
        check()
        poll = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated { SystemDock.shared.tick() }
        }
    }

    private var quietTicks = 0

    private func tick() {
        check()
        // Stop once the Dock is in and the pointer has stayed away for a moment.
        if shownOn == nil {
            quietTicks += 1
            if quietTicks > 10 { poll?.invalidate(); poll = nil; quietTicks = 0 }
        } else {
            quietTicks = 0
        }
    }

    private func check() {
        set(autoHides ? Self.displayWithDockOut() : nil)
    }

    private func set(_ display: CGDirectDisplayID?) {
        guard display != shownOn else { return }
        shownOn = display
        onChange?()
    }

    nonisolated static func displayWithDockOut() -> CGDirectDisplayID? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        for w in list where (w[kCGWindowOwnerName as String] as? String) == "Dock" && (w[kCGWindowLayer as String] as? Int) == dockLevel {
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: b) else { continue }
            var count: UInt32 = 0
            var ids = [CGDirectDisplayID](repeating: 0, count: 16)
            CGGetActiveDisplayList(16, &ids, &count)
            if let id = ids.prefix(Int(count)).first(where: { CGDisplayBounds($0) == rect }) { return id }
        }
        return nil
    }

    /// The part of `screen` that the bars may use right now.
    func usable(_ screen: NSScreen) -> CGRect {
        var v = screen.visibleFrame
        guard let shown = shownOn, screen.cgDisplayID == shown else { return v }
        let d = inset
        switch edge {
        case .bottom: let cut = max(0, screen.frame.minY + d - v.minY); v.origin.y += cut; v.size.height -= cut
        case .left: let cut = max(0, screen.frame.minX + d - v.minX); v.origin.x += cut; v.size.width -= cut
        case .right: let cut = max(0, v.maxX - (screen.frame.maxX - d)); v.size.width -= cut
        }
        return v
    }
}

extension NSScreen {
    var cgDisplayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

private extension CGFloat {
    var nonZero: CGFloat? { self > 0 ? self : nil }
}
