import AppKit
import AudioToolbox
import CoreAudio
import CoreMediaIO
import CoreWLAN
import Network

// MARK: - CoreAudio helpers

enum CA {
    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    /// Reads a plain numeric property (UInt32, Float32, pid_t, AudioObjectID).
    static func get<T: BinaryInteger & BitwiseCopyable>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, _ fallback: T) -> T? {
        read(id, address, fallback)
    }
    static func get(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, _ fallback: Float32) -> Float32? {
        read(id, address, fallback)
    }
    private static func read<T: BitwiseCopyable>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, _ fallback: T) -> T? {
        var addr = address
        guard AudioObjectHasProperty(id, &addr) else { return nil }
        var value = fallback
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutableBytes(of: &value) { AudioObjectGetPropertyData(id, &addr, 0, nil, &size, $0.baseAddress!) }
        return status == noErr ? value : nil
    }

    static func list(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> [AudioObjectID] {
        var addr = address
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static var system: AudioObjectID { AudioObjectID(kAudioObjectSystemObject) }

    static func defaultOutput() -> AudioObjectID {
        get(system, address(kAudioHardwarePropertyDefaultOutputDevice), AudioObjectID(0)) ?? 0
    }
}

// MARK: - System volume

/// Watches the volume and mute state of the default output device.
@MainActor
final class VolumeMonitor {
    /// (volume 0...1, muted)
    var onChange: ((Float, Bool) -> Void)?

    private var device: AudioObjectID = 0
    private var quietUntil = Date()
    private var last: (Float, Bool)?
    private var listener: AudioObjectPropertyListenerBlock?

    private static let volumeAddress = CA.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
    private static let muteAddress = CA.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)

    func start() {
        listener = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.valueChanged() }
        }
        var defaultAddress = CA.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(CA.system, &defaultAddress, DispatchQueue.main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.attach() }
        }
        attach()
    }

    var current: (Float, Bool) { Self.read(device) }

    private func attach() {
        let newDevice = CA.defaultOutput()
        guard newDevice != device, let listener else { return }
        if device != 0 {
            var v = Self.volumeAddress, m = Self.muteAddress
            AudioObjectRemovePropertyListenerBlock(device, &v, DispatchQueue.main, listener)
            AudioObjectRemovePropertyListenerBlock(device, &m, DispatchQueue.main, listener)
        }
        device = newDevice
        // Switching devices changes the volume too; don't show that as a user change.
        quietUntil = Date().addingTimeInterval(1.2)
        last = Self.read(device)
        var v = Self.volumeAddress, m = Self.muteAddress
        AudioObjectAddPropertyListenerBlock(device, &v, DispatchQueue.main, listener)
        AudioObjectAddPropertyListenerBlock(device, &m, DispatchQueue.main, listener)
    }

    private func valueChanged() {
        let now = Self.read(device)
        defer { last = now }
        guard Date() >= quietUntil else { return }
        if let last, abs(last.0 - now.0) < 0.001, last.1 == now.1 { return }
        onChange?(now.0, now.1)
    }

    private static func read(_ id: AudioObjectID) -> (Float, Bool) {
        let volume = CA.get(id, volumeAddress, Float32(0)) ?? 0
        let muted = (CA.get(id, muteAddress, UInt32(0)) ?? 0) != 0
        return (min(max(volume, 0), 1), muted)
    }
}

// MARK: - Camera & microphone in use

struct PrivacyStatus: Equatable {
    var camera = false
    var mic = false
    var micApp: String?
    var any: Bool { camera || mic }
}

/// Polls whether any process uses the camera (CoreMediaIO) or the microphone (CoreAudio).
/// These are read-only queries, so no camera or microphone permission is required.
@MainActor
final class PrivacyMonitor {
    var onChange: ((PrivacyStatus, PrivacyStatus) -> Void)?
    private(set) var status = PrivacyStatus()
    private var timer: Timer?

    func start() {
        status = Self.read()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func poll() {
        let now = Self.read()
        guard now != status else { return }
        let old = status
        status = now
        onChange?(old, now)
    }

    private static func read() -> PrivacyStatus {
        var s = PrivacyStatus()
        s.camera = cameraInUse()
        (s.mic, s.micApp) = micInUse()
        return s
    }

    // Camera: any CoreMediaIO device that is running somewhere.
    private static func cameraInUse() -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size = UInt32(0)
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used = UInt32(0)
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, size, &used, &devices) == noErr
        else { return false }

        for device in devices {
            var running = UInt32(0)
            var runAddr = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var got = UInt32(0)
            if CMIOObjectGetPropertyData(device, &runAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &running) == noErr,
               running != 0 {
                return true
            }
        }
        return false
    }

    // Microphone: per-process input state (macOS 14.2+), else input-only devices that are running.
    private static func micInUse() -> (Bool, String?) {
        if #available(macOS 14.2, *) {
            let me = ProcessInfo.processInfo.processIdentifier
            var app: String?
            var any = false
            for process in CA.list(CA.system, CA.address(kAudioHardwarePropertyProcessObjectList)) {
                guard (CA.get(process, CA.address(kAudioProcessPropertyIsRunningInput), UInt32(0)) ?? 0) != 0 else { continue }
                let pid = CA.get(process, CA.address(kAudioProcessPropertyPID), pid_t(0)) ?? 0
                if pid == me { continue }
                any = true
                if app == nil { app = appName(pid: pid, process: process) }
            }
            return (any, app)
        }
        for device in CA.list(CA.system, CA.address(kAudioHardwarePropertyDevices)) {
            let inputs = CA.list(device, CA.address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeInput))
            let outputs = CA.list(device, CA.address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput))
            guard !inputs.isEmpty, outputs.isEmpty else { continue }
            if (CA.get(device, CA.address(kAudioDevicePropertyDeviceIsRunningSomewhere), UInt32(0)) ?? 0) != 0 {
                return (true, nil)
            }
        }
        return (false, nil)
    }

    /// "com.google.Chrome.helper" -> "Google Chrome".
    private static func appName(pid: pid_t, process: AudioObjectID) -> String? {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
           let name = app.localizedName {
            return name
        }
        var bundleRef: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = CA.address(kAudioProcessPropertyBundleID)
        let status = withUnsafeMutablePointer(to: &bundleRef) { AudioObjectGetPropertyData(process, &addr, 0, nil, &size, $0) }
        guard status == noErr, let bundleRef else { return NSRunningApplication(processIdentifier: pid)?.localizedName }
        var parts = (bundleRef.takeRetainedValue() as String).split(separator: ".").map(String.init)
        while parts.count >= 2 {
            let id = parts.joined(separator: ".")
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0.activationPolicy == .regular }),
               let name = app.localizedName {
                return name
            }
            parts.removeLast()
        }
        return NSRunningApplication(processIdentifier: pid)?.localizedName
    }
}

// MARK: - Network

/// Reports when the Mac goes offline or comes back online (debounced, quiet after wake).
@MainActor
final class NetworkMonitor {
    /// (connected, label such as the Wi-Fi name, "Wi-Fi" or "Ethernet")
    var onChange: ((Bool, String) -> Void)?

    private let monitor = NWPathMonitor()
    private var reported: Bool?
    private var pending: Task<Void, Never>?
    private var quietUntil = Date()

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let label = Self.label(path)
            Task { @MainActor in self?.pathChanged(connected, label) }
        }
        monitor.start(queue: DispatchQueue(label: "adacik.network"))
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.quietUntil = Date().addingTimeInterval(15) }
        }
    }

    private func pathChanged(_ connected: Bool, _ label: String) {
        guard let reported else { self.reported = connected; return } // initial state
        pending?.cancel()
        guard connected != reported else { return }
        // Wait until the new state holds for a moment, so brief flaps are ignored.
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.reported = connected
            if Date() >= self.quietUntil { self.onChange?(connected, label) }
        }
    }

    nonisolated private static func label(_ path: NWPath) -> String {
        if path.usesInterfaceType(.wifi) {
            return CWWiFiClient.shared().interface()?.ssid() ?? "Wi-Fi"
        }
        if path.usesInterfaceType(.wiredEthernet) { return "Ethernet" }
        if path.usesInterfaceType(.cellular) { return "Hücresel" }
        return "İnternet"
    }
}

// MARK: - Audio output devices

struct OutputDevice: Identifiable, Equatable {
    let id: AudioObjectID
    let name: String
    let symbol: String
}

/// Lists the Mac's audio outputs and switches the default one (like the Sound menu).
@MainActor
final class OutputDevices: ObservableObject {
    @Published private(set) var devices: [OutputDevice] = []
    @Published private(set) var current: AudioObjectID = 0

    func start() {
        refresh()
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var addr = CA.address(selector)
            AudioObjectAddPropertyListenerBlock(CA.system, &addr, DispatchQueue.main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    var currentDevice: OutputDevice? { devices.first { $0.id == current } }

    func select(_ device: OutputDevice) {
        var id = device.id
        var addr = CA.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectSetPropertyData(CA.system, &addr, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &id)
        refresh()
    }

    func refresh() {
        current = CA.defaultOutput()
        devices = CA.list(CA.system, CA.address(kAudioHardwarePropertyDevices)).compactMap { id in
            let outputs = CA.list(id, CA.address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput))
            guard !outputs.isEmpty else { return nil }
            if (CA.get(id, CA.address(kAudioDevicePropertyIsHidden), UInt32(0)) ?? 0) != 0 { return nil }
            guard let name = Self.name(id) else { return nil }
            let transport = CA.get(id, CA.address(kAudioDevicePropertyTransportType), UInt32(0)) ?? 0
            return OutputDevice(id: id, name: name, symbol: Self.symbol(transport: transport, name: name))
        }
    }

    private static func name(_ id: AudioObjectID) -> String? {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = CA.address(kAudioObjectPropertyName)
        let status = withUnsafeMutablePointer(to: &name) { AudioObjectGetPropertyData(id, &addr, 0, nil, &size, $0) }
        guard status == noErr, let name else { return nil }
        return name.takeRetainedValue() as String
    }

    private static func symbol(transport: UInt32, name: String) -> String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return DeviceInfo.symbol(for: name)
        case kAudioDeviceTransportTypeBuiltIn:
            return name.localizedCaseInsensitiveContains("kulaklık") || name.localizedCaseInsensitiveContains("headphone")
                ? "headphones" : "laptopcomputer"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return "tv"
        case kAudioDeviceTransportTypeAirPlay:
            return "airplayaudio"
        case kAudioDeviceTransportTypeUSB:
            return "hifispeaker"
        default:
            return "speaker.wave.2"
        }
    }

    #if SNAPSHOT
    func loadPreview(_ list: [OutputDevice], current: AudioObjectID) { devices = list; self.current = current }
    #endif
}
