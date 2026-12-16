import AppKit
import EventKit
import MyDockKit

/// Self-test for agents: runs the app's real functions on a /tmp layout,
/// prints PASS or FAIL per check, and quits with exit code 0 or 1.
///   APP_STORE=/tmp/MyDock-self.json ~/Applications/MyDock.app/Contents/MacOS/MyDock --selftest
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(1))
            let panel = DockController.shared.panel
            check("S-001 the dock panel is on screen", panel?.isVisible == true)
            check("S-001 the panel never activates the app", panel?.styleMask.contains(.nonactivatingPanel) == true)
            if let panel, let screen = NSScreen.main {
                check("S-001 the bar sits above the macOS Dock", panel.frame.minY >= screen.visibleFrame.minY,
                      "\(panel.frame) vs \(screen.visibleFrame)")
            }
            check("S-001 starter items", model.profile.items.count == 12)

            // S-003 adding an app by URL
            let before = model.profile.items.count
            model.add(urls: [URL(fileURLWithPath: "/System/Applications/Calculator.app")])
            check("S-003 a dropped app is added", model.profile.items.count == before + 1)
            check("S-003 the layout is saved", (try? DockLayout.decode(Data(contentsOf: Store.url)))?.active.items.count == before + 1)

            // S-005 app folder
            let calc = model.profile.items.last!.id
            model.profile.group(AppRef(bundleID: "com.apple.TextEdit", path: "/System/Applications/TextEdit.app"), onto: calc)
            if case .appFolder = model.profile.items.last! { check("S-005 dropping an app on an app makes a folder", true) }
            else { check("S-005 dropping an app on an app makes a folder", false) }

            // S-004 folder drop moves files in
            let dir = FileManager.default.temporaryDirectory.appending(path: "MyDock-selftest-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: dir.appending(path: "in"), withIntermediateDirectories: true)
            let file = dir.appending(path: "a.txt")
            try? "x".write(to: file, atomically: true, encoding: .utf8)
            FolderMove.move([file], into: dir.appending(path: "in").path, copy: true)
            check("S-004 Option-drop copies into a folder",
                  FileManager.default.fileExists(atPath: dir.appending(path: "in/a.txt").path) && FileManager.default.fileExists(atPath: file.path))
            FolderMove.move([file], into: dir.appending(path: "in").path, copy: false)
            check("S-004 a clash gets a new name, never overwrites",
                  FileManager.default.fileExists(atPath: dir.appending(path: "in/a 2.txt").path))
            try? FileManager.default.removeItem(at: dir)

            // S-006 style moves the bar
            model.style.position = .left
            try? await Task.sleep(for: .seconds(0.5))
            if let panel, let screen = NSScreen.main {
                check("S-006 left position puts the bar on the left", panel.frame.minX < screen.visibleFrame.midX - 100, "\(panel.frame)")
            }
            model.style.position = .bottom

            // S-007 hide and show
            DockController.shared.setHidden(true)
            try? await Task.sleep(for: .seconds(0.5))
            check("S-007 hiding removes the bar", panel?.isVisible == false)
            DockController.shared.setHidden(false)
            try? await Task.sleep(for: .seconds(0.5))
            check("S-007 showing brings it back", panel?.isVisible == true)

            // M2
            check("S-011 one bar on the main display by default", DockController.shared.bars.count == 1)
            if let main = NSScreen.screens.first {
                model.layout.setProfile(nil, forDisplay: main.displayID)
                try? await Task.sleep(for: .seconds(0.3))
                check("S-011 No dock removes the display's bar", DockController.shared.bars.isEmpty)
                var second = DockProfile(name: "Second", items: [.widget(.clock)])
                second.style.position = .right
                model.layout.profiles.append(second)
                model.layout.setProfile(second.id, forDisplay: main.displayID)
                try? await Task.sleep(for: .seconds(0.5))
                check("S-011 a display shows the profile it is given",
                      DockController.shared.bars.first?.pid == second.id && (DockController.shared.panel?.frame.midX ?? 0) > main.frame.midX)
                model.switchTo(model.layout.profiles[0].id)
                model.layout.deleteProfile(second.id)
                try? await Task.sleep(for: .seconds(0.3))
                check("S-010 switching profiles shows it on the main display", DockController.shared.bars.first?.pid == model.layout.profiles[0].id)
            }
            model.layout.addToShelf(["/System/Applications/Calculator.app", "/System/Applications/Calculator.app"])
            check("S-013 a file dropped on the shelf is held once", model.layout.shelf == ["/System/Applications/Calculator.app"])
            check("S-012 bookmark address check", Bookmark.normalized("apple.com") == "https://apple.com")
            let search = SpotlightSearch()
            var found: [URL] = []
            search.run("Calculator") { found = $0 }
            for _ in 0..<40 where found.isEmpty { try? await Task.sleep(for: .seconds(0.25)) }
            check("S-015 search finds an app", found.contains { $0.lastPathComponent == "Calculator.app" }, "\(found.prefix(3))")

            // M3
            SystemStats.shared.sample()
            try? await Task.sleep(for: .seconds(1))
            SystemStats.shared.sample()
            let st = SystemStats.shared
            check("S-025 system stats read CPU, memory and disk", st.memoryUsed > 0 && st.diskTotal > 0 && st.cpu >= 0, "\(st.memoryUsed) \(st.diskTotal)")
            Audio.shared.refresh()
            check("S-027 sound lists output devices", !Audio.shared.outputs.isEmpty && Audio.shared.current != 0)
            await Weather.shared.refresh(place: WeatherPlace(name: "Test", latitude: 40.7, longitude: -74), fahrenheit: true, force: true)
            check("S-023 weather loads a forecast", Weather.shared.now != nil && !Weather.shared.days.isEmpty, Weather.shared.error ?? "")
            let places = await Weather.search("Boston")
            check("S-023 city search finds places", !places.isEmpty)
            await Rates.shared.load()
            check("S-034 exchange rates load", (Rates.shared.rates["EUR"] ?? 0) > 0, Rates.shared.error ?? "")
            check("S-032 emoji list", EmojiPanel.all.count > 500, "\(EmojiPanel.all.count)")
            model.layout.widgets.water.add()
            check("S-029 a glass of water is counted", model.layout.widgets.water.today() == 1)
            var ps = PomodoroState(); ps.start(now: Date(), model.layout.widgets.pomodoro)
            check("S-028 Pomodoro starts at 25 minutes", abs(ps.remaining(at: Date(), model.layout.widgets.pomodoro) - 1500) < 2)
            check("S-033 color formats", ColorPickerPanel.rgb("#FF8000") == "rgb(255, 128, 0)")
            check("S-021 meeting links are found", { let e = EKEvent(eventStore: Events.shared.store); e.location = "https://us02web.zoom.us/j/123"; return Events.meetingLink(e) != nil }())

            // M4: read-only calls into the other apps, only those installed and running.
            for app in [OwnApp.pasteLens, .snag, .batteryLens, .toolHUD] where app.isInstalled {
                let running = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == app.bundleID }
                guard running else { print("SKIP \(app.name) is not running"); continue }
                switch app.name {
                case "PasteLens":
                    let r = await app.run(["clips", "list", "--limit", "3"], as: ClipList.self)
                    check("S-040 clipboard lists PasteLens clippings", (try? r.get())?.clips.isEmpty == false)
                case "SnagAnything":
                    let r = await app.run(["captures", "list", "--limit", "3"], as: CaptureList.self)
                    check("S-041 screenshots list SnagAnything captures", (try? r.get()) != nil)
                case "BatteryLens":
                    await Batteries.shared.load(force: true)
                    check("S-042 batteries list BatteryLens devices", !Batteries.shared.devices.isEmpty && Batteries.shared.failure == nil)
                default:
                    let r = await app.run(["buttons", "list"], as: HUDButtons.self)
                    check("S-043 ToolHUD lists its buttons", (try? r.get())?.buttons.isEmpty == false)
                }
            }
            let fake = OwnApp(name: "Nope", bundleID: "com.example.not-installed", repo: "x")
            check("S-040 a missing app says so", await fake.run(["status"], as: OwnApp.Ignored.self) == .failure(.notInstalled))

            // M5: keys go to a test-only Keychain service here.
            check("S-050 test copies use their own Keychain", Keychain.service.hasSuffix(".test"))
            Keychain.write("abc", for: "selftest")
            check("S-050 a key is saved and read back", Keychain.read("selftest") == "abc")
            Keychain.delete("selftest")
            check("S-050 a removed key is gone", Keychain.read("selftest") == nil)
            Keychain.delete("github")
            await ServiceReports.shared.refresh(.github, model: model, force: true)
            check("S-051 a service without a key asks for one", ServiceReports.shared.errors[.github]?.contains("Settings › Accounts") == true)
            Keychain.write("not-a-real-token", for: "github")
            await ServiceReports.shared.refresh(.github, model: model, force: true)
            check("S-051 a bad key is reported plainly", ServiceReports.shared.errors[.github]?.contains("turned the key down") == true,
                  ServiceReports.shared.errors[.github] ?? "no error")
            Keychain.delete("github")
            Keychain.write("x", for: "plausible")
            await ServiceReports.shared.refresh(.plausible, model: model, force: true)
            check("S-054 a missing site is asked for", ServiceReports.shared.errors[.plausible]?.contains("Site domain") == true)
            Keychain.delete("plausible")

            let gpu = SystemStats.gpuUtilization()
            check("GPU use reads between 0 and 100%", gpu.map { (0...1).contains($0) } ?? false)

            await TimeMachine.shared.load()
            check("Time Machine status reads without Full Disk Access", TimeMachine.shared.loaded && (!TimeMachine.shared.configured || TimeMachine.shared.destination != nil))

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
