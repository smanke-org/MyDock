import AppKit
import AVFoundation
import SwiftUI
import MyDockKit

private func copyToClipboard(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
}

// MARK: Emoji

struct EmojiPanel: View {
    let model: AppModel
    @State private var search = ""
    @State private var copied: String?

    /// Every single-scalar emoji with its Unicode name, built once.
    static let all: [(String, String)] = {
        var out: [(String, String)] = []
        let ranges: [ClosedRange<UInt32>] = [0x1F300...0x1FAFF, 0x2600...0x27BF]
        for r in ranges {
            for v in r {
                guard let s = Unicode.Scalar(v), s.properties.isEmojiPresentation, let name = s.properties.name else { continue }
                out.append((String(s), name.lowercased()))
            }
        }
        return out
    }()

    private var shown: [String] {
        let q = search.lowercased().trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? Self.all.map(\.0) : Self.all.filter { $0.1.contains(q) }.map(\.0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            TextField("Search emoji", text: $search).textFieldStyle(.roundedBorder)
            if search.isEmpty, !model.layout.widgets.recentEmoji.isEmpty {
                Text("Recent").font(.caption.bold()).foregroundStyle(.secondary)
                grid(model.layout.widgets.recentEmoji)
                Divider()
            }
            ScrollView { grid(shown) }.frame(height: 220)
            Text(copied.map { "Copied \($0)" } ?? "Click to copy.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(Space.lg)
        .frame(width: 320)
        .onAppear { NSApp.activate() }
    }

    private func grid(_ list: [String]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: Space.xs), count: 8), spacing: Space.xs) {
            ForEach(list, id: \.self) { e in
                Button {
                    copyToClipboard(e)
                    copied = e
                    WidgetData.remember(e, in: &model.layout.widgets.recentEmoji, limit: 16)
                } label: { Text(e).font(.system(size: 22)) }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: Color picker

struct ColorPickerPanel: View {
    let model: AppModel
    @State private var copied: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Color Picker").font(.headline)
            Button {
                NSColorSampler().show { color in
                    guard let c = color?.usingColorSpace(.sRGB) else { return }
                    let hex = String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
                    Task { @MainActor in
                        WidgetData.remember(hex, in: &model.layout.widgets.colors, limit: 12)
                        copyToClipboard(hex)
                        copied = hex
                    }
                }
            } label: { Label("Pick a Color from the Screen", systemImage: "eyedropper") }
            .buttonStyle(.borderedProminent)
            if let first = model.layout.widgets.colors.first, let color = Color(hex: first) {
                HStack(spacing: Space.md) {
                    RoundedRectangle(cornerRadius: 8).fill(color).frame(width: 48, height: 48)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
                    VStack(alignment: .leading, spacing: Space.xs) {
                        formatRow(first)
                        formatRow(Self.rgb(first))
                        formatRow(Self.hsl(first))
                    }
                }
            }
            if model.layout.widgets.colors.count > 1 {
                Text("History").font(.caption.bold()).foregroundStyle(.secondary)
                HStack(spacing: Space.xs) {
                    ForEach(model.layout.widgets.colors.dropFirst(), id: \.self) { hex in
                        Button {
                            WidgetData.remember(hex, in: &model.layout.widgets.colors)
                            copyToClipboard(hex)
                            copied = hex
                        } label: {
                            RoundedRectangle(cornerRadius: 4).fill(Color(hex: hex) ?? .clear).frame(width: 20, height: 20)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.separator))
                        }
                        .buttonStyle(.plain)
                        .help(hex)
                    }
                }
            }
            if let copied { Text("Copied \(copied)").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(Space.lg)
        .frame(width: 300)
    }

    private func formatRow(_ s: String) -> some View {
        Button { copyToClipboard(s); copied = s } label: { Text(s).font(.body.monospaced()) }
            .buttonStyle(.plain)
            .help("Click to copy")
    }

    static func components(_ hex: String) -> (Int, Int, Int)? {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard let v = UInt32(s, radix: 16) else { return nil }
        return (Int(v >> 16 & 0xFF), Int(v >> 8 & 0xFF), Int(v & 0xFF))
    }

    static func rgb(_ hex: String) -> String {
        guard let (r, g, b) = components(hex) else { return "" }
        return "rgb(\(r), \(g), \(b))"
    }

    static func hsl(_ hex: String) -> String {
        guard let (r, g, b) = components(hex) else { return "" }
        let c = NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        return "hsb(\(Int(c.hueComponent * 360)), \(Int(c.saturationComponent * 100))%, \(Int(c.brightnessComponent * 100))%)"
    }
}

// MARK: Converter

@Observable
@MainActor
final class Rates {
    static let shared = Rates()
    var rates: [String: Double] = [:]
    var updated: Date?
    var error: String?

    /// Free daily rates from open.er-api.com, cached on disk for a day.
    func load() async {
        let cache = URL.applicationSupportDirectory.appending(path: "MyDock/rates.json")
        if let data = try? Data(contentsOf: cache), let r = try? JSONDecoder().decode(Response.self, from: data),
           let at = try? cache.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           Date().timeIntervalSince(at) < 86_400 {
            rates = r.rates
            updated = at
            return
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: URL(string: "https://open.er-api.com/v6/latest/USD")!)
            let r = try JSONDecoder().decode(Response.self, from: data)
            rates = r.rates
            updated = Date()
            try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cache)
        } catch {
            self.error = "Couldn't load exchange rates."
        }
    }

    private struct Response: Decodable { var rates: [String: Double] }
}

struct ConverterPanel: View {
    let model: AppModel
    enum Kind: String, CaseIterable { case currency = "Currency", length = "Length", weight = "Weight",
                                      temperature = "Temperature", volume = "Volume", speed = "Speed", data = "Data" }
    @State private var kind: Kind = .currency
    @State private var amount = 1.0
    @State private var from = 0
    @State private var to = 1

    private var units: [(String, Dimension)] {
        switch kind {
        case .currency: []
        case .length: [("m", UnitLength.meters), ("km", UnitLength.kilometers), ("cm", UnitLength.centimeters),
                        ("mi", UnitLength.miles), ("ft", UnitLength.feet), ("in", UnitLength.inches), ("yd", UnitLength.yards)]
        case .weight: [("kg", UnitMass.kilograms), ("g", UnitMass.grams), ("lb", UnitMass.pounds), ("oz", UnitMass.ounces), ("st", UnitMass.stones)]
        case .temperature: [("°C", UnitTemperature.celsius), ("°F", UnitTemperature.fahrenheit), ("K", UnitTemperature.kelvin)]
        case .volume: [("L", UnitVolume.liters), ("mL", UnitVolume.milliliters), ("gal", UnitVolume.gallons),
                       ("qt", UnitVolume.quarts), ("cup", UnitVolume.cups), ("fl oz", UnitVolume.fluidOunces)]
        case .speed: [("km/h", UnitSpeed.kilometersPerHour), ("mph", UnitSpeed.milesPerHour), ("m/s", UnitSpeed.metersPerSecond), ("kn", UnitSpeed.knots)]
        case .data: [("MB", UnitInformationStorage.megabytes), ("GB", UnitInformationStorage.gigabytes),
                     ("TB", UnitInformationStorage.terabytes), ("MiB", UnitInformationStorage.mebibytes), ("GiB", UnitInformationStorage.gibibytes)]
        }
    }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: Space.md) {
            Picker("Convert", selection: $kind) {
                ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .onChange(of: kind) { from = 0; to = 1 }
            TextField("Amount", value: $amount, format: .number).textFieldStyle(.roundedBorder)
            if kind == .currency {
                let codes = Rates.shared.rates.keys.sorted()
                HStack {
                    Picker("From", selection: $model.layout.widgets.currencyFrom) { ForEach(codes, id: \.self) { Text($0) } }
                    Button { swap(&model.layout.widgets.currencyFrom, &model.layout.widgets.currencyTo) } label: {
                        Image(systemName: "arrow.left.arrow.right")
                    }
                    .buttonStyle(.borderless)
                    Picker("To", selection: $model.layout.widgets.currencyTo) { ForEach(codes, id: \.self) { Text($0) } }
                }
                .labelsHidden()
                if let r = CurrencyMath.convert(amount, from: model.layout.widgets.currencyFrom, to: model.layout.widgets.currencyTo,
                                                rates: Rates.shared.rates) {
                    result(r.formatted(.number.precision(.fractionLength(2))) + " " + model.layout.widgets.currencyTo)
                }
                Text(Rates.shared.error ?? Rates.shared.updated.map { "Rates from \($0.formatted(date: .abbreviated, time: .shortened)), open.er-api.com" } ?? "Loading rates…")
                    .font(.caption2).foregroundStyle(.tertiary)
            } else {
                HStack {
                    Picker("From", selection: $from) { ForEach(units.indices, id: \.self) { Text(units[$0].0).tag($0) } }
                    Button { swap(&from, &to) } label: { Image(systemName: "arrow.left.arrow.right") }.buttonStyle(.borderless)
                    Picker("To", selection: $to) { ForEach(units.indices, id: \.self) { Text(units[$0].0).tag($0) } }
                }
                .labelsHidden()
                if from < units.count, to < units.count {
                    let v = Measurement(value: amount, unit: units[from].1).converted(to: units[to].1).value
                    result(v.formatted(.number.precision(.significantDigits(1...8))) + " " + units[to].0)
                }
            }
        }
        .padding(Space.lg)
        .frame(width: 300)
        .task { await Rates.shared.load() }
        .onAppear { NSApp.activate() }
    }

    private func result(_ s: String) -> some View {
        Button { copyToClipboard(s) } label: {
            Text(s).font(.title2.weight(.semibold)).monospacedDigit()
        }
        .buttonStyle(.plain)
        .help("Click to copy")
    }
}

// MARK: Voice memos

@Observable
@MainActor
final class VoiceMemos {
    static let shared = VoiceMemos()
    var recording = false
    var started: Date?
    var files: [URL] = []
    var playing: URL?
    var denied = false
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?

    static var folder: URL {
        let u = URL.applicationSupportDirectory.appending(path: "MyDock/Voice Memos", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    func reload() {
        files = ((try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "m4a" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func toggleRecording() async {
        if recording {
            recorder?.stop()
            recorder = nil
            recording = false
            started = nil
            reload()
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .audio) else { denied = true; return }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let url = Self.folder.appending(path: "Memo \(f.string(from: Date())).m4a")
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1]
        recorder = try? AVAudioRecorder(url: url, settings: settings)
        if recorder?.record() == true {
            recording = true
            started = Date()
        }
    }

    func play(_ url: URL) {
        if playing == url { player?.stop(); playing = nil; return }
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
        playing = url
    }
}

struct VoiceMemoPanel: View {
    private var vm: VoiceMemos { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Voice Memos").font(.headline)
            if vm.denied {
                PermissionNote(what: "the microphone", pane: "Privacy_Microphone")
            }
            HStack {
                Button { Task { await vm.toggleRecording() } } label: {
                    Label(vm.recording ? "Stop" : "Record", systemImage: vm.recording ? "stop.circle.fill" : "record.circle")
                }
                .buttonStyle(.borderedProminent)
                .tint(vm.recording ? .red : nil)
                if let s = vm.started {
                    Text(timerInterval: s...Date.distantFuture, countsDown: false).monospacedDigit().foregroundStyle(.red)
                }
            }
            ForEach(vm.files.prefix(8), id: \.self) { url in
                HStack {
                    Button { vm.play(url) } label: { Image(systemName: vm.playing == url ? "stop.fill" : "play.fill") }
                        .buttonStyle(.borderless)
                    Text(url.deletingPathExtension().lastPathComponent).lineLimit(1)
                    Spacer()
                }
                .onDrag { NSItemProvider(object: url as NSURL) }
                .contextMenu {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    Button("Move to Trash") {
                        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
                        vm.reload()
                    }
                }
            }
        }
        .padding(Space.lg)
        .frame(width: 300)
        .onAppear { vm.reload() }
    }
}
