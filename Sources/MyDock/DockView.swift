import AppKit
import SwiftUI
import UniformTypeIdentifiers
import MyDockKit

/// The bar: one tile per item on a glass background.
struct DockView: View {
    let model: AppModel
    let pid: UUID
    @State private var dropTarget: UUID?

    private var style: DockStyle { model[profile: pid].style }
    private var size: CGFloat { CGFloat(DockStyle.clampedIconSize(style.iconSize)) }

    var body: some View {
        let layout = style.position.isVertical
            ? AnyLayout(VStackLayout(spacing: Space.sm)) : AnyLayout(HStackLayout(spacing: Space.sm))
        layout {
            ForEach(Array(model[profile: pid].items.enumerated()), id: \.element.id) { index, item in
                DockTile(model: model, pid: pid, item: item, size: size)
                    .padding(Space.xs)
                    .background {
                        if dropTarget == item.id {
                            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.tint.opacity(0.25))
                        }
                    }
                    .onDrag { NSItemProvider(object: "mydock:\(item.id.uuidString)" as NSString) }
                    .onDrop(of: [.fileURL, .plainText], delegate: TileDrop(model: model, pid: pid, item: item, index: index, target: $dropTarget))
            }
            if model[profile: pid].items.isEmpty {
                Text("Drag apps and folders here")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Space.lg)
                    .frame(height: size)
            }
        }
        .padding(Space.sm)
        .background { DockBackground(style: style) }
        .onDrop(of: [.fileURL, .plainText], delegate: TileDrop(model: model, pid: pid, item: nil, index: model[profile: pid].items.count, target: $dropTarget))
        .contextMenu { BarMenu(model: model, pid: pid) }
        .padding(Space.sm) // room for the shadow
        .fixedSize()
    }
}

struct DockBackground: View {
    let style: DockStyle

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous)
        ZStack {
            Color.clear // an empty ZStack has no size, and nothing below would draw
            if let path = style.wallpaper, let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image).resizable().scaledToFill().clipShape(shape)
            }
            if let hex = style.tint, let color = Color(hex: hex) {
                shape.fill(color.opacity(style.material == .solid ? 1 : 0.35))
            }
        }
        .background {
            switch style.material {
            // SwiftUI materials and glassEffect blend within the window, and this window is clear,
            // so they draw nothing. Blur what is behind the window instead.
            case .glass: BehindWindowBlur(material: .hudWindow).clipShape(shape)
            case .clear: BehindWindowBlur(material: .underWindowBackground).clipShape(shape).opacity(0.7)
            case .solid: shape.fill(.background)
            }
        }
        .overlay { shape.strokeBorder(.separator, lineWidth: 1) }
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
    }
}

/// Right-click on empty space.
struct BarMenu: View {
    let model: AppModel
    let pid: UUID

    var body: some View {
        if model.layout.profiles.count > 1 {
            Menu("Profile") {
                ForEach(model.layout.profiles) { p in
                    Button(p.name) { model.switchTo(p.id) }
                }
            }
        }
        Menu("Position") {
            ForEach(DockPosition.allCases, id: \.self) { pos in
                Button(pos.title) { model[profile: pid].style.position = pos }
            }
        }
        Toggle("Hide Automatically", isOn: Binding(get: { model[profile: pid].style.autoHide }, set: { model[profile: pid].style.autoHide = $0 }))
        Divider()
        Button("Settings…") { SettingsWindow.shared.show() }
    }
}

extension DockPosition {
    var title: String {
        switch self {
        case .bottom: "Above the Dock"
        case .left: "Left Edge"
        case .right: "Right Edge"
        case .floating: "Floating"
        }
    }
}

// MARK: Drops

/// Files dropped on a tile or the bar, and tiles dragged to a new place.
struct TileDrop: DropDelegate {
    let model: AppModel
    let pid: UUID
    let item: DockItem?
    let index: Int
    @Binding var target: UUID?

    func dropEntered(info: DropInfo) { target = item?.id }
    func dropExited(info: DropInfo) { if target == item?.id { target = nil } }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: NSEvent.modifierFlags.contains(.option) ? .copy : .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        target = nil
        let copy = NSEvent.modifierFlags.contains(.option)
        for provider in info.itemProviders(for: [.plainText]) {
            _ = provider.loadObject(ofClass: NSString.self) { obj, _ in
                guard let s = obj as? String, s.hasPrefix("mydock:"), let id = UUID(uuidString: String(s.dropFirst(7))) else { return }
                Task { @MainActor in model[profile: pid].move(id, to: index) }
            }
        }
        let files = info.itemProviders(for: [.fileURL])
        guard !files.isEmpty else { return true }
        Task { @MainActor in
            var urls: [URL] = []
            for provider in files {
                if let url = await provider.fileURL() { urls.append(url) }
            }
            handle(urls, copy: copy)
        }
        return true
    }

    @MainActor
    private func handle(_ urls: [URL], copy: Bool) {
        switch item {
        case .widget(_, .shelf)?:
            model.layout.addToShelf(urls.map(\.path))
        case .folder(_, let path):
            FolderMove.move(urls, into: path, copy: copy)
        case .app(let id, _, _), .appFolder(let id, _, _):
            // Apps dropped on an app make or join an app folder; other files open with the app.
            let apps = urls.filter { $0.pathExtension == "app" }
            for url in apps {
                if let bundle = Bundle(url: url)?.bundleIdentifier {
                    model[profile: pid].group(AppRef(bundleID: bundle, path: url.path), onto: id)
                }
            }
            let docs = urls.filter { $0.pathExtension != "app" }
            if !docs.isEmpty, case .app(_, let bundle, let path)? = item {
                let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) ?? URL(fileURLWithPath: path)
                NSWorkspace.shared.open(docs, withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
            }
        default:
            model.add(urls: urls, at: index, to: pid)
        }
    }
}

extension NSItemProvider {
    func fileURL() async -> URL? {
        await withCheckedContinuation { cont in
            _ = loadObject(ofClass: URL.self) { url, _ in cont.resume(returning: url) }
        }
    }
}

enum FolderMove {
    /// Moves (or with Option, copies) files into a folder, never overwriting: a clash gets " 2".
    static func move(_ urls: [URL], into folder: String, copy: Bool) {
        let fm = FileManager.default
        for url in urls {
            var dest = URL(fileURLWithPath: folder).appending(path: url.lastPathComponent)
            var n = 2
            while fm.fileExists(atPath: dest.path) {
                let base = url.deletingPathExtension().lastPathComponent
                let ext = url.pathExtension
                dest = URL(fileURLWithPath: folder).appending(path: ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
                n += 1
            }
            if copy { try? fm.copyItem(at: url, to: dest) } else { try? fm.moveItem(at: url, to: dest) }
        }
    }
}

extension Color {
    init?(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    var hex: String? {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}

/// An NSVisualEffectView that blurs whatever is behind the panel.
struct BehindWindowBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow
        v.state = .active
        v.material = material
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}
