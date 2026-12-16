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

/// Owns the dock panel: places it, resizes it to the bar, hides and shows it.
@MainActor
final class DockController {
    static let shared = DockController()
    private(set) var panel: DockPanel?
    private var model: AppModel?
    private var hosting: NSHostingView<AnyView>?
    private var edgeMonitor: Any?
    private var hideTimer: Timer?

    func start(model: AppModel) {
        self.model = model
        let panel = DockPanel()
        let host = NSHostingView(rootView: AnyView(DockView(model: model).themed()))
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        hosting = host
        self.panel = panel
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { DockController.shared.place() }
        }
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: host, queue: .main) { _ in
            MainActor.assumeIsolated { DockController.shared.place() }
        }
        host.postsFrameChangedNotifications = true
        observeStyle()
        place()
        panel.orderFrontRegardless()
        updateAutoHide()
    }

    /// Re-places the bar whenever the style or items change.
    private func observeStyle() {
        guard let model else { return }
        withObservationTracking { _ = model.profile } onChange: {
            Task { @MainActor in
                DockController.shared.place()
                DockController.shared.updateAutoHide()
                DockController.shared.observeStyle()
            }
        }
    }

    /// The main display, or the one with the pointer.
    private var screen: NSScreen? { NSScreen.main ?? NSScreen.screens.first }

    func place() {
        guard let panel, let host = hosting, let model, let screen else { return }
        let size = host.fittingSize
        let frame = DockGeometry.frame(for: model.style, size: size, screen: screen.frame, visible: screen.visibleFrame)
        panel.setFrame(frame, display: true)
        panel.isMovableByWindowBackground = model.style.position == .floating
    }

    /// Floating mode: remember where the bar was dragged to.
    func rememberFloatingSpot() {
        guard let panel, let model, model.style.position == .floating, let screen = panel.screen ?? screen else { return }
        let f = DockGeometry.floatingFraction(center: CGPoint(x: panel.frame.midX, y: panel.frame.midY), screen: screen.frame)
        model.style.floatingX = f.x
        model.style.floatingY = f.y
    }

    func toggle() { setHidden(!(model?.isHidden ?? false)) }

    func setHidden(_ hidden: Bool) {
        guard let panel, let model else { return }
        model.isHidden = hidden
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            panel.animator().alphaValue = hidden ? 0 : 1
        } completionHandler: {
            MainActor.assumeIsolated {
                if hidden { panel.orderOut(nil) }
            }
        }
        if !hidden { panel.alphaValue = 0; panel.orderFrontRegardless(); panel.animator().alphaValue = 1 }
    }

    // MARK: Auto-hide: shows the bar when the pointer reaches its edge.

    private func updateAutoHide() {
        guard let model else { return }
        if model.style.autoHide, edgeMonitor == nil {
            edgeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in
                MainActor.assumeIsolated { DockController.shared.pointerMoved() }
            }
            setHidden(true)
        } else if !model.style.autoHide, let monitor = edgeMonitor {
            NSEvent.removeMonitor(monitor)
            edgeMonitor = nil
            setHidden(false)
        }
    }

    private func pointerMoved() {
        guard let panel, let model, let screen else { return }
        let p = NSEvent.mouseLocation
        let v = screen.visibleFrame
        let atEdge: Bool = switch model.style.position {
        case .bottom: p.y <= v.minY + 4 && abs(p.x - v.midX) < panel.frame.width / 2 + 40
        case .left: p.x <= v.minX + 4
        case .right: p.x >= v.maxX - 4
        case .floating: panel.frame.insetBy(dx: -20, dy: -20).contains(p)
        }
        let over = panel.frame.insetBy(dx: -12, dy: -12).contains(p)
        if atEdge || over {
            hideTimer?.invalidate(); hideTimer = nil
            if model.isHidden { setHidden(false) }
        } else if !model.isHidden, hideTimer == nil {
            hideTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { _ in
                MainActor.assumeIsolated {
                    DockController.shared.hideTimer = nil
                    DockController.shared.setHidden(true)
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
