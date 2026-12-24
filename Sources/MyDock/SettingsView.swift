import AppKit
import SwiftUI
import UniformTypeIdentifiers
import MyDockKit

/// The Settings window, opened from the menu bar item or the dock's right-click menu.
/// MyDock has no main window, so it hosts the view itself.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    var model: AppModel?
    private(set) var window: NSWindow?

    func show() {
        guard let model else { return }
        if window == nil {
            let tabs = SettingsTabs(model: model)
            let w = NSWindow(contentViewController: tabs)
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.toolbarStyle = .preference
            w.setContentSize(NSSize(width: 560, height: 560))
            w.contentMinSize = NSSize(width: 520, height: 360)
            w.setFrameAutosaveName("MyDockSettings")
            w.isReleasedWhenClosed = false
            window = w
        }
        (window?.contentViewController as? SettingsTabs)?.select(model.settingsTab)
        AppPresence.willShowWindow()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        if window?.frameAutosaveName.isEmpty == false, window?.frame.origin == .zero { window?.center() }
    }
}

/// One toolbar item per tab, the standard Settings look. The window keeps the size you drag
/// it to; each tab's Form scrolls inside it.
final class SettingsTabs: NSTabViewController {
    private let model: AppModel
    private var observing = false

    init(model: AppModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        for tab in SettingsTab.allCases {
            let host = NSHostingController(rootView: SettingsPage(tab: tab).environment(model).themed())
            // No preferredContentSize: it fights a resizable window into a layout loop.
            host.sizingOptions = []
            let item = NSTabViewItem(viewController: host)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.title)
            item.identifier = tab.rawValue
            addTabViewItem(item)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func select(_ tab: SettingsTab) {
        if let i = tabViewItems.firstIndex(where: { $0.identifier as? String == tab.rawValue }), selectedTabViewItemIndex != i {
            selectedTabViewItemIndex = i
        }
        view.window?.title = tab.title
        watch()
    }

    /// Follows model.settingsTab, which Accounts links and `mydock open settings --tab` set.
    private func watch() {
        guard !observing else { return }
        observing = true
        withObservationTracking { _ = model.settingsTab } onChange: {
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.observing = false
                self.select(self.model.settingsTab)
            }
        }
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        guard let id = tabViewItem?.identifier as? String, let tab = SettingsTab(rawValue: id) else { return }
        if model.settingsTab != tab { model.settingsTab = tab }
        view.window?.title = tab.title
    }
}

/// One tab's grouped Form.
struct SettingsPage: View {
    let tab: SettingsTab

    var body: some View {
        page(tab)
            .noInitialFocus()
            .frame(minWidth: 520, minHeight: 360)
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .dock: DockStyleSettings()
            case .items: ItemsSettings()
            case .accounts: AccountsSettings()
            case .appearance: AppearanceSettings()
            }
        }
        .formStyle(.grouped)
    }
}

/// The Settings tabs. General comes first. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, dock, items, accounts, appearance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .dock: "Dock"
        case .items: "Items"
        case .accounts: "Accounts"
        case .appearance: "Appearance"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .dock: "dock.rectangle"
        case .items: "square.grid.2x2"
        case .accounts: "key.fill"
        case .appearance: "paintpalette"
        }
    }
}

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var newName = ""

    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Section {
            Toggle("Show in Dock", isOn: $settings.showInDock)
            if !settings.showInDock {
                Text(AppPresence.dockNote)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Show in menu bar", isOn: $settings.showInMenuBar)
            AppearancePicker(onChange: {})
            Toggle("Ask before quitting", isOn: $settings.confirmQuit)
        } header: {
            Text("MyDock")
        } footer: {
            if !settings.showInDock && !settings.showInMenuBar {
                Caption(AppPresence.hiddenEverywhereNote(appName: "MyDock", settingsName: "Settings"))
            }
        }
        Section("Displays") {
            ForEach(NSScreen.screens, id: \.displayID) { screen in
                let isMain = screen == NSScreen.screens.first
                Picker(screen.localizedName + (isMain ? " (main)" : ""), selection: Binding<UUID?>(
                    get: { model.layout.profile(forDisplay: screen.displayID, isMain: isMain) },
                    set: { model.layout.setProfile($0, forDisplay: screen.displayID) })) {
                    Text("No dock").tag(UUID?.none)
                    ForEach(model.layout.profiles) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            }
        }
        Section("Show and hide") {
            LabeledContent("Show or hide the dock", value: "⌃⌥D")
            Toggle("Hide automatically", isOn: Binding(get: { model.style.autoHide }, set: { model.style.autoHide = $0 }))
            Text("When hidden automatically, move the pointer to the dock's edge to show it.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("Profiles") {
            Picker("Edit profile", selection: Binding(get: { model.layout.activeProfile }, set: { model.layout.activeProfile = $0 })) {
                ForEach(model.layout.profiles) { Text($0.name).tag($0.id) }
            }
            HStack {
                TextField("New profile name", text: $newName)
                Button("Add Profile") {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    var p = DockProfile(name: name.isEmpty ? "Profile \(model.layout.profiles.count + 1)" : name, items: model.profile.items)
                    p.style = model.style
                    model.layout.profiles.append(p)
                    model.layout.activeProfile = p.id
                    newName = ""
                }
            }
            if model.layout.profiles.count > 1 {
                Button("Delete “\(model.profile.name)”", role: .destructive) {
                    model.layout.deleteProfile(model.layout.activeProfile)
                }
            }
        }
        UpdateSections()
    }
}

struct DockStyleSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section("Position") {
            Picker("Position", selection: $model.style.position) {
                ForEach(DockPosition.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if model.style.position == .floating {
                Text("Drag the dock by its background to move it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("Icon size") {
                Slider(value: $model.style.iconSize, in: 32...96, step: 4)
                    .frame(width: 220)
            }
        }
        Section("Look") {
            Picker("Material", selection: $model.style.material) {
                Text("Glass").tag(DockMaterial.glass)
                Text("Clear Glass").tag(DockMaterial.clear)
                Text("Solid").tag(DockMaterial.solid)
            }
            LabeledContent("Corner radius") {
                Slider(value: $model.style.cornerRadius, in: 0...32, step: 2).frame(width: 220)
            }
            Toggle("Tint", isOn: Binding(get: { model.style.tint != nil },
                                         set: { model.style.tint = $0 ? (Palette.accent.hex ?? "#0A84FF") : nil }))
            if model.style.tint != nil {
                ColorPicker("Tint color", selection: Binding(
                    get: { Color(hex: model.style.tint ?? "") ?? .accentColor },
                    set: { model.style.tint = $0.hex }), supportsOpacity: false)
            }
            LabeledContent("Wallpaper") {
                HStack {
                    if let path = model.style.wallpaper {
                        Text(URL(fileURLWithPath: path).lastPathComponent).foregroundStyle(.secondary).lineLimit(1)
                        Button("Remove") { model.style.wallpaper = nil }
                    }
                    Button("Choose…") { chooseWallpaper() }
                }
            }
        }
    }

    private func chooseWallpaper() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url { model.style.wallpaper = url.path }
    }
}

struct ItemsSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            List {
                ForEach(model.profile.items) { item in
                    HStack(spacing: Space.sm) {
                        ItemRowIcon(item: item)
                        Text(item.displayName)
                        Spacer()
                        Button { model.profile.remove(item.id) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .help("Remove from Dock")
                    }
                }
                .onMove { from, to in
                    var p = model.profile
                    p.items.move(fromOffsets: from, toOffset: to)
                    model.profile = p
                }
            }
            .frame(minHeight: 200)
        } header: {
            Text("Drag to reorder. You can also drag apps and folders onto the dock itself.")
        }
        Section {
            HStack {
                Button("Add App or Folder…") { addFiles() }
                Menu("Add Widget") {
                    ForEach(WidgetKind.allCases, id: \.self) { kind in
                        Button(kind.title) { model.profile.insert(.widget(kind)) }
                    }
                }
                .fixedSize()
                Button("Add Space") { model.profile.insert(.spacer(id: UUID())) }
            }
        }
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK { model.add(urls: panel.urls) }
    }
}

struct ItemRowIcon: View {
    let item: DockItem

    var body: some View {
        switch item {
        case .app(_, _, let path), .folder(_, let path): AppIcon(path: path, size: 20)
        case .appFolder(_, _, let apps): AppFolderIcon(apps: apps, size: 20)
        case .widget(_, let kind): Image(systemName: kind.symbol).frame(width: 20)
        case .spacer: Image(systemName: "space").frame(width: 20)
        }
    }
}

extension DockItem {
    var displayName: String {
        switch self {
        case .app(_, _, let path), .folder(_, let path):
            FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
        case .appFolder(_, let name, let apps): "\(name) (\(apps.count) apps)"
        case .widget(_, let kind): "\(kind.title) widget"
        case .spacer: "Space"
        }
    }
}
