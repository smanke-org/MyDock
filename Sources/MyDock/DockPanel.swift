import AppKit
import Carbon.HIToolbox
import SwiftUI
import MyDockKit

/// A borderless panel that floats over other windows but never becomes the
/// front app, so clicking the dock acts without stealing focus.
final class DockPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isMovableByWindowBackground = false
    }

    // Popovers and the folder rename field need key status.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// One bar: its panel, the display it lives on, and the profile it shows.
@MainActor
final class DockBar {
    let panel = DockPanel()
    let displayID: String
    let pid: UUID
    let host: NSHostingView<AnyView>

    init(model: AppModel, displayID: String, pid: UUID) {
        self.displayID = displayID
        self.pid = pid
        host = NSHostingView(rootView: AnyView(DockView(model: model, pid: pid).themed()))
        host.sizingOptions = [.intrinsicContentSize]
        host.postsFrameChangedNotifications = true
        panel.contentView = host
    }

    var screen: NSScreen? { NSScreen.screens.first { $0.displayID == displayID } }
}

/// Owns the bars, one per display that shows a profile: places them, hides and shows them.
@MainActor
final class DockController {
    static let shared = DockController()
    private(set) var bars: [DockBar] = []
    private var model: AppModel?
    private var edgeMonitor: Any?
    private var hideTimer: Timer?
    private var moveObserver: Any?

    /// The main display's bar (self-test and snapshots).
    var panel: DockPanel? { bars.first { $0.screen == NSScreen.screens.first }?.panel ?? bars.first?.panel }

    func start(model: AppModel) {
        self.model = model
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { DockController.shared.rebuild() }
        }
        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: nil, queue: .main) { note in
            let id = (note.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated { DockController.shared.panelMoved(id) }
        }
        SystemDock.shared.onChange = {
            let c = DockController.shared
            c.animatePlacement = true
            c.place()
            c.animatePlacement = false
        }
        SystemDock.shared.start()
        rebuild()
        observe()
    }

    /// Which display shows what.
    private func wanted() -> [(String, UUID)] {
        guard let model else { return [] }
        let main = NSScreen.screens.first
        return NSScreen.screens.compactMap { screen in
            model.layout.profile(forDisplay: screen.displayID, isMain: screen == main).map { (screen.displayID, $0) }
        }
    }

    /// Makes the bars match the displays and their profiles; keeps bars that did not change.
    func rebuild() {
        guard let model else { return }
        let want = wanted()
        bars.removeAll { bar in
            let keep = want.contains { $0.0 == bar.displayID && $0.1 == bar.pid } && bar.screen != nil
            if !keep { bar.panel.orderOut(nil) }
            return !keep
        }
        for (display, pid) in want where !bars.contains(where: { $0.displayID == display }) {
            let bar = DockBar(model: model, displayID: display, pid: pid)
            NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: bar.host, queue: .main) { _ in
                MainActor.assumeIsolated { DockController.shared.place() }
            }
            bars.append(bar)
            if !model.isHidden { bar.panel.orderFrontRegardless() }
        }
        place()
        updateAutoHide()
    }

    /// Re-places the bars whenever the layout changes.
    private func observe() {
        guard let model else { return }
        withObservationTracking { _ = model.layout } onChange: {
            Task { @MainActor in
                DockController.shared.rebuild()
                DockController.shared.observe()
            }
        }
    }

    private var placing = false
    private var animatePlacement = false

    func place() {
        guard let model, !placing else { return }
        placing = true
        defer { placing = false }
        for bar in bars {
            guard let screen = bar.screen else { continue }
            let style = model[profile: bar.pid].style
            let frame = DockGeometry.frame(for: style, size: bar.host.fittingSize, screen: screen.frame, visible: SystemDock.shared.usable(screen))
            if bar.panel.frame != frame {
                // Sliding aside for the macOS Dock (or back) animates; other moves are instant.
                if animatePlacement, bar.panel.isVisible, bar.panel.frame.size == frame.size {
                    let panel = bar.panel
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.2
                        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                        panel.animator().setFrame(frame, display: true)
                    }
                } else {
                    bar.panel.setFrame(frame, display: true)
                }
            }
            bar.panel.isMovableByWindowBackground = style.position == .floating
        }
    }

    /// Floating mode: remember where a bar was dragged to.
    private func panelMoved(_ window: ObjectIdentifier?) {
        guard !placing, let model, let bar = bars.first(where: { ObjectIdentifier($0.panel) == window }), let screen = bar.screen,
              model[profile: bar.pid].style.position == .floating else { return }
        let f = DockGeometry.floatingFraction(center: CGPoint(x: bar.panel.frame.midX, y: bar.panel.frame.midY), screen: screen.frame)
        model[profile: bar.pid].style.floatingX = f.x
        model[profile: bar.pid].style.floatingY = f.y
    }

    func toggle() { setHidden(!(model?.isHidden ?? false)) }

    func setHidden(_ hidden: Bool, only: DockBar? = nil) {
        guard let model else { return }
        if only == nil { model.isHidden = hidden }
        for bar in bars where only == nil || only === bar {
            let panel = bar.panel
            if hidden {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.2
                    panel.animator().alphaValue = 0
                } completionHandler: {
                    MainActor.assumeIsolated { if panel.alphaValue == 0 { panel.orderOut(nil) } }
                }
            } else {
                if !panel.isVisible { panel.alphaValue = 0 }
                panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.2
                    panel.animator().alphaValue = 1
                }
            }
        }
    }

    // MARK: Auto-hide: a bar shows when the pointer reaches its edge.

    private var autoHideOn: Bool { bars.contains { model?[profile: $0.pid].style.autoHide == true } }

    private func updateAutoHide() {
        if autoHideOn, edgeMonitor == nil {
            edgeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in
                MainActor.assumeIsolated { DockController.shared.pointerMoved() }
            }
            for bar in bars where model?[profile: bar.pid].style.autoHide == true { setHidden(true, only: bar) }
        } else if !autoHideOn, let monitor = edgeMonitor {
            NSEvent.removeMonitor(monitor)
            edgeMonitor = nil
            if model?.isHidden == false { setHidden(false) }
        }
    }

    private func pointerMoved() {
        guard let model, !model.isHidden else { return }
        let p = NSEvent.mouseLocation
        for bar in bars {
            let style = model[profile: bar.pid].style
            guard style.autoHide, let screen = bar.screen else { continue }
            let v = screen.visibleFrame
            let f = bar.panel.frame
            let atEdge: Bool = switch style.position {
            case .bottom: screen.frame.contains(p) && p.y <= v.minY + 4 && abs(p.x - v.midX) < f.width / 2 + 40
            case .left: screen.frame.contains(p) && p.x <= v.minX + 4
            case .right: screen.frame.contains(p) && p.x >= v.maxX - 4
            case .floating: f.insetBy(dx: -20, dy: -20).contains(p)
            }
            let over = bar.panel.isVisible && bar.panel.alphaValue > 0 && f.insetBy(dx: -12, dy: -12).contains(p)
            // A popover from the bar counts as being over it.
            let popoverOpen = bar.panel.childWindows?.contains { $0.isVisible } == true
            if atEdge || over || popoverOpen {
                hideTimer?.invalidate(); hideTimer = nil
                if !bar.panel.isVisible || bar.panel.alphaValue == 0 { setHidden(false, only: bar) }
            } else if bar.panel.isVisible, bar.panel.alphaValue > 0, hideTimer == nil {
                hideTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { _ in
                    MainActor.assumeIsolated {
                        DockController.shared.hideTimer = nil
                        DockController.shared.setHidden(true, only: bar)
                    }
                }
            }
        }
    }
}

/// The global show/hide shortcut, ⌃⌥D.
@MainActor
final class Hotkey {
    static let shared = Hotkey()
    private var ref: EventHotKeyRef?
    private var action: (() -> Void)?

    func register(_ action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { Hotkey.shared.action?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x4D59444B), id: 1) // "MYDK"
        RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
    }
}
