import AppKit
import SwiftUI

// MARK: - Content

/// One page of Help. `Help.resolve` swaps `{…}` tokens for the user's own settings, such
/// as their shortcuts, so the text matches what they've set up.
struct HelpTopic: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let blocks: [HelpBlock]

    static func == (a: HelpTopic, b: HelpTopic) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
enum HelpBlock {
    case text(String)
    case heading(String)
    /// Keys on the left, what they do on the right.
    case keys([(String, String)])
    case tip(String)

    var searchText: String {
        switch self {
        case .text(let s), .heading(let s), .tip(let s): Help.resolve(s)
        case .keys(let rows): rows.map { Help.resolve($0.0) + " " + Help.resolve($0.1) }.joined(separator: " ")
        }
    }
}

@MainActor
enum Help {
    /// `{shortcut:<id>}` shows the user's own key for a shortcut in `ShortcutCatalog`
    /// (`{shortcut:recents}`).
    static func resolve(_ text: String) -> String {
        var result = text
        guard result.contains("{shortcut:") else { return result }
        while let open = result.range(of: "{shortcut:"), let close = result[open.upperBound...].firstIndex(of: "}") {
            let id = String(result[open.upperBound..<close])
            result.replaceSubrange(open.lowerBound...close, with: (id == "toggle" ? "⌃⌥D" : "(no shortcut set)"))
        }
        return result
    }

    /// The page each Settings pane's ? button opens.
    static func topic(forSettingsTab tab: String) -> String {
        switch tab {
        case "Items": "items"
        case "Accounts": "accounts"
        case "Dock": "displays"
        default: "settings"
        }
    }

    static var topicIDs: String { topics.map(\.id).joined(separator: ", ") }

    static var topics: [HelpTopic] { [
        HelpTopic(id: "getting-started", title: "Getting Started", symbol: "sparkles", blocks: [
            .text("MyDock adds a second dock: a bar that floats just above the macOS Dock with your favorite apps, folders and live widgets. It never takes focus from the app you're using, so clicking the bar acts right away."),
            .keys([
                ("Click an app", "Open it, or bring it forward"),
                ("Click a folder or widget", "Open its panel"),
                ("Drag an app or folder onto the bar", "Add it"),
                ("Drag an item along the bar", "Move it"),
                ("Right-click an item", "Open, Show in Finder, Remove from Dock"),
                ("⌃⌥D", "Show or hide the dock"),
            ]),
            .tip("Quitting asks first. Turn off \"Ask before quitting\" in Settings › General, or tick \"Don't ask again\" when it asks."),
        ]),
        HelpTopic(id: "items", title: "Apps, Folders and App Folders", symbol: "square.grid.2x2", blocks: [
            .text("Drop an app on another app to make an app folder. Click it to see its apps, rename it at the top, or right-click an app to take it back out."),
            .text("Click a folder to see what's in it, sorted by name or by date added. Drop files on a folder to move them in; hold Option to copy. MyDock never replaces a file with the same name: the new one gets a number."),
            .text("Settings › Items lists everything on the dock. Drag to reorder, add apps, folders, widgets and spaces, or remove them."),
        ]),
        HelpTopic(id: "widgets", title: "Widgets", symbol: "square.grid.3x3.topleft.filled", blocks: [
            .text("Add widgets from Settings › Items › Add Widget. Most show something live on the bar and open a panel when clicked."),
            .keys([
                ("Glance", "Clock, Date, World Clocks, Weather, Calendar, System Stats, GPU, Time Machine, Batteries"),
                ("Do", "Pomodoro, Drink Water, Progress, Notes, Reminders & Todos, Voice Memos"),
                ("Find and switch", "Search, App Switcher, Bookmarks, Downloads, File Shelf"),
                ("Tools", "Emoji, Color Picker, Converter, Quick Toggles, Sound, Now Playing, Photos, Mail"),
            ]),
            .text("Calendar, Reminders, Photos, Voice Memos, Mail and Now Playing ask for permission the first time you open them. If you said no, the widget has a button to the right page of System Settings."),
            .text("Weather comes from Open-Meteo and exchange rates from open.er-api.com. Neither needs an account. Weather sends only the city you choose."),
            .tip("Clipboard, Screenshots, Batteries, Mouse Mileage and ToolHUD use PasteLens, SnagAnything, BatteryLens, M3 Tracker and ToolHUD. Each widget offers to open its app, or to get it if it isn't installed."),
        ]),
        HelpTopic(id: "accounts", title: "Online Services", symbol: "key.fill", blocks: [
            .text("GitHub, Linear, Supabase, Plausible, Shopify, Resend, Dub, Polar, Dodo Payments, DataFast and Dropbox widgets need a key from that service. In Settings › Accounts, click \"Get a key\", make one on the service's site, paste it and click Save. Test Connection shows what the widget will show."),
            .text("Keys are kept in your Keychain, and MyDock sends each one only to its own service. Remove takes a key back out."),
            .text("The Revenue widget adds up today's sales from Shopify, Polar and Dodo Payments, per currency."),
        ]),
        HelpTopic(id: "displays", title: "Profiles and Displays", symbol: "display.2", blocks: [
            .text("A profile is a set of items with its own look. Make one in Settings › General › Profiles; switch from the menu bar menu or by right-clicking the bar."),
            .text("Each display can show a profile of its own, or no dock, in Settings › General › Displays. Bars appear and go away as you plug displays in."),
            .text("Settings › Dock places the bar above the Dock, on the left or right edge, or floating anywhere you drag it, and sets icon size, glass, corner radius, tint and a wallpaper picture."),
        ]),
        HelpTopic(id: "settings", title: "Settings", symbol: "gearshape", blocks: [
            .text("General: where MyDock shows (Dock and menu bar, either, both or neither), its appearance, asking before quitting, displays, profiles and updates."),
            .text("If you hide MyDock from both the Dock and the menu bar, open it again from Applications or Spotlight to get back to Settings."),
        ]),
        HelpTopic(id: "agents", title: "Command Line and AI Agents", symbol: "terminal", blocks: [
            .text("The `mydock` command lets scripts and AI agents like Claude read and change the dock. Run MyDock.app/Contents/MacOS/MyDock help to see every command, or MyDock mcp to use it as an MCP server."),
            .keys([
                ("mydock items list", "What's on the dock"),
                ("mydock items add --widget weather", "Add a widget"),
                ("mydock notes set \"Call the bank\" --append", "Add to the Notes widget"),
                ("mydock dock hide", "Hide the bars"),
            ]),
        ]),
    ] }
}

// MARK: - Window

@Observable
@MainActor
final class HelpState {
    var selection: String? = "getting-started"
    var query = ""
}

@MainActor
final class HelpWindow: NSObject, NSWindowDelegate {
    static let shared = HelpWindow()

    let state = HelpState()
    private(set) var window: NSWindow?

    /// Opens Help, on `topic` when given.
    func show(topic: String? = nil) {
        if let topic { state.query = ""; state.selection = topic }
        if window == nil {
            let hosting = NSHostingController(rootView: HelpView(state: state))
            hosting.sizingOptions = []
            let window = NSWindow(contentViewController: hosting)
            window.title = "\(AppInfo.name) Help"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            let screen = NSScreen.main?.visibleFrame.height ?? 800
            window.setContentSize(NSSize(width: 820, height: min(600, screen - 80)))
            window.contentMinSize = NSSize(width: 640, height: 400)
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("MyDockHelp")
            window.delegate = self
            window.center()
            self.window = window
        }
        AppPresence.willShowWindow()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct HelpView: View {
    @Bindable var state: HelpState

    private var matches: [HelpTopic] {
        let query = state.query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return Help.topics }
        return Help.topics.filter { topic in
            topic.title.lowercased().contains(query) || topic.blocks.contains { $0.searchText.lowercased().contains(query) }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(matches, selection: $state.selection) { topic in
                Label(topic.title, systemImage: topic.symbol).tag(topic.id)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .overlay {
                if matches.isEmpty { Text("No matches").foregroundStyle(.secondary) }
            }
        } detail: {
            if let topic = Help.topics.first(where: { $0.id == state.selection }) {
                HelpPage(topic: topic, query: state.query)
            } else {
                Text("Choose a topic").foregroundStyle(.secondary)
            }
        }
        .searchable(text: $state.query, placement: .sidebar, prompt: "Search Help")
        .onChange(of: state.query) {
            // Keep a matching topic on screen while searching.
            if let first = matches.first, !matches.contains(where: { $0.id == state.selection }) { state.selection = first.id }
        }
    }
}

struct HelpPage: View {
    let topic: HelpTopic
    let query: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Label(topic.title, systemImage: topic.symbol)
                    .font(.largeTitle.weight(.semibold))
                    .padding(.bottom, 4)
                ForEach(Array(topic.blocks.enumerated()), id: \.offset) { _, block in
                    view(for: block)
                }
            }
            .padding(28)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private func view(for block: HelpBlock) -> some View {
        switch block {
        case .text(let s):
            Text(Help.resolve(s)).fixedSize(horizontal: false, vertical: true)
        case .heading(let s):
            Text(Help.resolve(s)).font(.title3.weight(.semibold)).padding(.top, 8)
        case .tip(let s):
            Label { Text(Help.resolve(s)).fixedSize(horizontal: false, vertical: true) } icon: {
                Image(systemName: "lightbulb").foregroundStyle(.yellow)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        case .keys(let rows):
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    let keys = Help.resolve(row.0), what = Help.resolve(row.1)
                    let hit = !query.isEmpty && (keys + " " + what).lowercased().contains(query.lowercased())
                    GridRow {
                        Text(keys)
                            .font(.body.monospaced().weight(.medium))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                            // The same key column width in every table on every page.
                            .frame(width: 210, alignment: .leading)
                        Text(what).fixedSize(horizontal: false, vertical: true)
                    }
                    .background(hit ? Color.yellow.opacity(0.25) : .clear)
                }
            }
        }
    }
}

/// The round "?" button macOS puts in the corner of settings panes.
struct HelpButton: NSViewRepresentable {
    let topic: String

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "", target: context.coordinator, action: #selector(Coordinator.open))
        button.bezelStyle = .helpButton
        button.toolTip = "\(AppInfo.name) Help"
        button.setAccessibilityLabel("Help")
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) { context.coordinator.topic = topic }

    func makeCoordinator() -> Coordinator { Coordinator(topic: topic) }

    @MainActor
    final class Coordinator: NSObject {
        var topic: String
        init(topic: String) { self.topic = topic }
        @objc func open() { HelpWindow.shared.show(topic: topic) }
    }
}
