import AppKit
import IOKit.pwr_mgt
import SwiftUI
import MyDockKit

/// Screenshot mode for agents.
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots ~/Applications/MyDock.app/Contents/MacOS/MyDock
/// writes <page>-light.png and <page>-dark.png for every sidebar page, and
/// settings-<tab>-light.png and settings-<tab>-dark.png for every Settings tab, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=all,starred limits the pages. Add "settings" to include Settings.
/// Add APP_ACCENT=<id> to see the pages in another accent.
enum Snapshot {
    static func runIfRequested(model: AppModel) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a file in /tmp")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        Task {
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? await Task.sleep(for: .seconds(1.5))
            if only == nil || only?.contains("dock") == true {
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for pos in [DockPosition.bottom, .left] {
                        model.style.position = pos
                        try? await Task.sleep(for: .seconds(0.8))
                        let name = pos == .bottom ? "dock" : "dock-\(pos.rawValue)"
                        capture(to: "\(dir)/\(name)-\(mode).png", window: DockController.shared.panel)
                    }
                    model.style.position = .bottom
                }
            }
            if only == nil || only?.contains("widgets") == true {
                model.layout.bookmarks = [Bookmark(title: "apple.com", url: "https://www.apple.com"),
                                          Bookmark(title: "github.com", url: "https://github.com")]
                model.layout.shelf = ["/System/Applications/Calculator.app", "/System/Applications/TextEdit.app"]
                model.layout.widgets.weatherPlace = WeatherPlace(name: "New York, United States", latitude: 40.71, longitude: -74.01)
                model.layout.widgets.todos = [Todo(title: "Send the invoice"), Todo(title: "Book flights")]
                model.layout.widgets.goals = [ProgressGoal(title: "Read 20 books", current: 13, target: 20)]
                model.layout.widgets.notes = "Ideas for the weekend:\n- Farmers market\n- Finish the shelf"
                model.layout.widgets.colors = ["#FF6B35", "#2E86AB", "#A23B72"]
                await Weather.shared.refresh(place: model.layout.widgets.weatherPlace, fahrenheit: true, force: true)
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for kind in WidgetKind.allCases where kind.opensPanel {
                        let host = NSHostingController(rootView: WidgetTile.panel(kind, model: model).themed())
                        let w = NSPanel(contentViewController: host)
                        w.styleMask = [.titled]
                        w.title = kind.title
                        w.orderFrontRegardless()
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/widget-\(kind.rawValue)-\(mode).png", window: w)
                        w.close()
                    }
                }
            }
            if only == nil || only?.contains("settings") == true {
                SettingsWindow.shared.show()
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for tab in SettingsTab.allCases {
                        model.settingsTab = tab
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/settings-\(tab.rawValue)-\(mode).png", window: SettingsWindow.shared.window)
                    }
                }
            }
            print("SNAPSHOT done \(dir)")
            NSApp.terminate(nil)
        }
    }

    /// Captures the real window with screencapture, so glass, sidebars, and
    /// materials look exactly as on screen. That needs Screen Recording
    /// permission for the app that started this one (your terminal, or Claude).
    /// Without it, falls back to drawing the view hierarchy, which leaves
    /// sidebars and glass blank.
    private static func capture(to path: String, window: NSWindow? = nil) {
        // Another app can hide this one while snapshots run (computer use hides
        // apps it does not control). Hidden windows cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window = window ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            print("SNAPSHOT no window")
            return
        }
        // Active, like a window someone is using: real accent colors and focus rings.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        // The first capture of a run sometimes misses the window. Try three times.
        for _ in 1...3 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: no Screen Recording permission, sidebars and glass are blank)")
        }
    }
}
