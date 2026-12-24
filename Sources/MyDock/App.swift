import AppKit
import SwiftUI

// MyDock
//   MyDock                      the app: dock bars, a menu bar item (optional), a Dock icon (optional)
//   MyDock help | <command>     the agent CLI (`mydock`); `MyDock mcp` is its MCP server
//   APP_STORE=<file> MyDock     use another layout file in /tmp (tests, snapshots)
//   APP_SNAPSHOT=<dir> MyDock   save PNGs of the dock, widgets and every Settings tab, then quit
//   MyDock --selftest           run the self-test on a /tmp layout and quit with 0 or 1

@main
struct MyDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Bindable private var settings = AppSettings.shared

    init() {
        // The same binary is the command line tool: answer and exit before any UI starts.
        if let code = AgentCLI.runIfRequested() { exit(code) }
    }

    var body: some Scene {
        MenuBarExtra("MyDock", systemImage: "dock.rectangle", isInserted: $settings.showInMenuBar) {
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
            Picker("Profile", selection: Binding(get: { model.layout.activeProfile }, set: { model.switchTo($0) })) {
                ForEach(model.layout.profiles) { Text($0.name).tag($0.id) }
            }
        }
        Divider()
        Button("Settings…") { SettingsWindow.shared.show() }
            .keyboardShortcut(",")
        Button("MyDock Help") { HelpWindow.shared.show() }
            .keyboardShortcut("?")
        Button("Check for Updates…") { UpdateController.checkForUpdates() }
        Button("About MyDock") { AboutWindow.shared.show() }
        Divider()
        Button("Quit MyDock") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppPresence.followWindows()
        AppAppearance.start()
        SettingsWindow.shared.model = model
        AppPresence.applyDock()
        NSApp.mainMenu = mainMenu()
        DockController.shared.start(model: model)
        // `mydock` and the MCP server talk to the app through this.
        AgentSocket.listen { AgentRouter.handle($0) }
        SelfTest.runIfRequested(model: model)
        Snapshot.runIfRequested(model: model)
        guard !Store.isOverridden else { return }
        WaterReminder.shared.schedule(model: model)
        Hotkey.shared.register { DockController.shared.toggle() }
        // An automatic update quits and relaunches MyDock: not while a recording is under way.
        AutoUpdater.shared.appBusyReason = { VoiceMemos.shared.recording ? "a voice memo is recording" : nil }
        AutoUpdater.shared.start(newInstall: !FileManager.default.fileExists(atPath: Store.url.path))
    }

    /// The app menu and Help, for when the Dock icon shows.
    private func mainMenu() -> NSMenu {
        let menu = AppPresence.mainMenu(appName: "MyDock", settingsTitle: "Settings…", target: self, settings: #selector(showSettings))
        let helpItem = NSMenuItem()
        let help = NSMenu(title: "Help")
        let open = NSMenuItem(title: "MyDock Help", action: #selector(showHelp), keyEquivalent: "?")
        open.target = self
        help.addItem(open)
        helpItem.submenu = help
        menu.addItem(helpItem)
        NSApp.helpMenu = help
        return menu
    }

    @objc func showSettings() { SettingsWindow.shared.show() }
    @objc func showHelp() { HelpWindow.shared.show() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { QuitConfirmation.reply() }

    /// Clicking the Dock icon, or opening MyDock again: Settings, the way back when both icons are hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindow.shared.show()
        return false
    }

    /// The Dock icon's right-click menu, when "Show in Dock" is on.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        AppPresence.dockMenu(title: "Settings…", target: self, action: #selector(showSettings))
    }

    /// mydock:// links (ToolHUD, Shortcuts, scripts): toggle, show, hide, settings, help?topic=…, profile?name=Work.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "mydock" {
            let action = url.host() ?? ""
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
            switch action {
            case "toggle": DockController.shared.toggle()
            case "show": DockController.shared.setHidden(false)
            case "hide": DockController.shared.setHidden(true)
            case "settings": SettingsWindow.shared.show()
            case "help": HelpWindow.shared.show(topic: value("topic"))
            case "profile":
                if let name = value("name"), let p = model.layout.profiles.first(where: { $0.name.lowercased() == name.lowercased() }) {
                    model.switchTo(p.id)
                }
            default: Diagnostics.note("url: unknown action \(action)")
            }
        }
    }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}
