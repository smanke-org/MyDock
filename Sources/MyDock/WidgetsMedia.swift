import AppKit
import Photos
import SwiftUI
import MyDockKit

// MARK: Weather (Open-Meteo: free, no key, no account)

@Observable
@MainActor
final class Weather {
    static let shared = Weather()
    struct Now { var temp: Double; var code: Int; var isDay: Bool; var high: Double; var low: Double }
    struct Hour: Identifiable { var id: Date { time }; var time: Date; var temp: Double; var code: Int }
    struct Day: Identifiable { var id: Date { date }; var date: Date; var high: Double; var low: Double; var code: Int }
    var now: Now?
    var hours: [Hour] = []
    var days: [Day] = []
    var error: String?
    private var loadedAt: Date?
    private var loadedFor: WeatherPlace?

    func refresh(place: WeatherPlace?, fahrenheit: Bool, force: Bool = false) async {
        guard let place else { error = "Choose a city."; return }
        if !force, loadedFor == place, let at = loadedAt, Date().timeIntervalSince(at) < 900 { return }
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(place.latitude)),
            .init(name: "longitude", value: String(place.longitude)),
            .init(name: "current", value: "temperature_2m,weather_code,is_day"),
            .init(name: "hourly", value: "temperature_2m,weather_code"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            .init(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "5"),
        ]
        do {
            let (data, _) = try await URLSession.shared.data(from: c.url!)
            let r = try JSONDecoder().decode(Forecast.self, from: data)
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd'T'HH:mm"
            f.timeZone = TimeZone(identifier: r.timezone)
            let d = DateFormatter()
            d.dateFormat = "yyyy-MM-dd"
            d.timeZone = f.timeZone
            now = Now(temp: r.current.temperature_2m, code: r.current.weather_code, isDay: r.current.is_day == 1,
                      high: r.daily.temperature_2m_max.first ?? 0, low: r.daily.temperature_2m_min.first ?? 0)
            hours = zip(r.hourly.time, zip(r.hourly.temperature_2m, r.hourly.weather_code))
                .compactMap { t, v in f.date(from: t).map { Hour(time: $0, temp: v.0, code: v.1) } }
                .filter { $0.time > Date().addingTimeInterval(-3600) }
                .prefix(12).map { $0 }
            days = r.daily.time.indices.compactMap { i in
                d.date(from: r.daily.time[i]).map {
                    Day(date: $0, high: r.daily.temperature_2m_max[i], low: r.daily.temperature_2m_min[i], code: r.daily.weather_code[i])
                }
            }
            error = nil
            loadedAt = Date()
            loadedFor = place
        } catch {
            self.error = "Couldn't load the weather."
        }
    }

    /// City search with Open-Meteo's geocoder.
    static func search(_ name: String) async -> [WeatherPlace] {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "8")]
        guard let (data, _) = try? await URLSession.shared.data(from: c.url!),
              let r = try? JSONDecoder().decode(Places.self, from: data) else { return [] }
        return (r.results ?? []).map {
            WeatherPlace(name: [$0.name, $0.admin1, $0.country].compactMap { $0 }.joined(separator: ", "),
                         latitude: $0.latitude, longitude: $0.longitude)
        }
    }

    private struct Forecast: Decodable {
        struct Current: Decodable { var temperature_2m: Double; var weather_code: Int; var is_day: Int }
        struct Hourly: Decodable { var time: [String]; var temperature_2m: [Double]; var weather_code: [Int] }
        struct Daily: Decodable { var time: [String]; var weather_code: [Int]; var temperature_2m_max: [Double]; var temperature_2m_min: [Double] }
        var timezone: String
        var current: Current
        var hourly: Hourly
        var daily: Daily
    }

    private struct Places: Decodable {
        struct P: Decodable { var name: String; var latitude: Double; var longitude: Double; var country: String?; var admin1: String? }
        var results: [P]?
    }
}

struct WeatherFace: View {
    let model: AppModel
    let size: CGFloat
    private var w: Weather { .shared }

    var body: some View {
        VStack(spacing: 0) {
            if let now = w.now {
                Image(systemName: WeatherCode.describe(now.code, isDay: now.isDay).symbol)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: size * 0.34))
                Text("\(Int(now.temp.rounded()))°").font(.system(size: size * 0.24, weight: .semibold, design: .rounded))
            } else {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: size * 0.44))
            }
        }
        .frame(width: size, height: size)
        .task(id: model.layout.widgets.weatherPlace?.name) {
            while !Task.isCancelled {
                await w.refresh(place: model.layout.widgets.weatherPlace, fahrenheit: model.layout.widgets.useFahrenheit)
                try? await Task.sleep(for: .seconds(900))
            }
        }
    }
}

struct WeatherPanel: View {
    let model: AppModel
    @State private var query = ""
    @State private var found: [WeatherPlace] = []
    private var w: Weather { .shared }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text(model.layout.widgets.weatherPlace?.name ?? "Weather").font(.headline).lineLimit(1)
                Spacer()
                Picker("Units", selection: $model.layout.widgets.useFahrenheit) {
                    Text("°F").tag(true)
                    Text("°C").tag(false)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if let now = w.now, model.layout.widgets.weatherPlace != nil {
                let d = WeatherCode.describe(now.code, isDay: now.isDay)
                HStack(spacing: Space.md) {
                    Image(systemName: d.symbol).symbolRenderingMode(.multicolor).font(.system(size: 40))
                    VStack(alignment: .leading) {
                        Text("\(Int(now.temp.rounded()))°").font(.system(size: 32, weight: .semibold, design: .rounded))
                        Text("\(d.text) · H \(Int(now.high.rounded()))° L \(Int(now.low.rounded()))°").foregroundStyle(.secondary)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.md) {
                        ForEach(w.hours) { h in
                            VStack(spacing: Space.xs) {
                                Text(h.time, format: .dateTime.hour()).font(.caption).foregroundStyle(.secondary)
                                Image(systemName: WeatherCode.describe(h.code).symbol).symbolRenderingMode(.multicolor)
                                Text("\(Int(h.temp.rounded()))°").font(.callout)
                            }
                        }
                    }
                }
                Divider()
                ForEach(w.days) { day in
                    HStack {
                        Text(day.date, format: .dateTime.weekday(.wide)).frame(width: 96, alignment: .leading)
                        Image(systemName: WeatherCode.describe(day.code).symbol).symbolRenderingMode(.multicolor).frame(width: 24)
                        Spacer()
                        Text("\(Int(day.low.rounded()))°").foregroundStyle(.secondary)
                        Text("\(Int(day.high.rounded()))°").frame(width: 36, alignment: .trailing)
                    }
                }
            } else if let e = w.error {
                Text(e).foregroundStyle(.secondary)
            }
            Divider()
            TextField("Find a city", text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit { Task { found = await Weather.search(query) } }
            ForEach(found, id: \.name) { p in
                Button(p.name) {
                    model.layout.widgets.weatherPlace = p
                    found = []
                    query = ""
                    Task { await w.refresh(place: p, fahrenheit: model.layout.widgets.useFahrenheit, force: true) }
                }
                .buttonStyle(.link)
            }
            Text("Forecasts from Open-Meteo.").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(Space.lg)
        .frame(width: 320)
        .onAppear { NSApp.activate() }
        .onChange(of: model.layout.widgets.useFahrenheit) { _, f in
            Task { await w.refresh(place: model.layout.widgets.weatherPlace, fahrenheit: f, force: true) }
        }
    }
}

// MARK: Now playing (Music and Spotify through AppleScript)

@Observable
@MainActor
final class NowPlaying {
    static let shared = NowPlaying()
    var title = ""
    var artist = ""
    var isPlaying = false
    var player: String?
    var artwork: NSImage?
    private var lastTrack = ""
    private var timer: Timer?

    static let players = [("com.apple.Music", "Music"), ("com.spotify.client", "Spotify")]

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
            MainActor.assumeIsolated { NowPlaying.shared.refresh() }
        }
    }

    /// Asks only players that are already running; AppleScript would launch the others.
    func refresh() {
        guard !Store.isOverridden else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        for (bundle, name) in Self.players where running.contains(bundle) {
            let src = """
            tell application "\(name)"
              if player state is stopped then return ""
              return (player state as text) & "\\n" & (name of current track) & "\\n" & (artist of current track)
            end tell
            """
            var err: NSDictionary?
            guard let out = NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue, !out.isEmpty else { continue }
            let parts = out.components(separatedBy: "\n")
            guard parts.count >= 3 else { continue }
            isPlaying = parts[0] == "playing"
            title = parts[1]
            artist = parts[2]
            player = name
            if lastTrack != title + artist {
                lastTrack = title + artist
                loadArtwork(name)
            }
            return
        }
        player = nil
        title = ""
        artist = ""
        isPlaying = false
        artwork = nil
    }

    private func loadArtwork(_ name: String) {
        artwork = nil
        if name == "Music" {
            let src = "tell application \"Music\" to get raw data of artwork 1 of current track"
            var err: NSDictionary?
            if let data = NSAppleScript(source: src)?.executeAndReturnError(&err).data { artwork = NSImage(data: data) }
        } else {
            var err: NSDictionary?
            guard let s = NSAppleScript(source: "tell application \"Spotify\" to get artwork url of current track")?
                .executeAndReturnError(&err).stringValue, let url = URL(string: s) else { return }
            Task {
                if let (data, _) = try? await URLSession.shared.data(from: url) { artwork = NSImage(data: data) }
            }
        }
    }

    func send(_ command: String) {
        guard let player else { return }
        var err: NSDictionary?
        NSAppleScript(source: "tell application \"\(player)\" to \(command)")?.executeAndReturnError(&err)
        refresh()
    }
}

struct NowPlayingFace: View {
    let size: CGFloat
    private var np: NowPlaying { .shared }

    var body: some View {
        Group {
            if let art = np.artwork {
                Image(nsImage: art).resizable().scaledToFill()
            } else {
                Image(systemName: np.isPlaying ? "waveform" : "music.note")
                    .font(.system(size: size * 0.36))
                    .foregroundStyle(Palette.onAccent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.pink.gradient)
            }
        }
        .frame(width: size * 0.84, height: size * 0.84)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.16, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if np.player != nil {
                Image(systemName: np.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: size * 0.26))
                    .foregroundStyle(.white, .black.opacity(0.6))
            }
        }
        .frame(width: size, height: size)
        .onAppear { np.start() }
    }
}

struct NowPlayingPanel: View {
    private var np: NowPlaying { .shared }

    var body: some View {
        VStack(spacing: Space.md) {
            if np.player == nil {
                Text("Nothing playing").font(.headline)
                Text("Play something in Music or Spotify.").foregroundStyle(.secondary)
                Button("Open Music") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Music.app")) }
            } else {
                if let art = np.artwork {
                    Image(nsImage: art).resizable().scaledToFit().frame(width: 200, height: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                VStack(spacing: Space.xs) {
                    Text(np.title).font(.headline).lineLimit(1)
                    Text(np.artist).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: Space.xl) {
                    Button { np.send("previous track") } label: { Image(systemName: "backward.fill") }
                    Button { np.send("playpause") } label: { Image(systemName: np.isPlaying ? "pause.fill" : "play.fill").font(.title) }
                    Button { np.send("next track") } label: { Image(systemName: "forward.fill") }
                }
                .buttonStyle(.borderless)
                .font(.title2)
                Text("in \(np.player ?? "")").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(Space.lg)
        .frame(width: 260)
        .onAppear { np.start() }
    }
}

// MARK: Photos

@Observable
@MainActor
final class RecentPhotos {
    static let shared = RecentPhotos()
    var images: [NSImage] = []
    var denied = false

    func load() async {
        guard !Store.isOverridden else { return }
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
        guard status == .authorized || status == .limited else { denied = true; return }
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.fetchLimit = 12
        let assets = PHAsset.fetchAssets(with: .image, options: opts)
        var list: [PHAsset] = []
        assets.enumerateObjects { a, _, _ in list.append(a) }
        let manager = PHImageManager.default()
        let req = PHImageRequestOptions()
        req.isSynchronous = false
        req.deliveryMode = .highQualityFormat
        req.isNetworkAccessAllowed = true
        var out: [NSImage] = []
        for a in list {
            let img: NSImage? = await withCheckedContinuation { cont in
                var done = false
                manager.requestImage(for: a, targetSize: CGSize(width: 240, height: 240), contentMode: .aspectFill, options: req) { image, _ in
                    guard !done else { return }
                    done = true
                    cont.resume(returning: image)
                }
            }
            if let img { out.append(img) }
        }
        images = out
    }
}

struct PhotosPanel: View {
    private var photos: RecentPhotos { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Recent Photos").font(.headline)
            if photos.denied {
                PermissionNote(what: "your photo library", pane: "Privacy_Photos")
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(96), spacing: Space.xs), count: 3), spacing: Space.xs) {
                    ForEach(Array(photos.images.enumerated()), id: \.offset) { _, img in
                        Image(nsImage: img).resizable().scaledToFill().frame(width: 96, height: 96).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            Button("Open Photos") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Photos.app")) }
        }
        .padding(Space.lg)
        .task { await photos.load() }
    }
}
