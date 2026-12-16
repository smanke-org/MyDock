import CoreGraphics
import Foundation

/// Where a dock bar sits on its display.
public enum DockPosition: String, Codable, CaseIterable, Sendable {
    case bottom, left, right, floating

    public var isVertical: Bool { self == .left || self == .right }
}

/// The glass the bar is drawn with.
public enum DockMaterial: String, Codable, CaseIterable, Sendable {
    case glass, clear, solid
}

public struct DockStyle: Codable, Equatable, Sendable {
    public var position: DockPosition = .bottom
    /// Icon size in points, 32...96.
    public var iconSize: Double = 48
    public var material: DockMaterial = .glass
    /// Tint as a hex string ("#RRGGBB"), or nil for none.
    public var tint: String?
    public var cornerRadius: Double = 22
    /// A picture behind the items, as a file path.
    public var wallpaper: String?
    public var autoHide = false
    /// Floating mode: bar origin as a fraction of the display (0...1), so it survives resolution changes.
    public var floatingX: Double = 0.5
    public var floatingY: Double = 0.2

    public init() {}

    public static func clampedIconSize(_ size: Double) -> Double { min(96, max(32, size)) }
}

public enum WidgetKind: String, Codable, CaseIterable, Sendable {
    case clock, date, bookmarks, shelf, downloads, search, switcher
    case worldClock, calendar, reminders, weather, nowPlaying, systemStats, gpu, timeMachine, toggles, audio
    case pomodoro, water, progress, notes, emoji, colorPicker, converter, voiceMemo, photos, mail
    case clipboard, screenshots, batteries, mileage, toolhud
    case github, linear, supabase, plausible, shopify, resend, dub, polar, dodo, datafast, dropbox, revenue

    /// The online service a widget shows, if any.
    public var service: ServiceKind? { ServiceKind(rawValue: rawValue) }

    /// Widgets that open a panel when clicked.
    public var opensPanel: Bool { ![.clock, .date].contains(self) }
}

public struct Bookmark: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var title: String
    public var url: String

    public init(title: String, url: String) { self.title = title; self.url = url }

    /// Accepts "example.com" and fills in https://. Returns nil for text that is not a web address.
    public static func normalized(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" ") else { return nil }
        if !t.contains("://") { t = "https://" + t }
        guard let u = URL(string: t), let host = u.host, host.contains(".") || host == "localhost",
              ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return nil }
        return t
    }

    /// A title for a URL with none: its host without "www.".
    public static func defaultTitle(for url: String) -> String {
        let host = URL(string: url)?.host ?? url
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// One thing on the dock.
public enum DockItem: Codable, Equatable, Identifiable, Sendable {
    case app(id: UUID, bundleID: String, path: String)
    case folder(id: UUID, path: String)
    case appFolder(id: UUID, name: String, apps: [AppRef])
    case widget(id: UUID, kind: WidgetKind)
    case spacer(id: UUID)

    public var id: UUID {
        switch self {
        case .app(let id, _, _), .folder(let id, _), .appFolder(let id, _, _),
             .widget(let id, _), .spacer(let id): id
        }
    }

    public static func app(bundleID: String, path: String) -> DockItem { .app(id: UUID(), bundleID: bundleID, path: path) }
    public static func folder(path: String) -> DockItem { .folder(id: UUID(), path: path) }
    public static func widget(_ kind: WidgetKind) -> DockItem { .widget(id: UUID(), kind: kind) }
}

public struct AppRef: Codable, Equatable, Sendable {
    public var bundleID: String
    public var path: String
    public init(bundleID: String, path: String) { self.bundleID = bundleID; self.path = path }
}

public struct DockProfile: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var items: [DockItem]
    public var style = DockStyle()

    public init(name: String, items: [DockItem] = []) { self.name = name; self.items = items }

    // MARK: Editing rules

    /// Adds an item at `index` (clamped). An app already on the dock is moved instead of doubled.
    public mutating func insert(_ item: DockItem, at index: Int? = nil) {
        if case .app(_, let bundle, _) = item, let old = items.firstIndex(where: { $0.bundleID == bundle }) {
            let existing = items.remove(at: old)
            items.insert(existing, at: Self.clamp(index ?? items.count, items.count))
            return
        }
        items.insert(item, at: Self.clamp(index ?? items.count, items.count))
    }

    public mutating func remove(_ id: UUID) { items.removeAll { $0.id == id } }

    /// Moves an item so it ends up at `index` in the final list.
    public mutating func move(_ id: UUID, to index: Int) {
        guard let from = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: from)
        items.insert(item, at: Self.clamp(index, items.count))
    }

    /// Drops app `dropped` onto `target`. Two apps become an app folder in the target's place;
    /// an app dropped on an app folder joins it. Returns false when nothing changed.
    @discardableResult
    public mutating func group(_ dropped: AppRef, onto target: UUID, folderName: String = "Apps") -> Bool {
        guard let at = items.firstIndex(where: { $0.id == target }) else { return false }
        switch items[at] {
        case .app(let id, let bundle, let path):
            guard bundle != dropped.bundleID else { return false }
            items[at] = .appFolder(id: id, name: folderName, apps: [AppRef(bundleID: bundle, path: path), dropped])
        case .appFolder(let id, let name, var apps):
            guard !apps.contains(where: { $0.bundleID == dropped.bundleID }) else { return false }
            apps.append(dropped)
            items[at] = .appFolder(id: id, name: name, apps: apps)
        default:
            return false
        }
        // The dropped app leaves its own spot on the dock.
        items.removeAll { $0.bundleID == dropped.bundleID && $0.id != target }
        return true
    }

    public mutating func rename(_ id: UUID, to name: String) {
        guard let at = items.firstIndex(where: { $0.id == id }), case .appFolder(_, _, let apps) = items[at] else { return }
        let clean = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        items[at] = .appFolder(id: id, name: clean.isEmpty ? "Apps" : clean, apps: apps)
    }

    private static func clamp(_ i: Int, _ count: Int) -> Int { min(max(0, i), count) }
}

extension DockItem {
    public var bundleID: String? { if case .app(_, let b, _) = self { b } else { nil } }
}

/// Everything MyDock saves: the profiles and which one each display uses.
public struct DockLayout: Codable, Equatable, Sendable {
    public var profiles: [DockProfile]
    /// The profile Settings edits, and the one the main display shows by default.
    public var activeProfile: UUID
    public var version = 1
    /// Display UUID -> profile shown on it. A display with no entry shows nothing,
    /// except the main display, which falls back to the active profile.
    public var displays: [String: UUID] = [:]
    /// Displays the person turned off on purpose (so the main-display fallback does not apply).
    public var hiddenDisplays: Set<String> = []
    public var bookmarks: [Bookmark] = []
    /// Files held on the File Shelf, by path.
    public var shelf: [String] = []
    public var widgets = WidgetData()
    /// Online services: settings only. Keys are in the Keychain.
    public var services: [ServiceKind: ServiceConfig] = [:]

    public init(profiles: [DockProfile]) {
        self.profiles = profiles
        activeProfile = profiles[0].id
    }

    private enum CodingKeys: String, CodingKey { case profiles, activeProfile, version, displays, hiddenDisplays, bookmarks, shelf, widgets, services }

    // Older files lack the newer keys.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profiles = try c.decode([DockProfile].self, forKey: .profiles)
        activeProfile = try c.decode(UUID.self, forKey: .activeProfile)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        displays = try c.decodeIfPresent([String: UUID].self, forKey: .displays) ?? [:]
        hiddenDisplays = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenDisplays) ?? []
        bookmarks = try c.decodeIfPresent([Bookmark].self, forKey: .bookmarks) ?? []
        shelf = try c.decodeIfPresent([String].self, forKey: .shelf) ?? []
        widgets = try c.decodeIfPresent(WidgetData.self, forKey: .widgets) ?? WidgetData()
        services = try c.decodeIfPresent([ServiceKind: ServiceConfig].self, forKey: .services) ?? [:]
    }

    /// Which profile a display shows, or nil for no bar.
    public func profile(forDisplay id: String, isMain: Bool) -> UUID? {
        if hiddenDisplays.contains(id) { return nil }
        if let p = displays[id], profiles.contains(where: { $0.id == p }) { return p }
        return isMain ? activeProfile : nil
    }

    public mutating func setProfile(_ profile: UUID?, forDisplay id: String) {
        if let profile {
            displays[id] = profile
            hiddenDisplays.remove(id)
        } else {
            displays[id] = nil
            hiddenDisplays.insert(id)
        }
    }

    /// Adds files to the shelf once each, newest last.
    public mutating func addToShelf(_ paths: [String]) {
        for p in paths where !shelf.contains(p) { shelf.append(p) }
    }

    /// Removes a profile and every display assignment to it. The last profile stays.
    public mutating func deleteProfile(_ id: UUID) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == id }
        displays = displays.filter { $0.value != id }
        if activeProfile == id { activeProfile = profiles[0].id }
    }

    public var active: DockProfile {
        get { profiles.first { $0.id == activeProfile } ?? profiles[0] }
        set {
            if let i = profiles.firstIndex(where: { $0.id == newValue.id }) { profiles[i] = newValue }
        }
    }

    public static func starter(home: String = NSHomeDirectory()) -> DockLayout {
        DockLayout(profiles: [DockProfile(name: "Main", items: [
            .app(bundleID: "com.apple.finder", path: "/System/Library/CoreServices/Finder.app"),
            .app(bundleID: "com.apple.Safari", path: "/Applications/Safari.app"),
            .folder(path: home + "/Documents"),
            .folder(path: home + "/Downloads"),
            .widget(.search),
            .widget(.shelf),
            .widget(.clock),
            .widget(.date),
            .widget(.weather),
            .widget(.calendar),
            .widget(.nowPlaying),
            .widget(.systemStats),
        ])])
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }

    public static func decode(_ data: Data) throws -> DockLayout { try JSONDecoder().decode(DockLayout.self, from: data) }
}

/// Where a bar goes on a display, in screen coordinates (origin bottom left).
public enum DockGeometry {
    /// - Parameters:
    ///   - screen: the whole display frame.
    ///   - visible: the frame without the menu bar and the macOS Dock.
    ///   - size: the bar's size.
    public static func frame(for style: DockStyle, size: CGSize, screen: CGRect, visible: CGRect, gap: CGFloat = 8) -> CGRect {
        var origin: CGPoint
        switch style.position {
        case .bottom:
            origin = CGPoint(x: visible.midX - size.width / 2, y: visible.minY + gap)
        case .left:
            origin = CGPoint(x: visible.minX + gap, y: visible.midY - size.height / 2)
        case .right:
            origin = CGPoint(x: visible.maxX - gap - size.width, y: visible.midY - size.height / 2)
        case .floating:
            origin = CGPoint(x: screen.minX + style.floatingX * screen.width - size.width / 2,
                             y: screen.minY + style.floatingY * screen.height - size.height / 2)
        }
        // Keep the whole bar on the visible part of the display.
        origin.x = min(max(origin.x, visible.minX), max(visible.minX, visible.maxX - size.width))
        origin.y = min(max(origin.y, visible.minY), max(visible.minY, visible.maxY - size.height))
        return CGRect(origin: origin, size: size)
    }

    /// The fraction floatingX/Y for a bar whose center is at `center`.
    public static func floatingFraction(center: CGPoint, screen: CGRect) -> (x: Double, y: Double) {
        (min(1, max(0, (center.x - screen.minX) / screen.width)),
         min(1, max(0, (center.y - screen.minY) / screen.height)))
    }
}
