import AppKit
import CoreAudio
import IOKit.ps

// MARK: - Preferences

enum Prefs {
    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }
    private static func set(_ key: String, _ value: Bool) { UserDefaults.standard.set(value, forKey: key) }

    static var haptics: Bool { get { bool("haptics", true) } set { set("haptics", newValue) } }
    static var lyrics: Bool { get { bool("lyrics", false) } set { set("lyrics", newValue) } }
    static var lyricsOnIsland: Bool { get { bool("lyricsOnIsland", true) } set { set("lyricsOnIsland", newValue) } }
    static var chargeNotice: Bool { get { bool("chargeNotice", true) } set { set("chargeNotice", newValue) } }
    static var deviceNotice: Bool { get { bool("deviceNotice", true) } set { set("deviceNotice", newValue) } }
    static var volumeHUD: Bool { get { bool("volumeHUD", true) } set { set("volumeHUD", newValue) } }
    static var privacy: Bool { get { bool("privacy", true) } set { set("privacy", newValue) } }
    static var lowBattery: Bool { get { bool("lowBattery", true) } set { set("lowBattery", newValue) } }
    static var network: Bool { get { bool("network", true) } set { set("network", newValue) } }
    static var shelf: Bool { get { bool("shelf", true) } set { set("shelf", newValue) } }
    static var screenshots: Bool { get { bool("screenshots", true) } set { set("screenshots", newValue) } }
    static var downloads: Bool { get { bool("downloads", true) } set { set("downloads", newValue) } }
    static var calendar: Bool { get { bool("calendarTab", true) } set { set("calendarTab", newValue) } }
    static var meetingReminder: Bool { get { bool("meetingReminder", true) } set { set("meetingReminder", newValue) } }
    static var timer: Bool { get { bool("timerTab", true) } set { set("timerTab", newValue) } }
    static var timerSound: Bool { get { bool("timerSound", true) } set { set("timerSound", newValue) } }
    static var aiTab: Bool { get { bool("aiTab", true) } set { set("aiTab", newValue) } }
    static var agentNotices: Bool { get { bool("agentNotices", true) } set { set("agentNotices", newValue) } }
    static var agentApprovals: Bool { get { bool("agentApprovals", true) } set { set("agentApprovals", newValue) } }
    static var keepAwakeForAgents: Bool { get { bool("keepAwakeForAgents", true) } set { set("keepAwakeForAgents", newValue) } }
    static var aiUsage: Bool { get { bool("aiUsage", true) } set { set("aiUsage", newValue) } }
    /// macOS 26: the floating island uses Liquid Glass instead of solid black.
    static var liquidGlass: Bool { get { bool("liquidGlass", false) } set { set("liquidGlass", newValue) } }
    static var colorPicker: Bool { get { bool("colorPicker", true) } set { set("colorPicker", newValue) } }
    /// Collapsed island keeps showing the song title instead of only the artwork.
    static var alwaysShowTitle: Bool { get { bool("alwaysShowTitle", false) } set { set("alwaysShowTitle", newValue) } }

    private static func int(_ key: String, _ fallback: Int) -> Int {
        UserDefaults.standard.object(forKey: key) as? Int ?? fallback
    }
    static var meetingLead: Int { get { int("meetingLead", 5) } set { UserDefaults.standard.set(newValue, forKey: "meetingLead") } }
    static var focusMinutes: Int { get { int("focusMinutes", 25) } set { UserDefaults.standard.set(newValue, forKey: "focusMinutes") } }
    static var breakMinutes: Int { get { int("breakMinutes", 5) } set { UserDefaults.standard.set(newValue, forKey: "breakMinutes") } }
    /// Shelf entries older than this many hours are removed; 0 keeps them.
    static var shelfAutoClearHours: Int { get { int("shelfAutoClearHours", 0) } set { UserDefaults.standard.set(newValue, forKey: "shelfAutoClearHours") } }
    /// Delay before the island opens under the pointer, in milliseconds.
    /// Seconds an approval waits on the island before it goes back to the terminal.
    static var agentApprovalWait: Int { get { int("agentApprovalWait", 45) } set { UserDefaults.standard.set(newValue, forKey: "agentApprovalWait") } }
    static var hoverDelayMs: Int { get { int("hoverDelayMs", 50) } set { UserDefaults.standard.set(newValue, forKey: "hoverDelayMs") } }
}

// MARK: - Transient notifications shown on the island

struct BatteryPart: Equatable, Hashable {
    let label: String
    let level: Int
}

enum IslandNotice: Equatable {
    case power(pluggedIn: Bool, charging: Bool, level: Int)
    case device(name: String, symbol: String, battery: [BatteryPart])
    case volume(level: Float, muted: Bool)
    case lowBattery(level: Int)
    case network(connected: Bool, label: String)
    case privacy(camera: Bool, app: String?)
    case screenshot(url: URL)
    case timerDone(title: String, subtitle: String, rest: Bool)
    case meeting(title: String, minutes: Int)
    case download(name: String)
    case color(hex: String, red: Double, green: Double, blue: Double)
    case agent(title: String, project: String, waiting: Bool)

    var isVolume: Bool { if case .volume = self { return true } else { return false } }
    var isScreenshot: Bool { if case .screenshot = self { return true } else { return false } }
}

// MARK: - Mac battery

@MainActor
final class PowerMonitor: ObservableObject {
    @Published private(set) var hasBattery = false
    @Published private(set) var level = 100
    @Published private(set) var isCharging = false
    @Published private(set) var onAC = true
    /// Minutes until full (while charging) or until empty (on battery); nil while macOS is still estimating.
    @Published private(set) var minutesLeft: Int?

    /// Called with `true` when the adapter is plugged in, `false` when unplugged.
    var onSourceChange: ((Bool) -> Void)?
    /// Called once when the level drops to 20 % and again at 10 % while on battery.
    var onLowBattery: ((Int) -> Void)?
    private var source: CFRunLoopSource?
    /// Lowest warning threshold already shown in this discharge cycle.
    private var warnedAt = 101

    func start() {
        update(notify: false)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.update(notify: true) }
        }
        if let src = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            source = src
        }
    }

    private func update(notify: Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = max(1, desc[kIOPSMaxCapacityKey] as? Int ?? 100)
            let ac = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let changed = hasBattery && ac != onAC
            hasBattery = true
            level = min(100, Int((Double(current) / Double(maximum) * 100).rounded()))
            isCharging = desc[kIOPSIsChargingKey] as? Bool ?? false
            onAC = ac
            let key = isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let minutes = desc[key] as? Int ?? -1
            minutesLeft = (ac && !isCharging) || minutes <= 0 ? nil : minutes
            if notify && changed { onSourceChange?(ac) }
            checkLow(notify: notify)
            return
        }
    }
}

extension PowerMonitor {
    static let lowThresholds = [10, 20]

    /// "1 sa 5 dk" style duration.
    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) dk" }
        return m == 0 ? "\(h) sa" : "\(h) sa \(m) dk"
    }

    /// Full sentence, e.g. "Dolmasına 1 sa 5 dk" or "3 sa 20 dk kaldı".
    var estimateText: String? {
        guard let m = minutesLeft else { return nil }
        return isCharging ? "Dolmasına \(Self.duration(m))" : "\(Self.duration(m)) kaldı"
    }

    fileprivate func checkLow(notify: Bool) {
        if onAC { warnedAt = 101; return }
        guard let t = Self.lowThresholds.first(where: { level <= $0 }), t < warnedAt else { return }
        warnedAt = t
        if notify { onLowBattery?(level) }
    }
}

// MARK: - Bluetooth audio (AirPods etc.)

/// Reports when the default audio output switches to a Bluetooth device, which is what
/// happens when AirPods connect. Uses CoreAudio only, so no Bluetooth permission is needed.
@MainActor
final class AudioRouteMonitor {
    var onBluetoothConnected: ((String) -> Void)?
    private var lastDevice: AudioObjectID = 0

    func start() {
        lastDevice = Self.defaultOutput()
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.outputChanged() }
        }
    }

    private func outputChanged() {
        let device = Self.defaultOutput()
        guard device != lastDevice else { return }
        lastDevice = device
        guard Self.isBluetooth(device), let name = Self.name(of: device) else { return }
        onBluetoothConnected?(name)
    }

    private static func defaultOutput() -> AudioObjectID {
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return id
    }

    private static func isBluetooth(_ id: AudioObjectID) -> Bool {
        var transport = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &transport) == noErr else { return false }
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    private static func name(of id: AudioObjectID) -> String? {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let status = withUnsafeMutablePointer(to: &name) { ptr in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, ptr)
        }
        guard status == noErr, let name else { return nil }
        return name.takeRetainedValue() as String
    }
}

// MARK: - Device helpers

enum DeviceInfo {
    /// SF Symbol that best matches a headphone name.
    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        let candidates: [String]
        if n.contains("airpods max") { candidates = ["airpods.max", "airpodsmax"] }
        else if n.contains("airpods pro") { candidates = ["airpods.pro", "airpodspro"] }
        else if n.contains("airpods") { candidates = ["airpods.gen3", "airpods"] }
        else if n.contains("beats") { candidates = ["beats.headphones", "headphones"] }
        else { candidates = ["headphones"] }
        return candidates.first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } ?? "headphones"
    }

    /// Short label: "Ali'nin AirPods Pro'su" -> "AirPods Pro".
    static func shortName(_ name: String) -> String {
        for model in ["AirPods Max", "AirPods Pro", "AirPods", "Beats"] where name.localizedCaseInsensitiveContains(model) {
            return model
        }
        return name.count > 14 ? String(name.prefix(13)) + "…" : name
    }

    /// Reads AirPods battery levels from system_profiler (off the main thread, ~1 s).
    static func batteryLevels(for name: String) async -> [BatteryPart] {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                cont.resume(returning: readBattery(for: name))
            }
        }
    }

    private static func readBattery(for name: String) -> [BatteryPart] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        task.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        for controller in controllers {
            for entry in controller["device_connected"] as? [[String: Any]] ?? [] {
                for (deviceName, value) in entry where deviceName == name {
                    guard let info = value as? [String: Any] else { continue }
                    let keys: [(String, String)] = [
                        ("device_batteryLevelLeft", "Sol"), ("device_batteryLevelRight", "Sağ"),
                        ("device_batteryLevelCase", "Kutu"), ("device_batteryLevelMain", "Pil"),
                    ]
                    return keys.compactMap { key, label in
                        guard let raw = info[key] as? String,
                              let level = Int(raw.filter(\.isNumber)) else { return nil }
                        return BatteryPart(label: label, level: level)
                    }
                }
            }
        }
        return []
    }
}

#if SNAPSHOT
extension PowerMonitor {
    /// Test hook used by Tools/Snapshot.swift.
    func loadPreview(level: Int, charging: Bool, minutes: Int? = nil) {
        hasBattery = true
        minutesLeft = minutes
        self.level = level
        isCharging = charging
        onAC = charging
    }
}
#endif
