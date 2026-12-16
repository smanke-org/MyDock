import AppKit
import SwiftUI
import MyDockKit

extension WidgetKind {
    var title: String {
        switch self {
        case .clock: "Clock"
        case .date: "Date"
        case .bookmarks: "Bookmarks"
        case .shelf: "File Shelf"
        case .downloads: "Downloads"
        case .search: "Search"
        case .switcher: "App Switcher"
        case .worldClock: "World Clocks"
        case .calendar: "Calendar & Meetings"
        case .reminders: "Reminders & Todos"
        case .weather: "Weather"
        case .nowPlaying: "Now Playing"
        case .systemStats: "System Stats"
        case .gpu: "GPU"
        case .timeMachine: "Time Machine"
        case .toggles: "Quick Toggles"
        case .audio: "Sound"
        case .pomodoro: "Pomodoro"
        case .water: "Drink Water"
        case .progress: "Progress"
        case .notes: "Notes"
        case .emoji: "Emoji"
        case .colorPicker: "Color Picker"
        case .converter: "Converter"
        case .voiceMemo: "Voice Memos"
        case .photos: "Photos"
        case .mail: "Mail"
        case .clipboard: "Clipboard"
        case .screenshots: "Screenshots"
        case .batteries: "Batteries"
        case .mileage: "Mouse Mileage"
        case .toolhud: "ToolHUD"
        case .revenue: "Revenue"
        default: service?.title ?? rawValue
        }
    }

    var symbol: String {
        switch self {
        case .clock: "clock"
        case .date: "calendar"
        case .bookmarks: "bookmark.fill"
        case .shelf: "tray.full.fill"
        case .downloads: "arrow.down.circle.fill"
        case .search: "magnifyingglass"
        case .switcher: "square.stack.3d.up.fill"
        case .worldClock: "globe"
        case .calendar: "calendar"
        case .reminders: "checklist"
        case .weather: "cloud.sun.fill"
        case .nowPlaying: "music.note"
        case .systemStats: "cpu"
        case .gpu: "rectangle.3.group"
        case .timeMachine: "clock.arrow.trianglehead.counterclockwise.rotate.90"
        case .toggles: "switch.2"
        case .audio: "speaker.wave.2.fill"
        case .pomodoro: "timer"
        case .water: "drop.fill"
        case .progress: "chart.bar.fill"
        case .notes: "note.text"
        case .emoji: "face.smiling"
        case .colorPicker: "eyedropper"
        case .converter: "arrow.left.arrow.right"
        case .voiceMemo: "mic.fill"
        case .photos: "photo.on.rectangle"
        case .mail: "envelope.fill"
        case .clipboard: "doc.on.clipboard"
        case .screenshots: "camera.viewfinder"
        case .batteries: "battery.75percent"
        case .mileage: "computermouse"
        case .toolhud: "circle.grid.cross"
        case .revenue: "dollarsign.circle.fill"
        case .github: "chevron.left.forwardslash.chevron.right"
        case .linear: "line.3.horizontal.decrease.circle"
        case .supabase: "cylinder.split.1x2"
        case .plausible, .datafast: "chart.line.uptrend.xyaxis"
        case .shopify: "bag.fill"
        case .resend: "paperplane.fill"
        case .dub: "link"
        case .polar, .dodo: "creditcard.fill"
        case .dropbox: "shippingbox.fill"
        }
    }
}

/// The widget's face on the bar.
struct WidgetTile: View {
    let model: AppModel
    let kind: WidgetKind
    let size: CGFloat

    var body: some View {
        switch kind {
        case .clock, .date:
            TimelineView(.everyMinute) { context in
                VStack(spacing: 0) {
                    if kind == .clock {
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: size * 0.32, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(context.date, format: .dateTime.weekday(.wide))
                            .font(.system(size: size * 0.18))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(context.date, format: .dateTime.month(.abbreviated))
                            .font(.system(size: size * 0.2, weight: .semibold))
                            .foregroundStyle(.red)
                            .textCase(.uppercase)
                        Text(context.date, format: .dateTime.day())
                            .font(.system(size: size * 0.46, weight: .medium, design: .rounded))
                    }
                }
                .frame(minWidth: size, minHeight: size)
                .padding(.horizontal, kind == .clock ? Space.xs : 0)
            }
        case .weather: WeatherFace(model: model, size: size)
        case .pomodoro: PomodoroFace(model: model, size: size)
        case .water: WaterFace(model: model, size: size)
        case .systemStats: SystemStatsFace(size: size)
        case .gpu: GPUFace(size: size)
        case .timeMachine: TimeMachineFace(size: size)
        case .nowPlaying: NowPlayingFace(size: size)
        case .calendar: CalendarFace(size: size)
        case .batteries: BatteriesFace(size: size)
        case .mileage: MileageFace(size: size)
        case .revenue: RevenueFace(model: model, size: size)
        case _ where kind.service != nil: ServiceFace(model: model, kind: kind.service!, size: size)
        default:
            SymbolTile(symbol: kind.symbol, size: size)
                .overlay(alignment: .topTrailing) {
                    if kind == .shelf, !model.layout.shelf.isEmpty {
                        Text("\(model.layout.shelf.count)")
                            .font(.caption2.bold())
                            .foregroundStyle(Palette.onAccent)
                            .padding(.horizontal, Space.xs)
                            .background(Capsule().fill(.tint))
                    }
                }
        }
    }

    @ViewBuilder
    static func panel(_ kind: WidgetKind, model: AppModel) -> some View {
        switch kind {
        case .bookmarks: BookmarksPanel(model: model)
        case .shelf: ShelfPanel(model: model)
        case .downloads: FolderStack(path: NSHomeDirectory() + "/Downloads", byDate: true)
        case .search: SearchPanel(model: model)
        case .switcher: SwitcherPanel(model: model)
        case .worldClock: WorldClockPanel(model: model)
        case .calendar: CalendarPanel()
        case .reminders: RemindersPanel(model: model)
        case .weather: WeatherPanel(model: model)
        case .nowPlaying: NowPlayingPanel()
        case .systemStats: SystemStatsPanel()
        case .gpu: GPUPanel()
        case .timeMachine: TimeMachinePanel()
        case .toggles: TogglesPanel()
        case .audio: AudioPanel()
        case .pomodoro: PomodoroPanel(model: model)
        case .water: WaterPanel(model: model)
        case .progress: ProgressPanel(model: model)
        case .notes: NotesPanel(model: model)
        case .emoji: EmojiPanel(model: model)
        case .colorPicker: ColorPickerPanel(model: model)
        case .converter: ConverterPanel(model: model)
        case .voiceMemo: VoiceMemoPanel()
        case .photos: PhotosPanel()
        case .mail: MailPanel()
        case .clipboard: ClipboardPanel()
        case .screenshots: ScreenshotsPanel()
        case .batteries: BatteriesPanel()
        case .mileage: MileagePanel()
        case .toolhud: ToolHUDPanel()
        case .revenue: RevenuePanel(model: model)
        case _ where kind.service != nil: ServicePanel(model: model, kind: kind.service!)
        default: EmptyView()
        }
    }
}

/// A widget face: an SF Symbol on a soft rounded square, the size of an app icon.
struct SymbolTile: View {
    let symbol: String
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .fill(Palette.accent.gradient)
            .frame(width: size * 0.84, height: size * 0.84)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.4, weight: .medium))
                    .foregroundStyle(Palette.onAccent)
            }
            .frame(width: size, height: size)
    }
}

// MARK: Bookmarks

struct BookmarksPanel: View {
    let model: AppModel
    @State private var address = ""
    @State private var invalid = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Bookmarks").font(.headline)
            if model.layout.bookmarks.isEmpty {
                Text("Add a web address below to keep it one click away.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(width: 280, alignment: .leading)
            } else {
                VStack(spacing: Space.xs) {
                    ForEach(model.layout.bookmarks) { b in
                        Button { if let u = URL(string: b.url) { NSWorkspace.shared.open(u) } } label: {
                            HStack(spacing: Space.sm) {
                                Favicon(url: b.url)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(b.title).lineLimit(1)
                                    Text(b.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Copy Address") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(b.url, forType: .string)
                            }
                            Button("Remove Bookmark") { model.layout.bookmarks.removeAll { $0.id == b.id } }
                        }
                    }
                }
                .frame(width: 280)
            }
            HStack {
                TextField("example.com", text: $address)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("Add", action: add).disabled(address.isEmpty)
            }
            if invalid {
                Text("That isn't a web address.").font(.caption).foregroundStyle(.red)
            }
        }
        .padding(Space.lg)
        .frame(width: 312)
    }

    private func add() {
        guard let url = Bookmark.normalized(address) else { invalid = true; return }
        invalid = false
        model.layout.bookmarks.append(Bookmark(title: Bookmark.defaultTitle(for: url), url: url))
        address = ""
    }
}

/// The site's own /favicon.ico, cached for the session. No third-party favicon service.
struct Favicon: View {
    let url: String
    @State private var image: NSImage?
    private static var cache: [String: NSImage] = [:]

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable() } else { Image(systemName: "globe").foregroundStyle(.secondary) }
        }
        .frame(width: 16, height: 16)
        .task(id: url) {
            guard let base = URL(string: url), let host = base.host, let scheme = base.scheme,
                  let icon = URL(string: "\(scheme)://\(host)/favicon.ico") else { return }
            if let cached = Self.cache[host] { image = cached; return }
            if let (data, _) = try? await URLSession.shared.data(from: icon), let img = NSImage(data: data), img.isValid {
                Self.cache[host] = img
                image = img
            }
        }
    }
}

// MARK: File Shelf

struct ShelfPanel: View {
    let model: AppModel

    private var files: [URL] {
        model.layout.shelf.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text("File Shelf").font(.headline)
                Spacer()
                if !model.layout.shelf.isEmpty {
                    Button("Clear") { model.layout.shelf = [] }.buttonStyle(.borderless)
                }
            }
            let list = files
            if list.isEmpty {
                Text("Drop files on the shelf to hold them here, then drag them out wherever you need them.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(width: 328, alignment: .leading)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(80), spacing: Space.sm), count: 4), spacing: Space.md) {
                    ForEach(list, id: \.self) { url in
                        FileCell(url: url)
                            .contextMenu {
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                Button("Remove from Shelf") { model.layout.shelf.removeAll { $0 == url.path } }
                            }
                    }
                }
                Text("Files stay where they are; the shelf only points to them.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(Space.lg)
        .onAppear {
            // Forget files that were moved or deleted.
            let kept = model.layout.shelf.filter { FileManager.default.fileExists(atPath: $0) }
            if kept != model.layout.shelf { model.layout.shelf = kept }
        }
    }
}

// MARK: Search

/// Finds apps and files with Spotlight. Return opens the first result.
struct SearchPanel: View {
    let model: AppModel
    @State private var text = ""
    @State private var results: [URL] = []
    @State private var query = SpotlightSearch()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            TextField("Search apps and files", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { if let first = results.first { open(first) } }
                .onChange(of: text) { _, t in query.run(t) { results = $0 } }
            if !results.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(results, id: \.self) { url in
                            Button { open(url) } label: {
                                HStack(spacing: Space.sm) {
                                    AppIcon(path: url.path, size: 24)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(FileManager.default.displayName(atPath: url.path)).lineLimit(1)
                                        Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, Space.xs)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onDrag { NSItemProvider(object: url as NSURL) }
                        }
                    }
                }
                .frame(height: min(320, CGFloat(results.count) * 40))
            } else if !text.isEmpty {
                Text("No results").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(Space.lg)
        .frame(width: 360)
        .onAppear {
            // Typing needs MyDock to be the active app while the panel is open.
            NSApp.activate()
            focused = true
        }
        .onDisappear { query.stop() }
    }

    private func open(_ url: URL) {
        NSWorkspace.shared.open(url)
        text = ""
    }
}

/// A Spotlight query for names that contain the text; apps first.
@MainActor
final class SpotlightSearch {
    private var query: NSMetadataQuery?
    private var observer: Any?

    func run(_ text: String, results: @escaping ([URL]) -> Void) {
        stop()
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { results([]); return }
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*\(t)*")
        q.searchScopes = [NSMetadataQueryLocalComputerScope]
        q.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemLastUsedDateKey, ascending: false)]
        onResults = results
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.gathered() }
        }
        query = q
        q.start()
    }

    private var onResults: (([URL]) -> Void)?

    private func gathered() {
        guard let q = query else { return }
        q.disableUpdates()
        var urls: [URL] = []
        for i in 0..<min(q.resultCount, 200) {
            if let item = q.result(at: i) as? NSMetadataItem, let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                urls.append(URL(fileURLWithPath: path))
            }
        }
        let apps = urls.filter { $0.pathExtension == "app" }
        let rest = urls.filter { $0.pathExtension != "app" && !$0.path.contains("/Library/") }
        onResults?(Array((apps + rest).prefix(30)))
        q.stop()
    }

    func stop() {
        query?.stop()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        query = nil
        observer = nil
    }
}

// MARK: App switcher

struct SwitcherPanel: View {
    let model: AppModel

    private var apps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleURL != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Running Apps").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(72), spacing: Space.sm), count: 5), spacing: Space.md) {
                ForEach(apps, id: \.processIdentifier) { app in
                    Button {
                        if NSEvent.modifierFlags.contains(.option) { app.hide() } else { app.activate() }
                    } label: {
                        VStack(spacing: Space.xs) {
                            AppIcon(path: app.bundleURL!.path, size: 40)
                                .opacity(app.isHidden ? 0.5 : 1)
                            Text(app.localizedName ?? "").font(.caption).lineLimit(1).frame(width: 72)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Show") { app.unhide(); app.activate() }
                        Button("Hide") { app.hide() }
                        Divider()
                        Button("Quit") { app.terminate() }
                    }
                }
            }
            Text("Click to switch, Option-click to hide, right-click to quit.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(Space.lg)
    }
}

/// The calendar tile: today's date, with a dot when a meeting is coming up within the hour.
struct CalendarFace: View {
    let size: CGFloat
    private var ev: Events { .shared }

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let next = ev.events.first { $0.startDate > ctx.date && !$0.isAllDay }
            VStack(spacing: 0) {
                Image(systemName: "calendar").font(.system(size: size * 0.3)).foregroundStyle(.red)
                if let next, next.startDate.timeIntervalSince(ctx.date) < 3600 {
                    Text(next.startDate, format: .dateTime.hour().minute())
                        .font(.system(size: size * 0.18, weight: .semibold)).monospacedDigit()
                } else {
                    Text("\(ev.events.filter { Calendar.current.isDateInToday($0.startDate) }.count) today")
                        .font(.system(size: size * 0.16)).foregroundStyle(.secondary)
                }
            }
            .frame(width: size, height: size)
        }
        .task { await ev.loadEvents() }
    }
}
