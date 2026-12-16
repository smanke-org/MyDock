import Foundation

/// What the widgets keep between launches. Every field has a default so older files load.
public struct WidgetData: Codable, Equatable, Sendable {
    public var notes = ""
    public var todos: [Todo] = []
    public var water = WaterLog()
    public var goals: [ProgressGoal] = []
    public var pomodoro = PomodoroSettings()
    /// World clocks as time zone identifiers.
    public var clocks: [String] = ["America/Los_Angeles", "Europe/London", "Asia/Tokyo"]
    public var weatherPlace: WeatherPlace?
    public var useFahrenheit = Locale.current.measurementSystem == .us
    public var colors: [String] = []
    public var recentEmoji: [String] = []
    public var currencyFrom = "USD"
    public var currencyTo = "EUR"

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WidgetData()
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? d.notes
        todos = try c.decodeIfPresent([Todo].self, forKey: .todos) ?? d.todos
        water = try c.decodeIfPresent(WaterLog.self, forKey: .water) ?? d.water
        goals = try c.decodeIfPresent([ProgressGoal].self, forKey: .goals) ?? d.goals
        pomodoro = try c.decodeIfPresent(PomodoroSettings.self, forKey: .pomodoro) ?? d.pomodoro
        clocks = try c.decodeIfPresent([String].self, forKey: .clocks) ?? d.clocks
        weatherPlace = try c.decodeIfPresent(WeatherPlace.self, forKey: .weatherPlace)
        useFahrenheit = try c.decodeIfPresent(Bool.self, forKey: .useFahrenheit) ?? d.useFahrenheit
        colors = try c.decodeIfPresent([String].self, forKey: .colors) ?? d.colors
        recentEmoji = try c.decodeIfPresent([String].self, forKey: .recentEmoji) ?? d.recentEmoji
        currencyFrom = try c.decodeIfPresent(String.self, forKey: .currencyFrom) ?? d.currencyFrom
        currencyTo = try c.decodeIfPresent(String.self, forKey: .currencyTo) ?? d.currencyTo
    }

    /// Keeps the newest first, each once, at most `limit`.
    public static func remember(_ value: String, in list: inout [String], limit: Int = 12) {
        list.removeAll { $0 == value }
        list.insert(value, at: 0)
        if list.count > limit { list.removeLast(list.count - limit) }
    }
}

public struct Todo: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var title: String
    public var done = false
    public init(title: String) { self.title = title }
}

/// Glasses of water today. A new day starts at zero.
public struct WaterLog: Codable, Equatable, Sendable {
    public var goal = 8
    public var count = 0
    /// The day `count` belongs to, as yyyy-MM-dd.
    public var day = ""
    public var remindEveryMinutes = 60

    public init() {}

    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public func today(_ now: Date = Date()) -> Int { day == Self.dayKey(now) ? count : 0 }

    public mutating func add(_ n: Int = 1, now: Date = Date()) {
        let key = Self.dayKey(now)
        if day != key { day = key; count = 0 }
        count = max(0, count + n)
    }
}

public struct ProgressGoal: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var title: String
    public var current: Double
    public var target: Double
    public init(title: String, current: Double = 0, target: Double) { self.title = title; self.current = current; self.target = target }
    public var fraction: Double { target <= 0 ? 0 : min(1, max(0, current / target)) }
}

/// How far through the day, week, month and year a moment is.
public enum TimeProgress: String, CaseIterable, Sendable {
    case day, week, month, year

    public func fraction(at date: Date, calendar: Calendar = .current) -> Double {
        let unit: Calendar.Component = switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
        guard let interval = calendar.dateInterval(of: unit, for: date) else { return 0 }
        return date.timeIntervalSince(interval.start) / interval.duration
    }
}

public struct PomodoroSettings: Codable, Equatable, Sendable {
    public var workMinutes = 25
    public var breakMinutes = 5
    public var longBreakMinutes = 15
    public var roundsBeforeLongBreak = 4
    public init() {}
}

/// A running Pomodoro: which phase, and when it ends.
public struct PomodoroState: Equatable, Sendable {
    public enum Phase: String, Sendable { case work, shortBreak, longBreak }
    public var phase: Phase = .work
    public var round = 1
    public var endsAt: Date?
    /// Seconds left when paused.
    public var pausedRemaining: TimeInterval?

    public init() {}

    public func length(_ s: PomodoroSettings) -> TimeInterval {
        let m = switch phase {
        case .work: s.workMinutes
        case .shortBreak: s.breakMinutes
        case .longBreak: s.longBreakMinutes
        }
        return TimeInterval(m * 60)
    }

    public func remaining(at now: Date, _ s: PomodoroSettings) -> TimeInterval {
        if let p = pausedRemaining { return p }
        guard let endsAt else { return length(s) }
        return max(0, endsAt.timeIntervalSince(now))
    }

    public var isRunning: Bool { endsAt != nil && pausedRemaining == nil }

    public mutating func start(now: Date, _ s: PomodoroSettings) {
        endsAt = now.addingTimeInterval(pausedRemaining ?? length(s))
        pausedRemaining = nil
    }

    public mutating func pause(now: Date, _ s: PomodoroSettings) {
        guard isRunning else { return }
        pausedRemaining = remaining(at: now, s)
    }

    /// Moves to the next phase: work → break (long every N rounds) → work.
    public mutating func advance(_ s: PomodoroSettings) {
        switch phase {
        case .work:
            phase = round % max(1, s.roundsBeforeLongBreak) == 0 ? .longBreak : .shortBreak
        case .shortBreak, .longBreak:
            phase = .work
            round += 1
        }
        endsAt = nil
        pausedRemaining = nil
    }

    public mutating func reset() { self = PomodoroState() }
}

public struct WeatherPlace: Codable, Equatable, Sendable {
    public var name: String
    public var latitude: Double
    public var longitude: Double
    public init(name: String, latitude: Double, longitude: Double) { self.name = name; self.latitude = latitude; self.longitude = longitude }
}

/// WMO weather codes (Open-Meteo) to words and SF Symbols.
public enum WeatherCode {
    public static func describe(_ code: Int, isDay: Bool = true) -> (text: String, symbol: String) {
        switch code {
        case 0: ("Clear", isDay ? "sun.max.fill" : "moon.stars.fill")
        case 1, 2: ("Partly cloudy", isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: ("Cloudy", "cloud.fill")
        case 45, 48: ("Fog", "cloud.fog.fill")
        case 51, 53, 55, 56, 57: ("Drizzle", "cloud.drizzle.fill")
        case 61, 63, 65, 66, 67, 80, 81, 82: ("Rain", "cloud.rain.fill")
        case 71, 73, 75, 77, 85, 86: ("Snow", "cloud.snow.fill")
        case 95, 96, 99: ("Thunderstorm", "cloud.bolt.rain.fill")
        default: ("Unknown", "questionmark.circle")
        }
    }
}

/// Currency conversion from a table of rates against one base.
public enum CurrencyMath {
    /// `rates` are units per 1 base unit (the base itself is 1).
    public static func convert(_ amount: Double, from: String, to: String, rates: [String: Double]) -> Double? {
        guard let f = rates[from], let t = rates[to], f > 0 else { return nil }
        return amount / f * t
    }
}
