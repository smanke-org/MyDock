import AppKit
import SwiftUI
import MyDockKit

/// Time Machine's state from `tmutil status` and its settings (read through `defaults export`,
/// which works without Full Disk Access, unlike reading the file or `tmutil latestbackup`).
@Observable
@MainActor
final class TimeMachine {
    static let shared = TimeMachine()

    var configured = false
    var running = false
    var phase: String?
    var percent: Double?
    var timeRemaining: TimeInterval?
    var lastBackup: Date?
    var lastAttempt: Date?
    var destination: String?
    var bytesUsed: Double?
    var bytesAvailable: Double?
    var automatic = false
    var loaded = false

    /// How old a backup may get before the widget turns orange, then red.
    var staleness: Int {
        guard let last = lastBackup else { return 2 }
        let age = Date().timeIntervalSince(last)
        return age < 2 * 86400 ? 0 : age < 7 * 86400 ? 1 : 2
    }

    func load() async {
        let (statusData, prefsData) = await Task.detached {
            (Self.output(["/usr/bin/tmutil", "status", "-X"]), Self.output(["/usr/bin/defaults", "export", "/Library/Preferences/com.apple.TimeMachine", "-"]))
        }.value
        let status = Self.dictionary(statusData), prefs = Self.dictionary(prefsData)
        running = (status?["Running"] as? NSNumber)?.boolValue ?? false
        phase = status?["BackupPhase"] as? String
        let progress = status?["Progress"] as? [String: Any]
        percent = (progress?["Percent"] as? NSNumber)?.doubleValue ?? (status?["Percent"] as? NSNumber)?.doubleValue
        timeRemaining = (progress?["TimeRemaining"] as? NSNumber)?.doubleValue
        automatic = (prefs?["AutoBackup"] as? NSNumber)?.boolValue ?? false
        let destinations = prefs?["Destinations"] as? [[String: Any]] ?? []
        configured = !destinations.isEmpty
        // The destination last used, or the most recently backed-up one.
        let lastID = prefs?["LastDestinationID"] as? String
        let dest = destinations.first { $0["DestinationID"] as? String == lastID }
            ?? destinations.max { (($0["SnapshotDates"] as? [Date])?.last ?? .distantPast) < (($1["SnapshotDates"] as? [Date])?.last ?? .distantPast) }
        destination = dest?["LastKnownVolumeName"] as? String
        lastBackup = destinations.compactMap { ($0["SnapshotDates"] as? [Date])?.last }.max()
        lastAttempt = destinations.compactMap { ($0["AttemptDates"] as? [Date])?.last }.max()
        bytesUsed = (dest?["BytesUsed"] as? NSNumber)?.doubleValue
        bytesAvailable = (dest?["BytesAvailable"] as? NSNumber)?.doubleValue
        loaded = true
    }

    static func dictionary(_ data: Data) -> [String: Any]? {
        try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    nonisolated static func output(_ command: [String]) -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: command[0])
        p.arguments = Array(command.dropFirst())
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return Data() }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return data
    }

    func run(_ args: [String]) {
        Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tmutil")
            p.arguments = args
            try? p.run()
            p.waitUntilExit()
            try? await Task.sleep(for: .seconds(2))
            await TimeMachine.shared.load()
        }
    }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Time-Machine-Settings.extension")!)
    }

    /// Words for the backup phase tmutil reports.
    var phaseText: String {
        switch phase {
        case "Starting", "ThinningPreBackup", "MountingBackupVol", "MountingDiskImage": "Preparing"
        case "FindingChanges", "FindingBackupVol": "Finding changes"
        case "Copying": "Copying"
        case "ThinningPostBackup", "Finishing": "Finishing"
        case "DeletingOldBackups": "Cleaning up"
        default: "Backing up"
        }
    }
}

struct TimeMachineFace: View {
    let size: CGFloat
    private var t: TimeMachine { .shared }

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                .font(.system(size: size * 0.3))
                .foregroundStyle(t.running ? Color.accentColor : [Color.green, .orange, .red][t.staleness])
                .symbolEffect(.rotate, isActive: t.running)
            Text(caption)
                .font(.system(size: size * 0.18, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(width: size, height: size)
        .task {
            while !Task.isCancelled {
                await t.load()
                // Every few seconds while a backup runs, else once a minute.
                try? await Task.sleep(for: .seconds(t.running ? 3 : 60))
            }
        }
    }

    private var caption: String {
        if !t.loaded { return "" }
        if t.running { return t.percent.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "…" }
        guard t.configured else { return "Off" }
        guard let last = t.lastBackup else { return "Never" }
        let age = Date().timeIntervalSince(last)
        if age < 3600 { return "\(max(1, Int(age / 60)))m" }
        if age < 86400 { return "\(Int(age / 3600))h" }
        return "\(Int(age / 86400))d"
    }
}

struct TimeMachinePanel: View {
    private var t: TimeMachine { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Time Machine").font(.headline)
            if t.loaded && !t.configured {
                Text("Time Machine isn't set up on this Mac.").foregroundStyle(.secondary)
                Button("Set Up Time Machine…") { TimeMachine.openSettings() }
            } else {
                if t.running {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack {
                            Text(t.phaseText)
                            Spacer()
                            if let p = t.percent { Text(p, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary) }
                        }
                        ProgressView(value: t.percent ?? 0)
                        if let left = t.timeRemaining, left > 0 {
                            Text("About \(Duration.seconds(left).formatted(.units(allowed: [.hours, .minutes], width: .wide, maximumUnitCount: 2))) left")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                row("Last backup", t.lastBackup.map(Self.when) ?? "None yet")
                if let attempt = t.lastAttempt, attempt > (t.lastBackup ?? .distantPast).addingTimeInterval(60), !t.running {
                    row("Last attempt", attempt.formatted(.relative(presentation: .named)))
                }
                if let d = t.destination { row("Disk", d) }
                if let used = t.bytesUsed, let free = t.bytesAvailable {
                    row("Space", "\(SystemStats.bytes(free)) free of \(SystemStats.bytes(used + free))")
                }
                row("Automatic backups", t.automatic ? "On" : "Off")
                HStack {
                    if t.running {
                        Button("Stop Backup") { t.run(["stopbackup"]) }
                    } else {
                        Button("Back Up Now") { t.run(["startbackup"]) }
                    }
                    Spacer()
                    Button("Settings…") { TimeMachine.openSettings() }
                }
            }
        }
        .padding(Space.lg)
        .frame(width: 320)
        .task {
            while !Task.isCancelled {
                await t.load()
                try? await Task.sleep(for: .seconds(t.running ? 2 : 30))
            }
        }
    }

    /// "Today at 8:06 AM", "Yesterday at 8:06 AM", "Dec 9 at 8:06 AM".
    static func when(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f.string(from: date)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }
}
