import AppKit
import SwiftUI
import UserNotifications
import MyDockKit

/// Posts a local notification (Pomodoro phase ends, water reminders).
enum Notifier {
    static func post(_ title: String, _ body: String) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
            guard ok else { return }
            let center = UNUserNotificationCenter.current()
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }
}

// MARK: World clocks

struct WorldClockPanel: View {
    let model: AppModel
    @State private var adding = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("World Clocks").font(.headline)
            TimelineView(.everyMinute) { ctx in
                VStack(spacing: Space.sm) {
                    ForEach(model.layout.widgets.clocks, id: \.self) { id in
                        if let tz = TimeZone(identifier: id) {
                            HStack {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(Self.city(id)).font(.body)
                                    Text(Self.hoursApart(tz, at: ctx.date)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(ctx.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: tz)))
                                    .font(.title3.monospacedDigit())
                            }
                            .contextMenu {
                                Button("Remove") { model.layout.widgets.clocks.removeAll { $0 == id } }
                            }
                        }
                    }
                }
            }
            Picker("Add a city", selection: $adding) {
                Text("Add a city…").tag("")
                ForEach(TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") && !model.layout.widgets.clocks.contains($0) }, id: \.self) {
                    Text(Self.city($0) + " — " + ($0.split(separator: "/").first.map(String.init) ?? "")).tag($0)
                }
            }
            .labelsHidden()
            .onChange(of: adding) { _, id in
                guard !id.isEmpty else { return }
                model.layout.widgets.clocks.append(id)
                adding = ""
            }
        }
        .padding(Space.lg)
        .frame(width: 300)
    }

    static func city(_ id: String) -> String {
        (id.split(separator: "/").last.map(String.init) ?? id).replacingOccurrences(of: "_", with: " ")
    }

    static func hoursApart(_ tz: TimeZone, at date: Date) -> String {
        let diff = (tz.secondsFromGMT(for: date) - TimeZone.current.secondsFromGMT(for: date)) / 3600
        return diff == 0 ? "Same time" : diff > 0 ? "\(diff) hours ahead" : "\(-diff) hours behind"
    }
}

// MARK: Pomodoro

@Observable
@MainActor
final class Pomodoro {
    static let shared = Pomodoro()
    var state = PomodoroState()
    var now = Date()
    private var timer: Timer?

    func tickIfNeeded() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { Pomodoro.shared.tick() }
        }
    }

    private func tick() {
        now = Date()
        guard state.isRunning, let model = SettingsWindow.shared.model else { return }
        let s = model.layout.widgets.pomodoro
        if state.remaining(at: now, s) <= 0 {
            let finished = state.phase
            state.advance(s)
            Notifier.post(finished == .work ? "Time for a break" : "Back to work",
                          finished == .work ? "Round \(state.round) done." : "Round \(state.round) starts now.")
            state.start(now: now, s)
        }
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

extension PomodoroState.Phase {
    var title: String {
        switch self {
        case .work: "Focus"
        case .shortBreak: "Short Break"
        case .longBreak: "Long Break"
        }
    }
}

struct PomodoroFace: View {
    let model: AppModel
    let size: CGFloat
    private var p: Pomodoro { .shared }

    var body: some View {
        let s = model.layout.widgets.pomodoro
        let remaining = p.state.remaining(at: p.now, s)
        let fraction = 1 - remaining / p.state.length(s)
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 4)
            Circle().trim(from: 0, to: fraction).stroke(p.state.phase == .work ? Color.red : Color.green,
                                                        style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(Pomodoro.format(remaining))
                .font(.system(size: size * 0.22, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .frame(width: size * 0.84, height: size * 0.84)
        .frame(width: size, height: size)
        .onAppear { p.tickIfNeeded() }
    }
}

struct PomodoroPanel: View {
    let model: AppModel
    private var p: Pomodoro { .shared }

    var body: some View {
        @Bindable var model = model
        let s = model.layout.widgets.pomodoro
        VStack(spacing: Space.md) {
            Text("\(p.state.phase.title) · Round \(p.state.round)").font(.headline)
            Text(Pomodoro.format(p.state.remaining(at: p.now, s)))
                .font(.system(size: 44, weight: .semibold, design: .rounded))
                .monospacedDigit()
            HStack {
                Button(p.state.isRunning ? "Pause" : "Start") {
                    if p.state.isRunning { p.state.pause(now: Date(), s) } else { p.state.start(now: Date(), s) }
                    p.tickIfNeeded()
                }
                .buttonStyle(.borderedProminent)
                Button("Skip") { p.state.advance(s) }
                Button("Reset") { p.state.reset() }
            }
            Form {
                Stepper("Focus: \(s.workMinutes) min", value: $model.layout.widgets.pomodoro.workMinutes, in: 5...90, step: 5)
                Stepper("Break: \(s.breakMinutes) min", value: $model.layout.widgets.pomodoro.breakMinutes, in: 1...30)
                Stepper("Long break: \(s.longBreakMinutes) min", value: $model.layout.widgets.pomodoro.longBreakMinutes, in: 5...60, step: 5)
                Stepper("Long break every \(s.roundsBeforeLongBreak) rounds", value: $model.layout.widgets.pomodoro.roundsBeforeLongBreak, in: 2...8)
            }
            .formStyle(.columns)
        }
        .padding(Space.lg)
        .frame(width: 300)
    }
}

// MARK: Drink water

@MainActor
final class WaterReminder {
    static let shared = WaterReminder()
    private var timer: Timer?

    func schedule(model: AppModel) {
        timer?.invalidate()
        let minutes = model.layout.widgets.water.remindEveryMinutes
        guard minutes > 0 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: true) { _ in
            MainActor.assumeIsolated {
                guard let m = SettingsWindow.shared.model else { return }
                let w = m.layout.widgets.water
                // Only during waking hours, and only until the goal is met.
                let hour = Calendar.current.component(.hour, from: Date())
                if hour >= 8, hour < 22, w.today() < w.goal {
                    Notifier.post("Drink some water", "\(w.today()) of \(w.goal) glasses so far today.")
                }
            }
        }
    }
}

struct WaterFace: View {
    let model: AppModel
    let size: CGFloat

    var body: some View {
        let w = model.layout.widgets.water
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 4)
            Circle().trim(from: 0, to: min(1, Double(w.today()) / Double(max(1, w.goal))))
                .stroke(.cyan, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Image(systemName: "drop.fill").font(.system(size: size * 0.2)).foregroundStyle(.cyan)
                Text("\(w.today())/\(w.goal)").font(.system(size: size * 0.18, weight: .semibold, design: .rounded))
            }
        }
        .frame(width: size * 0.84, height: size * 0.84)
        .frame(width: size, height: size)
    }
}

struct WaterPanel: View {
    let model: AppModel

    var body: some View {
        @Bindable var model = model
        let w = model.layout.widgets.water
        VStack(spacing: Space.md) {
            Text("Drink Water").font(.headline)
            Text("\(w.today()) of \(w.goal) glasses").font(.title2)
            HStack {
                Button { model.layout.widgets.water.add(-1) } label: { Image(systemName: "minus") }
                Button { model.layout.widgets.water.add(1) } label: { Label("Add a Glass", systemImage: "drop.fill") }
                    .buttonStyle(.borderedProminent)
            }
            Form {
                Stepper("Daily goal: \(w.goal)", value: $model.layout.widgets.water.goal, in: 1...20)
                Picker("Remind me", selection: $model.layout.widgets.water.remindEveryMinutes) {
                    Text("Never").tag(0)
                    Text("Every 30 minutes").tag(30)
                    Text("Every hour").tag(60)
                    Text("Every 2 hours").tag(120)
                }
            }
            .formStyle(.columns)
            .onChange(of: w.remindEveryMinutes) { WaterReminder.shared.schedule(model: model) }
        }
        .padding(Space.lg)
        .frame(width: 280)
    }
}

// MARK: Progress

struct ProgressPanel: View {
    let model: AppModel
    @State private var title = ""
    @State private var target = 10.0

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Progress").font(.headline)
            TimelineView(.everyMinute) { ctx in
                VStack(spacing: Space.sm) {
                    ForEach(TimeProgress.allCases, id: \.self) { p in
                        bar("This \(p.rawValue)", p.fraction(at: ctx.date))
                    }
                }
            }
            if !model.layout.widgets.goals.isEmpty { Divider() }
            ForEach(model.layout.widgets.goals) { g in
                VStack(alignment: .leading, spacing: Space.xs) {
                    bar(g.title, g.fraction)
                    HStack {
                        Text("\(g.current.formatted()) of \(g.target.formatted())").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button { step(g.id, -1) } label: { Image(systemName: "minus") }.buttonStyle(.borderless)
                        Button { step(g.id, 1) } label: { Image(systemName: "plus") }.buttonStyle(.borderless)
                    }
                }
                .contextMenu { Button("Remove Goal") { model.layout.widgets.goals.removeAll { $0.id == g.id } } }
            }
            Divider()
            HStack {
                TextField("New goal", text: $title).textFieldStyle(.roundedBorder)
                TextField("Target", value: $target, format: .number).textFieldStyle(.roundedBorder).frame(width: 64)
                Button("Add") {
                    model.layout.widgets.goals.append(ProgressGoal(title: title, target: target))
                    title = ""
                }
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || target <= 0)
            }
        }
        .padding(Space.lg)
        .frame(width: 320)
    }

    private func bar(_ title: String, _ f: Double) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text(title)
                Spacer()
                Text(f, format: .percent.precision(.fractionLength(0))).foregroundStyle(.secondary).monospacedDigit()
            }
            ProgressView(value: f)
        }
    }

    private func step(_ id: UUID, _ by: Double) {
        guard let i = model.layout.widgets.goals.firstIndex(where: { $0.id == id }) else { return }
        model.layout.widgets.goals[i].current = max(0, model.layout.widgets.goals[i].current + by)
    }
}
