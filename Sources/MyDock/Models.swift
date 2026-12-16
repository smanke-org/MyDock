import AppKit
import Observation
import MyDockKit

/// The app's state: the saved layout plus what the dock needs live (running apps).
@Observable
final class AppModel {
    var layout: DockLayout { didSet { if layout != oldValue { save() } } }
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }
    /// Bundle ids of running regular apps, for the dots under icons.
    private(set) var running: Set<String> = []
    /// Shown or hidden with the shortcut.
    var isHidden = false

    init() {
        layout = Store.load()
        refreshRunning()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshRunning() }
            }
        }
    }

    var profile: DockProfile {
        get { layout.active }
        set { layout.active = newValue }
    }

    var style: DockStyle {
        get { profile.style }
        set { profile.style = newValue }
    }

    /// A profile by id; bars on other displays edit their own profile through this.
    subscript(profile id: UUID) -> DockProfile {
        get { layout.profiles.first { $0.id == id } ?? layout.active }
        set {
            if let i = layout.profiles.firstIndex(where: { $0.id == id }) { layout.profiles[i] = newValue }
        }
    }

    /// Makes a profile the active one, and shows it on the main display.
    func switchTo(_ id: UUID) {
        layout.activeProfile = id
        if let main = NSScreen.screens.first?.displayID { layout.displays[main] = nil; layout.hiddenDisplays.remove(main) }
    }

    func refreshRunning() {
        running = Set(NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(\.bundleIdentifier))
    }

    private func save() { Store.save(layout) }

    // MARK: Actions

    /// Adds files dropped on the dock: apps become app items, folders become folder stacks.
    func add(urls: [URL], at index: Int? = nil, to pid: UUID? = nil) {
        var i = index
        let pid = pid ?? layout.activeProfile
        for url in urls {
            guard let item = Self.item(for: url) else { continue }
            self[profile: pid].insert(item, at: i)
            i = i.map { $0 + 1 }
        }
    }

    static func item(for url: URL) -> DockItem? {
        if url.pathExtension == "app", let bundle = Bundle(url: url)?.bundleIdentifier {
            return .app(bundleID: bundle, path: url.path)
        }
        var dir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &dir), dir.boolValue {
            return .folder(path: url.path)
        }
        return nil
    }

    func open(app bundleID: String, path: String) {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) ?? URL(fileURLWithPath: path)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    func showInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}

/// Where the layout lives: ~/Library/Application Support/MyDock/layout.json.
/// APP_STORE=<file in /tmp> points tests and snapshots somewhere else.
enum Store {
    static var isOverridden: Bool { !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty }

    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        let dir = URL.applicationSupportDirectory.appending(path: "MyDock", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "layout.json")
    }

    static func load() -> DockLayout {
        guard let data = try? Data(contentsOf: url), let layout = try? DockLayout.decode(data) else {
            return .starter()
        }
        return layout
    }

    static func save(_ layout: DockLayout) {
        guard let data = try? layout.encoded() else { return }
        try? data.write(to: url, options: .atomic)
    }
}

extension NSScreen {
    /// A stable id for the display, the same after a restart or replugging.
    var displayID: String {
        guard let n = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue(),
              let s = CFUUIDCreateString(nil, uuid) as String? else { return localizedName }
        return s
    }
}
