import AppKit
import SwiftUI

// MyDock
//   MyDock                      the app: a dock bar on the main display, a menu bar item
//   APP_STORE=<file> MyDock     use another layout file in /tmp (tests, snapshots)
//   APP_SNAPSHOT=<dir> MyDock   save PNGs of the dock and every Settings tab, light and dark, then quit
//   MyDock --selftest           run the self-test on a /tmp layout and quit with 0 or 1
//   APP_ACCENT=<id> MyDock      run with another accent from Theme.all

@main
struct MyDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("MyDock", systemImage: "dock.rectangle") {
            MenuBarMenu(model: delegate.model)
        }
    }
}

struct MenuBarMenu: View {
    let model: AppModel

    var body: some View {
        Button(model.isHidden ? "Show Dock" : "Hide Dock") { DockController.shared.toggle() }
            .keyboardShortcut("d", modifiers: [.control, .option])
        if model.layout.profiles.count > 1 {
            Picker("Profile", selection: Binding(get: { model.layout.activeProfile },
                                                  set: { model.switchTo($0) })) {
                ForEach(model.layout.profiles) { Text($0.name).tag($0.id) }
            }
        }
        Divider()
        Button("Settings…") { SettingsWindow.shared.show() }
            .keyboardShortcut(",")
        Divider()
        Button("Quit MyDock") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        SettingsWindow.shared.model = model
        DockController.shared.start(model: model)
        WaterReminder.shared.schedule(model: model)
        Hotkey.shared.register { DockController.shared.toggle() }
        SelfTest.runIfRequested(model: model)
        Snapshot.runIfRequested(model: model)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindow.shared.show()
        return false
    }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}
