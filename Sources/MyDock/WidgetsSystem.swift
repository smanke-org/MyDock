import AppKit
import AudioToolbox
import CoreAudio
import CoreWLAN
import IOKit.ps
import IOKit.pwr_mgt
import SwiftUI
import MyDockKit

// MARK: System stats

@Observable
@MainActor
final class SystemStats {
    static let shared = SystemStats()
    var cpu = 0.0
    var memoryUsed = 0.0
    var memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)
    var diskFree = 0.0
    var diskTotal = 0.0
    var netIn = 0.0
    var netOut = 0.0
    var battery: Int?
    var charging = false
    var cpuHistory: [Double] = []
    /// GPU use, 0–1, from the graphics driver's own statistics; nil when it reports none.
    var gpu: Double?
    var gpuHistory: [Double] = []
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var lastNet: (inB: UInt64, outB: UInt64, at: Date)?
    private var timer: Timer?
    private var lastDisk = Date.distantPast

    func start() {
        guard timer == nil else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 3, repeats: true) { _ in
            MainActor.assumeIsolated { SystemStats.shared.sample() }
        }
    }

    func sample() {
        // CPU from the kernel's tick counters.
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        if r == KERN_SUCCESS {
            let t = info.cpu_ticks
            let busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3)
            let total = busy + UInt64(t.2)
            if let last = lastTicks, total > last.total {
                cpu = Double(busy - last.busy) / Double(total - last.total)
                cpuHistory.append(cpu)
                if cpuHistory.count > 30 { cpuHistory.removeFirst() }
            }
            lastTicks = (busy, total)
        }
        // Memory: active + wired + compressed, like Activity Monitor's "Memory Used".
        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let vr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount) }
        }
        if vr == KERN_SUCCESS {
            let page = Double(getpagesize())
            memoryUsed = (Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)) * page
        }
        // Disk
        if let g = Self.gpuUtilization() {
            gpu = g
            gpuHistory.append(g)
            if gpuHistory.count > 30 { gpuHistory.removeFirst() }
        }
        // Disk space changes slowly: ask every 10 seconds, not on every CPU sample.
        if Date().timeIntervalSince(lastDisk) > 10, let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            diskFree = Double(v.volumeAvailableCapacityForImportantUsage ?? 0)
            diskTotal = Double(v.volumeTotalCapacity ?? 0)
            lastDisk = Date()
        }
        // Network bytes across interfaces.
        var inB: UInt64 = 0, outB: UInt64 = 0
        var addrs: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&addrs) == 0, let first = addrs {
            var p: UnsafeMutablePointer<ifaddrs>? = first
            while let a = p {
                if a.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let data = a.pointee.ifa_data {
                    let name = String(cString: a.pointee.ifa_name)
                    if !name.hasPrefix("lo") {
                        let d = data.assumingMemoryBound(to: if_data.self).pointee
                        inB += UInt64(d.ifi_ibytes)
                        outB += UInt64(d.ifi_obytes)
                    }
                }
                p = a.pointee.ifa_next
            }
            freeifaddrs(addrs)
        }
        let now = Date()
        if let last = lastNet, inB >= last.inB, outB >= last.outB {
            let dt = now.timeIntervalSince(last.at)
            netIn = Double(inB - last.inB) / dt
            netOut = Double(outB - last.outB) / dt
        }
        lastNet = (inB, outB, now)
        // Battery
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
           let src = list.first,
           let d = IOPSGetPowerSourceDescription(blob, src)?.takeUnretainedValue() as? [String: Any] {
            battery = d[kIOPSCurrentCapacityKey] as? Int
            charging = (d[kIOPSIsChargingKey] as? Bool) ?? false
        }
    }

    /// "Device Utilization %" from the IOAccelerator's PerformanceStatistics: what Activity
    /// Monitor's GPU History shows. Needs no permission. The busiest GPU wins on Macs with two.
    static func gpuUtilization() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
               let pct = (stats["Device Utilization %"] ?? stats["GPU Activity(%)"]) as? NSNumber {
                best = max(best ?? 0, min(1, pct.doubleValue / 100))
            }
        }
        return best
    }

    static func bytes(_ b: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .memory) }
    static func rate(_ b: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file) + "/s" }
}

struct SystemStatsFace: View {
    let size: CGFloat
    private var s: SystemStats { .shared }

    var body: some View {
        VStack(spacing: 2) {
            Text("CPU").font(.system(size: size * 0.16, weight: .semibold)).foregroundStyle(.secondary)
            Text(s.cpu, format: .percent.precision(.fractionLength(0)))
                .font(.system(size: size * 0.26, weight: .semibold, design: .rounded)).monospacedDigit()
            Gauge(value: s.memoryUsed / max(1, s.memoryTotal)) { EmptyView() }
                .gaugeStyle(.accessoryLinearCapacity)
                .tint(.orange)
                .frame(width: size * 0.7)
        }
        .frame(width: size, height: size)
        .onAppear { s.start() }
    }
}

struct GPUFace: View {
    let size: CGFloat
    private var s: SystemStats { .shared }

    var body: some View {
        VStack(spacing: 2) {
            Text("GPU").font(.system(size: size * 0.16, weight: .semibold)).foregroundStyle(.secondary)
            Group {
                if let g = s.gpu { Text(g, format: .percent.precision(.fractionLength(0))) } else { Text("—") }
            }
            .font(.system(size: size * 0.26, weight: .semibold, design: .rounded)).monospacedDigit()
            Gauge(value: s.gpu ?? 0) { EmptyView() }
                .gaugeStyle(.accessoryLinearCapacity)
                .tint(.purple)
                .frame(width: size * 0.7)
        }
        .frame(width: size, height: size)
        .onAppear { s.start() }
    }
}

struct GPUPanel: View {
    private var s: SystemStats { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("GPU").font(.headline)
            if let g = s.gpu {
                LabeledContent("In use") { Text(g, format: .percent.precision(.fractionLength(0))).monospacedDigit() }
                HistoryChart(values: s.gpuHistory, color: .purple)
                Text("The last 10 seconds").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("This Mac's graphics driver doesn't report how busy the GPU is.").foregroundStyle(.secondary)
            }
            Button("Open Activity Monitor") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
        }
        .padding(Space.lg)
        .frame(width: 300)
        .onAppear { s.start() }
    }
}

struct SystemStatsPanel: View {
    private var s: SystemStats { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("System").font(.headline)
            row("CPU", s.cpu.formatted(.percent.precision(.fractionLength(0))), s.cpu)
            HistoryChart(values: s.cpuHistory, color: .tint)
            if let g = s.gpu { row("GPU", g.formatted(.percent.precision(.fractionLength(0))), g) }
            row("Memory", "\(SystemStats.bytes(s.memoryUsed)) of \(SystemStats.bytes(s.memoryTotal))", s.memoryUsed / max(1, s.memoryTotal))
            row("Disk", "\(SystemStats.bytes(s.diskFree)) free", 1 - s.diskFree / max(1, s.diskTotal))
            LabeledContent("Network") {
                Text("↓ \(SystemStats.rate(s.netIn))  ↑ \(SystemStats.rate(s.netOut))").monospacedDigit()
            }
            if let b = s.battery {
                row("Battery", "\(b)%\(s.charging ? ", charging" : "")", Double(b) / 100)
            }
            Button("Open Activity Monitor") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
        }
        .padding(Space.lg)
        .frame(width: 300)
        .onAppear { s.start() }
    }

    private func row(_ title: String, _ value: String, _ f: Double) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack { Text(title); Spacer(); Text(value).foregroundStyle(.secondary).monospacedDigit() }
            ProgressView(value: min(1, max(0, f)))
        }
    }
}

/// A small bar chart of recent values (0…peak) that always fits the width it is given:
/// the bars share the width instead of each taking a fixed size.
struct HistoryChart<S: ShapeStyle>: View {
    let values: [Double]
    var peak: Double = 1
    let color: S
    var slots = 30

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            // Older slots stay empty until there is that much history, so bars don't jump in width.
            ForEach(0..<slots, id: \.self) { i in
                let index = i - (slots - values.count)
                let v = index >= 0 && index < values.count ? values[index] / peak : 0
                // A faint full-height track, so a quiet stretch still reads as a chart.
                RoundedRectangle(cornerRadius: 2)
                    .fill(.quaternary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(color)
                            .frame(height: max(2, 32 * min(1, v)))
                            .opacity(index >= 0 ? 1 : 0)
                    }
            }
        }
        .frame(height: 32, alignment: .bottom)
        .frame(maxWidth: .infinity)
    }
}

// MARK: Quick toggles

@Observable
@MainActor
final class Toggles {
    static let shared = Toggles()
    var darkMode = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    var awake = false
    var wifi = CWWiFiClient.shared().interface()?.powerOn() ?? false
    var desktopIcons = (UserDefaults(suiteName: "com.apple.finder")?.object(forKey: "CreateDesktop") as? Bool) ?? true
    var hiddenFiles = UserDefaults(suiteName: "com.apple.finder")?.bool(forKey: "AppleShowAllFiles") ?? false
    var message: String?
    private var assertion: IOPMAssertionID = 0

    func setDarkMode(_ on: Bool) {
        run("tell application \"System Events\" to tell appearance preferences to set dark mode to \(on)")
        darkMode = on
    }

    func setAwake(_ on: Bool) {
        if on {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "MyDock Keep Awake" as CFString, &assertion)
        } else if assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
        awake = on
    }

    func setWifi(_ on: Bool) {
        do {
            try CWWiFiClient.shared().interface()?.setPower(on)
            wifi = on
        } catch {
            message = "Couldn't change Wi-Fi."
        }
    }

    func setDesktopIcons(_ on: Bool) {
        shell("/usr/bin/defaults", ["write", "com.apple.finder", "CreateDesktop", "-bool", on ? "true" : "false"])
        shell("/usr/bin/killall", ["Finder"])
        desktopIcons = on
    }

    func setHiddenFiles(_ on: Bool) {
        shell("/usr/bin/defaults", ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", on ? "true" : "false"])
        shell("/usr/bin/killall", ["Finder"])
        hiddenFiles = on
    }

    private func run(_ source: String) {
        var err: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&err)
        if err != nil { message = "MyDock needs permission to control System Events." }
    }

    private func shell(_ tool: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try? p.run()
        p.waitUntilExit()
    }
}

struct TogglesPanel: View {
    private var t: Toggles { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Quick Toggles").font(.headline)
            LazyVGrid(columns: [GridItem(.fixed(156)), GridItem(.fixed(156))], spacing: Space.sm) {
                tile("Dark Mode", "moon.fill", t.darkMode) { t.setDarkMode(!t.darkMode) }
                tile("Keep Awake", "cup.and.saucer.fill", t.awake) { t.setAwake(!t.awake) }
                tile("Wi-Fi", "wifi", t.wifi) { t.setWifi(!t.wifi) }
                tile("Desktop Icons", "menubar.dock.rectangle", t.desktopIcons) { t.setDesktopIcons(!t.desktopIcons) }
                tile("Hidden Files", "eye", t.hiddenFiles) { t.setHiddenFiles(!t.hiddenFiles) }
                tile("Focus", "moon.circle.fill", false) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension")!)
                }
                tile("Bluetooth", "dot.radiowaves.left.and.right", false) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
                }
                tile("Lock Screen", "lock.fill", false) {
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
                    p.arguments = ["displaysleepnow"]
                    try? p.run()
                }
            }
            if let m = t.message { Text(m).font(.caption).foregroundStyle(.red) }
            Text("Focus and Bluetooth open their settings; macOS lets only its own apps switch them.")
                .font(.caption).foregroundStyle(.secondary).frame(width: 320, alignment: .leading)
        }
        .padding(Space.lg)
    }

    private func tile(_ title: String, _ symbol: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                Image(systemName: symbol)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary)))
                    .foregroundStyle(on ? Palette.onAccent : .primary)
                Text(title).font(.callout).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(Space.sm)
            .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.5)))
        }
        .buttonStyle(.plain)
    }
}

// MARK: Audio

/// Output devices and volume through Core Audio.
@Observable
@MainActor
final class Audio {
    static let shared = Audio()
    struct Device: Identifiable, Hashable { var id: AudioDeviceID; var name: String }
    var outputs: [Device] = []
    var current: AudioDeviceID = 0
    var volume: Float = 0
    var muted = false

    func refresh() {
        outputs = Self.allDevices().filter { Self.hasOutput($0) }.map { Device(id: $0, name: Self.name($0)) }
        current = Self.defaultOutput()
        volume = Self.getVolume(current) ?? 0
        muted = Self.getMute(current)
    }

    func select(_ id: AudioDeviceID) {
        var dev = id
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &dev)
        refresh()
    }

    func setVolume(_ v: Float) {
        var value = v
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(current, &addr, 0, nil, UInt32(MemoryLayout<Float>.size), &value)
        volume = v
    }

    func setMute(_ m: Bool) {
        var value: UInt32 = m ? 1 : 0
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(current, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        muted = m
    }

    static func allDevices() -> [AudioDeviceID] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size)
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids)
        return ids
    }

    static func hasOutput(_ id: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size)
        return size > 0
    }

    static func name(_ id: AudioDeviceID) -> String {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name)
        return (name?.takeRetainedValue() as String?) ?? "Device \(id)"
    }

    static func defaultOutput() -> AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    static func getVolume(_ id: AudioDeviceID) -> Float? {
        var v: Float = 0
        var size = UInt32(MemoryLayout<Float>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    static func getMute(_ id: AudioDeviceID) -> Bool {
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &v)
        return v != 0
    }
}

struct AudioPanel: View {
    private var a: Audio { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Sound").font(.headline)
            HStack {
                Button { a.setMute(!a.muted) } label: {
                    Image(systemName: a.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 20)
                }
                .buttonStyle(.borderless)
                Slider(value: Binding(get: { Double(a.volume) }, set: { a.setVolume(Float($0)) }), in: 0...1)
            }
            Text("Output").font(.caption.bold()).foregroundStyle(.secondary)
            ForEach(a.outputs) { d in
                Button { a.select(d.id) } label: {
                    HStack {
                        Image(systemName: d.id == a.current ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(d.id == a.current ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        Text(d.name)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(Space.lg)
        .frame(width: 280)
        .onAppear { a.refresh() }
    }
}
