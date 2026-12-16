import AppKit
import SwiftUI
import MyDockKit

/// Talks to Steve's other apps through the command line each one ships inside its bundle
/// (`<App>.app/Contents/MacOS/<App> <command> --json`). The app must be running to answer.
struct OwnApp: Sendable {
    let name: String
    let bundleID: String
    let repo: String

    static let pasteLens = OwnApp(name: "PasteLens", bundleID: "com.smanke.PasteLens", repo: "PasteLens")
    static let snag = OwnApp(name: "SnagAnything", bundleID: "com.smanke.CaptureLens", repo: "SnagAnything")
    static let batteryLens = OwnApp(name: "BatteryLens", bundleID: "com.smanke.BatteryLens", repo: "BatteryLens")
    static let m3 = OwnApp(name: "M3 Tracker", bundleID: "com.smanke.MouseMileage", repo: "M3")
    static let toolHUD = OwnApp(name: "ToolHUD", bundleID: "com.smanke.ToolHUD", repo: "ToolHUD")

    enum Failure: Error, Equatable { case notInstalled, notRunning, failed(String) }

    var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
    var isInstalled: Bool { url != nil }
    var downloadPage: URL { URL(string: "https://github.com/smanke-org/\(repo)/releases/latest")! }

    private var binary: URL? {
        guard let url, let exe = Bundle(url: url)?.executableURL else { return nil }
        return exe
    }

    /// Runs a command off the main thread and decodes its JSON reply.
    func run<T: Decodable & Sendable>(_ args: [String], as type: T.Type) async -> Result<T, Failure> {
        guard let bin = binary else { return .failure(.notInstalled) }
        let out = await Task.detached { () -> (Int32, Data) in
            let p = Process()
            p.executableURL = bin
            p.arguments = args + ["--json"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = Pipe()
            do { try p.run() } catch { return (1, Data()) }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (p.terminationStatus, data)
        }.value
        if out.0 == 4 { return .failure(.notRunning) }
        guard out.0 == 0 else { return .failure(.failed(String(data: out.1, encoding: .utf8) ?? "exit \(out.0)")) }
        do { return .success(try JSONDecoder().decode(T.self, from: out.1)) } catch { return .failure(.failed("\(error)")) }
    }

    /// For commands whose reply we don't need.
    @discardableResult
    func run(_ args: [String]) async -> Bool {
        if case .success = await run(args, as: Ignored.self) { return true }
        return false
    }

    nonisolated struct Ignored: Decodable, Sendable, Equatable {}

    func launch() {
        guard let url else { return }
        let c = NSWorkspace.OpenConfiguration()
        c.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: c)
    }
}

/// What a widget shows when its app is missing or not running.
struct OwnAppProblem: View {
    let app: OwnApp
    let failure: OwnApp.Failure
    var retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            switch failure {
            case .notInstalled:
                Text("This widget uses \(app.name), which isn't installed.").font(.callout)
                Button("Get \(app.name)") { NSWorkspace.shared.open(app.downloadPage) }
            case .notRunning:
                Text("\(app.name) isn't running.").font(.callout)
                Button("Open \(app.name)") {
                    app.launch()
                    Task { try? await Task.sleep(for: .seconds(2)); retry() }
                }
            case .failed(let why):
                Text("\(app.name) didn't answer.").font(.callout)
                Text(why).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                Button("Try Again", action: retry)
            }
        }
        .frame(width: 280, alignment: .leading)
    }
}

// MARK: Clipboard (PasteLens)

nonisolated struct ClipList: Decodable, Sendable {
    nonisolated struct Clip: Decodable, Sendable, Identifiable { var id: String; var title: String; var kind: String; var app: String?; var copied: String }
    var clips: [Clip]
}

struct ClipboardPanel: View {
    @State private var clips: [ClipList.Clip] = []
    @State private var failure: OwnApp.Failure?
    @State private var search = ""
    @State private var copied: String?
    private let app = OwnApp.pasteLens

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                Text("Clipboard").font(.headline)
                Spacer()
                Button("Open PasteLens") { Task { await app.run(["open", "history"]) } }.buttonStyle(.borderless)
            }
            if let failure {
                OwnAppProblem(app: app, failure: failure) { Task { await load() } }
            } else {
                TextField("Search clippings", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await load() } }
                    .onChange(of: search) { Task { try? await Task.sleep(for: .seconds(0.3)); await load() } }
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(clips) { c in
                            Button { Task { if await app.run(["clips", "copy", c.id]) { copied = c.id } } } label: {
                                HStack(spacing: Space.sm) {
                                    Image(systemName: Self.symbol(c.kind)).frame(width: 16).foregroundStyle(.secondary)
                                    Text(c.title).lineLimit(1)
                                    Spacer()
                                    if copied == c.id { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                }
                                .padding(.vertical, Space.xs)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(c.app.map { "From \($0). Click to copy." } ?? "Click to copy.")
                        }
                    }
                }
                .frame(height: 280)
                Text("Click a clipping to put it on the clipboard.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(Space.lg)
        .frame(width: 340)
        .task { await load() }
        .onAppear { NSApp.activate() }
    }

    private func load() async {
        var args = ["clips", "list", "--limit", "25"]
        if !search.isEmpty { args += ["--search", search] }
        switch await app.run(args, as: ClipList.self) {
        case .success(let r): clips = r.clips; failure = nil
        case .failure(let f): failure = f
        }
    }

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "url": "link"
        case "image": "photo"
        case "file", "files": "doc"
        case "rich": "textformat"
        case "color": "paintpalette"
        default: "text.alignleft"
        }
    }
}

// MARK: Screenshots (SnagAnything)

nonisolated struct CaptureList: Decodable, Sendable {
    nonisolated struct Capture: Decodable, Sendable, Identifiable { var id: String; var name: String; var kind: String; var created: String }
    var captures: [Capture]
}

struct ScreenshotsPanel: View {
    @State private var captures: [CaptureList.Capture] = []
    @State private var thumbs: [String: NSImage] = [:]
    @State private var failure: OwnApp.Failure?
    private let app = OwnApp.snag

    static var cache: URL {
        let u = URL.cachesDirectory.appending(path: "MyDock/Captures", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text("Screenshots").font(.headline)
                Spacer()
                Button("Open Library") { Task { await app.run(["library", "open"]) } }.buttonStyle(.borderless)
            }
            if let failure {
                OwnAppProblem(app: app, failure: failure) { Task { await load() } }
            } else {
                HStack {
                    captureButton("Area", "rectangle.dashed", "area")
                    captureButton("Window", "macwindow", "window")
                    captureButton("Screen", "display", "screen")
                    Button { Task { await app.run(["capture", "palette"]) } } label: { Label("More", systemImage: "ellipsis.circle") }
                }
                .labelStyle(.iconOnly)
                .controlSize(.large)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: Space.sm), count: 3), spacing: Space.sm) {
                    ForEach(captures) { c in
                        let file = Self.cache.appending(path: "\(c.id).png")
                        VStack(spacing: Space.xs) {
                            Group {
                                if let img = thumbs[c.id] { Image(nsImage: img).resizable().scaledToFill() }
                                else { Rectangle().fill(.quaternary) }
                            }
                            .frame(width: 104, height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(c.name).font(.caption).lineLimit(1).frame(width: 104)
                        }
                        .onDrag { NSItemProvider(contentsOf: file) ?? NSItemProvider() }
                        .onTapGesture(count: 2) { Task { await app.run(["library", "open", c.id]) } }
                        .help("Drag into any app. Double-click to open in SnagAnything.")
                    }
                }
            }
        }
        .padding(Space.lg)
        .frame(width: 360)
        .task { await load() }
    }

    private func captureButton(_ title: String, _ symbol: String, _ mode: String) -> some View {
        Button { Task { await app.run(["capture", "start", "--mode", mode]) } } label: { Label(title, systemImage: symbol) }
            .help("Capture \(title.lowercased())")
    }

    private func load() async {
        switch await app.run(["captures", "list", "--limit", "9", "--kind", "region"], as: CaptureList.self) {
        case .failure(let f): failure = f
        case .success(var r):
            if r.captures.isEmpty, case .success(let all) = await app.run(["captures", "list", "--limit", "9"], as: CaptureList.self) { r = all }
            failure = nil
            captures = r.captures
            for c in r.captures {
                let file = Self.cache.appending(path: "\(c.id).png")
                if !FileManager.default.fileExists(atPath: file.path) {
                    await app.run(["captures", "export", c.id, "--to", file.path, "--overwrite"])
                }
                thumbs[c.id] = NSImage(contentsOf: file)
            }
        }
    }
}

// MARK: Batteries (BatteryLens)

nonisolated struct DeviceList: Decodable, Sendable {
    nonisolated struct Device: Decodable, Sendable, Identifiable {
        var id: String; var name: String; var kind: String; var level: Int?; var levels: String?
        var charging: Bool?; var connected: Bool?; var hidden: Bool?; var forecast: String?
    }
    var devices: [Device]
}

@Observable
@MainActor
final class Batteries {
    static let shared = Batteries()
    var devices: [DeviceList.Device] = []
    var failure: OwnApp.Failure?
    private var loadedAt: Date?

    func load(force: Bool = false) async {
        if !force, let at = loadedAt, Date().timeIntervalSince(at) < 120 { return }
        switch await OwnApp.batteryLens.run(["devices", "list"], as: DeviceList.self) {
        case .success(let r):
            devices = r.devices.filter { $0.connected == true && $0.hidden != true }
            failure = nil
            loadedAt = Date()
        case .failure(let f): failure = f
        }
    }

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "mac": "laptopcomputer"
        case "earbuds": "airpodspro"
        case "keyboard": "keyboard"
        case "mouse": "computermouse"
        case "trackpad": "rectangle.and.hand.point.up.left"
        case "phone": "iphone"
        case "watch": "applewatch"
        case "headphones": "headphones"
        case "controller": "gamecontroller"
        default: "battery.75percent"
        }
    }
}

struct BatteriesFace: View {
    let size: CGFloat
    private var b: Batteries { .shared }

    var body: some View {
        let lowest = b.devices.compactMap(\.level).min()
        VStack(spacing: 0) {
            Image(systemName: lowest.map { $0 <= 20 ? "battery.25percent" : "battery.75percent" } ?? "battery.100percent")
                .font(.system(size: size * 0.34))
                .foregroundStyle((lowest ?? 100) <= 20 ? .red : .green)
            if let lowest {
                Text("\(lowest)%").font(.system(size: size * 0.2, weight: .semibold, design: .rounded)).monospacedDigit()
            }
        }
        .frame(width: size, height: size)
        .task {
            while !Task.isCancelled {
                await b.load(force: true)
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }
}

struct BatteriesPanel: View {
    private var b: Batteries { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text("Batteries").font(.headline)
                Spacer()
                Button("Refresh") {
                    Task {
                        await OwnApp.batteryLens.run(["devices", "refresh"])
                        try? await Task.sleep(for: .seconds(3))
                        await b.load(force: true)
                    }
                }
                .buttonStyle(.borderless)
            }
            if let f = b.failure {
                OwnAppProblem(app: .batteryLens, failure: f) { Task { await b.load(force: true) } }
            } else {
                ForEach(b.devices) { d in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(spacing: Space.sm) {
                            Image(systemName: Batteries.symbol(d.kind)).frame(width: 20)
                            Text(d.name).lineLimit(1)
                            Spacer()
                            if d.charging == true { Image(systemName: "bolt.fill").foregroundStyle(.green) }
                            Text(d.levels ?? d.level.map { "\($0)%" } ?? "—").foregroundStyle(.secondary).monospacedDigit()
                        }
                        if let l = d.level {
                            ProgressView(value: Double(l) / 100).tint(l <= 20 ? .red : .green)
                        }
                        if let fc = d.forecast { Text(fc).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .padding(Space.lg)
        .frame(width: 320)
        .task { await b.load(force: true) }
    }
}

// MARK: Mouse Mileage (M3 Tracker)

nonisolated struct MileageTotals: Decodable, Sendable {
    nonisolated struct Row: Decodable, Sendable {
        var scope: String; var miles: Double?; var scrollMiles: Double?
        var leftClicks: Int?; var rightClicks: Int?; var keystrokes: Int?; var macs: Int?; var available: Bool?
    }
    var totals: [Row]
}

nonisolated struct MileageHistory: Decodable, Sendable {
    nonisolated struct Bucket: Decodable, Sendable { var miles: Double; var scrollMiles: Double }
    var buckets: [Bucket]
}

@Observable
@MainActor
final class Mileage {
    static let shared = Mileage()
    var thisMac: MileageTotals.Row?
    var allMacs: MileageTotals.Row?
    /// Pointer miles per hour today, every Mac combined.
    var todayHours: [Double] = []
    var failure: OwnApp.Failure?

    /// The total the face shows: All Macs when several Macs sync, else this Mac's.
    var headline: MileageTotals.Row? { (allMacs?.available == true && (allMacs?.macs ?? 0) > 1) ? allMacs : thisMac }
    var today: Double { todayHours.reduce(0, +) }

    func load() async {
        switch await OwnApp.m3.run(["totals", "show"], as: MileageTotals.self) {
        case .success(let r):
            thisMac = r.totals.first { $0.scope == "This Mac" }
            allMacs = r.totals.first { $0.scope == "All Macs" }
            failure = nil
        case .failure(let f):
            failure = f
            return
        }
        if case .success(let h) = await OwnApp.m3.run(["history", "show", "--chart", "today"], as: MileageHistory.self) {
            todayHours = h.buckets.map(\.miles)
        }
    }

    static func miles(_ m: Double?) -> String {
        guard let m else { return "—" }
        return m.formatted(.number.precision(.fractionLength(m < 10 ? 2 : 1))) + " mi"
    }
}

struct MileageFace: View {
    let size: CGFloat
    private var m: Mileage { .shared }

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "computermouse").font(.system(size: size * 0.2)).foregroundStyle(.secondary)
            Text(m.headline?.miles.map { $0.formatted(.number.precision(.fractionLength($0 < 100 ? 1 : 0))) } ?? "—")
                .font(.system(size: size * 0.26, weight: .semibold, design: .rounded)).monospacedDigit()
                .minimumScaleFactor(0.6).lineLimit(1)
            Text("miles").font(.system(size: size * 0.14)).foregroundStyle(.secondary)
        }
        .frame(width: size, height: size)
        .task {
            while !Task.isCancelled {
                await m.load()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }
}

struct MileagePanel: View {
    private var m: Mileage { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Mouse Mileage").font(.headline)
            if let f = m.failure {
                OwnAppProblem(app: .m3, failure: f) { Task { await m.load() } }
            } else {
                HStack { Text("Today"); Spacer(); Text(Mileage.miles(m.today)).monospacedDigit().foregroundStyle(.secondary) }
                HStack(alignment: .bottom, spacing: 2) {
                    let peak = max(m.todayHours.max() ?? 0, 0.001)
                    ForEach(Array(m.todayHours.enumerated()), id: \.offset) { _, v in
                        RoundedRectangle(cornerRadius: 2).fill(.tint).frame(width: 8, height: max(2, 40 * v / peak))
                    }
                }
                .frame(height: 40, alignment: .bottom)
                Divider()
                ForEach([m.thisMac, m.allMacs.flatMap { ($0.available == true && ($0.macs ?? 0) > 1) ? $0 : nil }].compactMap { $0 }, id: \.scope) { row in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(row.scope == "All Macs" ? "All Macs (\(row.macs ?? 0))" : "This Mac").font(.subheadline.weight(.semibold))
                        HStack { Text("Pointer"); Spacer(); Text(Mileage.miles(row.miles)).monospacedDigit().foregroundStyle(.secondary) }
                        HStack { Text("Scrolled"); Spacer(); Text(Mileage.miles(row.scrollMiles)).monospacedDigit().foregroundStyle(.secondary) }
                        HStack { Text("Clicks"); Spacer(); Text(((row.leftClicks ?? 0) + (row.rightClicks ?? 0)).formatted()).monospacedDigit().foregroundStyle(.secondary) }
                        HStack { Text("Keystrokes"); Spacer(); Text((row.keystrokes ?? 0).formatted()).monospacedDigit().foregroundStyle(.secondary) }
                    }
                }
                Button("Open Charts") { Task { await OwnApp.m3.run(["charts", "open", "by-day"]) } }
            }
        }
        .padding(Space.lg)
        .frame(width: 300)
        .task { await m.load() }
    }
}

// MARK: ToolHUD

nonisolated struct HUDButtons: Decodable, Sendable {
    nonisolated struct Button: Decodable, Sendable, Identifiable { var id: String; var name: String; var symbol: String?; var does: String?; var ring: String? }
    var buttons: [Button]
}

struct ToolHUDPanel: View {
    @State private var buttons: [HUDButtons.Button] = []
    @State private var failure: OwnApp.Failure?
    private let app = OwnApp.toolHUD

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text("ToolHUD").font(.headline)
                Spacer()
                Button("Show Ring") { Task { await app.run(["hud", "show"]) } }.buttonStyle(.borderless)
            }
            if let failure {
                OwnAppProblem(app: app, failure: failure) { Task { await load() } }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(76), spacing: Space.sm), count: 4), spacing: Space.md) {
                    ForEach(buttons.filter { ($0.ring ?? "usual") == "usual" }) { b in
                        Button { Task { await app.run(["buttons", "run", b.id]) } } label: {
                            VStack(spacing: Space.xs) {
                                SymbolTile(symbol: b.symbol ?? "circle.grid.cross", size: 40)
                                Text(b.name).font(.caption).lineLimit(2).multilineTextAlignment(.center).frame(width: 76)
                            }
                        }
                        .buttonStyle(.plain)
                        .help(b.does ?? b.name)
                    }
                }
                Text("Your ToolHUD buttons. Click one to run it.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(Space.lg)
        .frame(width: 360)
        .task { await load() }
    }

    private func load() async {
        switch await app.run(["buttons", "list"], as: HUDButtons.self) {
        case .success(let r): buttons = r.buttons; failure = nil
        case .failure(let f): failure = f
        }
    }
}
