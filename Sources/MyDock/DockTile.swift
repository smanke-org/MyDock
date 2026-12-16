import AppKit
import SwiftUI
import MyDockKit

/// One item on the bar.
struct DockTile: View {
    let model: AppModel
    let item: DockItem
    let size: CGFloat
    @State private var showPopover = false
    @State private var hovering = false

    var body: some View {
        content
            .scaleEffect(hovering ? 1.08 : 1)
            .animation(.snappy(duration: 0.15), value: hovering)
            .onHover { hovering = $0 }
            .help(title)
            .contextMenu { menu }
            .popover(isPresented: $showPopover, arrowEdge: model.style.position.popoverEdge) { popover }
    }

    @ViewBuilder
    private var content: some View {
        switch item {
        case .app(_, let bundle, let path):
            Button { model.open(app: bundle, path: path) } label: {
                AppIcon(path: path, size: size)
                    .overlay(alignment: .bottom) {
                        if model.running.contains(bundle) {
                            Circle().fill(.primary).frame(width: 4, height: 4).alignmentGuide(.bottom) { $0[.top] - Space.xs }
                        }
                    }
            }
            .buttonStyle(.plain)
        case .folder(_, let path):
            Button { showPopover.toggle() } label: { AppIcon(path: path, size: size) }
                .buttonStyle(.plain)
        case .appFolder(_, _, let apps):
            Button { showPopover.toggle() } label: { AppFolderIcon(apps: apps, size: size) }
                .buttonStyle(.plain)
        case .widget(_, let kind):
            WidgetTile(kind: kind, size: size)
        case .spacer:
            Color.clear.frame(width: size / 2, height: size)
        }
    }

    private var title: String {
        switch item {
        case .app(_, _, let path), .folder(_, let path):
            FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
        case .appFolder(_, let name, _): name
        case .widget(_, let kind): kind.title
        case .spacer: "Space"
        }
    }

    @ViewBuilder
    private var menu: some View {
        switch item {
        case .app(_, let bundle, let path):
            Button("Open") { model.open(app: bundle, path: path) }
            Button("Show in Finder") { model.showInFinder(path) }
        case .folder(_, let path):
            Button("Open in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
        case .appFolder:
            Button("Rename…") { showPopover = true }
        default:
            EmptyView()
        }
        Divider()
        Button("Remove from Dock") { model.profile.remove(item.id) }
        Divider()
        BarMenu(model: model)
    }

    @ViewBuilder
    private var popover: some View {
        switch item {
        case .folder(_, let path): FolderStack(path: path)
        case .appFolder(let id, let name, let apps): AppFolderStack(model: model, id: id, name: name, apps: apps)
        default: EmptyView()
        }
    }
}

extension DockPosition {
    var popoverEdge: Edge {
        switch self {
        case .bottom, .floating: .top
        case .left: .trailing
        case .right: .leading
        }
    }
}

extension WidgetKind {
    var title: String {
        switch self {
        case .clock: "Clock"
        case .date: "Date"
        }
    }
}

struct AppIcon: View {
    let path: String
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: path).resolvingSymlinksInPath().path))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// A rounded tile with up to nine app icons in a grid.
struct AppFolderIcon: View {
    let apps: [AppRef]
    let size: CGFloat

    var body: some View {
        let inner = (size - Space.md) / 3
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .fill(.quaternary)
            .frame(width: size * 0.9, height: size * 0.9)
            .overlay {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(inner * 0.8), spacing: 2), count: 3), spacing: 2) {
                    ForEach(apps.prefix(9), id: \.bundleID) { AppIcon(path: $0.path, size: inner * 0.8) }
                }
            }
            .frame(width: size, height: size)
    }
}

/// The contents of a folder as a grid; click to open, drag out to move.
struct FolderStack: View {
    let path: String
    @State private var sortByDate = false

    private var files: [URL] {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: keys,
                                                                 options: [.skipsHiddenFiles])) ?? []
        if sortByDate {
            func added(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate) ?? .distantPast }
            return urls.sorted { added($0) > added($1) }
        }
        return urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text(FileManager.default.displayName(atPath: path)).font(.headline)
                Spacer()
                Picker("Sort", selection: $sortByDate) {
                    Text("Name").tag(false)
                    Text("Date Added").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            let list = files
            if list.isEmpty {
                ContentUnavailableView("Empty Folder", systemImage: "folder")
                    .frame(width: 360, height: 160)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(80), spacing: Space.sm), count: 4), spacing: Space.md) {
                        ForEach(list, id: \.self) { url in
                            FileCell(url: url)
                        }
                    }
                }
                .frame(width: 360, height: min(360, CGFloat((list.count + 3) / 4) * 92))
            }
            Button("Open in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
        }
        .padding(Space.lg)
    }
}

struct FileCell: View {
    let url: URL

    var body: some View {
        Button { NSWorkspace.shared.open(url) } label: {
            VStack(spacing: Space.xs) {
                AppIcon(path: url.path, size: 48)
                Text(url.lastPathComponent)
                    .font(.caption)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 80)
            }
        }
        .buttonStyle(.plain)
        .onDrag { NSItemProvider(object: url as NSURL) }
        .help(url.lastPathComponent)
    }
}

/// An app folder's apps, with its name editable.
struct AppFolderStack: View {
    let model: AppModel
    let id: UUID
    @State var name: String
    let apps: [AppRef]

    init(model: AppModel, id: UUID, name: String, apps: [AppRef]) {
        self.model = model
        self.id = id
        _name = State(initialValue: name)
        self.apps = apps
    }

    var body: some View {
        VStack(spacing: Space.md) {
            TextField("Folder name", text: $name)
                .textFieldStyle(.plain)
                .font(.headline)
                .multilineTextAlignment(.center)
                .onSubmit { model.profile.rename(id, to: name) }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(80), spacing: Space.sm), count: min(4, max(1, apps.count))), spacing: Space.md) {
                ForEach(apps, id: \.bundleID) { app in
                    Button { model.open(app: app.bundleID, path: app.path) } label: {
                        VStack(spacing: Space.xs) {
                            AppIcon(path: app.path, size: 48)
                            Text(FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: ""))
                                .font(.caption).lineLimit(1).frame(width: 80)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Remove from Folder") { removeFromFolder(app) }
                    }
                }
            }
        }
        .padding(Space.lg)
        .onDisappear { model.profile.rename(id, to: name) }
    }

    /// Takes an app out of the folder and back onto the dock next to it.
    private func removeFromFolder(_ app: AppRef) {
        guard let at = model.profile.items.firstIndex(where: { $0.id == id }),
              case .appFolder(_, let n, var list) = model.profile.items[at] else { return }
        list.removeAll { $0.bundleID == app.bundleID }
        var profile = model.profile
        if list.count <= 1 {
            profile.items[at] = list.first.map { .app(id: id, bundleID: $0.bundleID, path: $0.path) } ?? .spacer(id: id)
            if list.isEmpty { profile.remove(id) }
        } else {
            profile.items[at] = .appFolder(id: id, name: n, apps: list)
        }
        profile.insert(.app(bundleID: app.bundleID, path: app.path), at: at + 1)
        model.profile = profile
    }
}

/// Built-in widgets. More kinds arrive in later milestones.
struct WidgetTile: View {
    let kind: WidgetKind
    let size: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 0) {
                switch kind {
                case .clock:
                    Text(context.date, format: .dateTime.hour().minute())
                        .font(.system(size: size * 0.32, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(context.date, format: .dateTime.weekday(.wide))
                        .font(.system(size: size * 0.18))
                        .foregroundStyle(.secondary)
                case .date:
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
    }
}
