import AppKit
import Observation

/// App-wide preferences in UserDefaults (the dock layout itself lives in layout.json).
@Observable
@MainActor
final class AppSettings {
    static let shared = AppSettings()

    private let defaults = AppSettings.store

    /// Test copies (APP_STORE) keep their own preferences, so a test never changes the real ones.
    nonisolated(unsafe) static let store: UserDefaults = {
        if !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty, let suite = UserDefaults(suiteName: "com.smanke.MyDock.test") { return suite }
        return .standard
    }()

    nonisolated static var testFolder: URL? {
        guard let dir = ProcessInfo.processInfo.environment["MYDOCK_DATA_DIR"], !dir.isEmpty else { return nil }
        return URL(fileURLWithPath: dir)
    }

    enum Key {
        static let confirmQuit = "confirmQuit"
    }

    /// "Ask before quitting" in General.
    var confirmQuit: Bool {
        didSet { defaults.set(confirmQuit, forKey: Key.confirmQuit) }
    }

    var didOfferLaunchAtLogin: Bool {
        get { defaults.bool(forKey: "didOfferLaunchAtLogin") }
        set { defaults.set(newValue, forKey: "didOfferLaunchAtLogin") }
    }

    /// Mirrors AppPresence, so Settings can bind to it and the Dock icon follows at once.
    var showInDock: Bool {
        didSet {
            AppPresence.showInDock = showInDock
            AppPresence.applyDock(keepInFront: NSApp.keyWindow)
        }
    }

    var showInMenuBar: Bool {
        didSet { AppPresence.showInMenuBar = showInMenuBar }
    }

    private init() {
        defaults.register(defaults: [Key.confirmQuit: true])
        confirmQuit = defaults.bool(forKey: Key.confirmQuit)
        showInDock = AppPresence.showInDock
        showInMenuBar = AppPresence.showInMenuBar
    }
}
