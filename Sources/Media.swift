import AppKit

// MARK: - Supported players

enum PlayerKind: String, CaseIterable {
    case spotify, music

    var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    var appName: String { self == .spotify ? "Spotify" : "Music" }
    var displayName: String { self == .spotify ? "Spotify" : "Apple Music" }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    var defaultsKey: String { "enabled.\(rawValue)" }
    var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    /// Wraps a body in a guard so the script never launches the player.
    func wrap(_ body: String) -> String {
        """
        if application "\(appName)" is running then
        tell application "\(appName)"
        \(body)
        end tell
        end if
        """
    }

    /// Returns {state, title, artist, album, duration(s), position(s), volume, shuffle, repeat, artworkURL, trackID}
    var statusScript: String {
        switch self {
        case .spotify:
            return wrap("""
            set ps to (player state as string)
            try
                set t to current track
                return {ps, name of t, artist of t, album of t, (duration of t) / 1000, player position, sound volume, shuffling, repeating, artwork url of t, id of t}
            on error
                return {ps}
            end try
            """)
        case .music:
            return wrap("""
            set ps to (player state as string)
            try
                set t to current track
                set rp to (song repeat as string)
                return {ps, name of t, artist of t, album of t, duration of t, player position, sound volume, shuffle enabled, (rp is not "off"), "", (persistent ID of t)}
            on error
                return {ps}
            end try
            """)
        }
    }

    var shuffleToggleScript: String {
        self == .spotify ? "set shuffling to not shuffling" : "set shuffle enabled to not shuffle enabled"
    }

    var repeatToggleScript: String {
        switch self {
        case .spotify: return "set repeating to not repeating"
        case .music:
            return """
            if song repeat is off then
                set song repeat to all
            else
                set song repeat to off
            end if
            """
        }
    }

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    var icon: NSImage? {
        #if SNAPSHOT
        // Website/preview images must not show third-party logos.
        if ProcessInfo.processInfo.environment["SNAP_PLAIN"] != nil {
            return NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
        }
        #endif
        return appURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
    }
}

// MARK: - Now playing snapshot

struct NowPlaying: Equatable {
    var state: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var position: Double
    var volume: Double
    var shuffle: Bool
    var repeatOn: Bool
    var artworkURL: String
    var trackID: String

    var isPlaying: Bool { state == "playing" }

    static func parse(_ d: NSAppleEventDescriptor) -> NowPlaying? {
        guard d.numberOfItems >= 11 else { return nil }
        func s(_ i: Int) -> String { d.atIndex(i)?.stringValue ?? "" }
        func n(_ i: Int) -> Double { d.atIndex(i)?.doubleValue ?? 0 }
        func b(_ i: Int) -> Bool { d.atIndex(i)?.booleanValue ?? false }
        let np = NowPlaying(
            state: s(1), title: s(2), artist: s(3), album: s(4),
            duration: n(5), position: n(6), volume: n(7),
            shuffle: b(8), repeatOn: b(9), artworkURL: s(10), trackID: s(11)
        )
        if np.title.isEmpty && np.duration <= 0 { return nil }
        return np
    }
}

// MARK: - AppleScript runner (single serial background queue)

enum ScriptError: Error {
    case notAuthorized
    case failed(String)

    var message: String {
        switch self {
        case .notAuthorized: return "Otomasyon izni gerekli"
        case .failed(let m): return m
        }
    }
}

final class ScriptRunner {
    static let shared = ScriptRunner()

    private let queue = DispatchQueue(label: "dockbeat.applescript", qos: .userInitiated)
    private var cache: [String: NSAppleScript] = [:]

    typealias Completion = @MainActor @Sendable (Result<NSAppleEventDescriptor, ScriptError>) -> Void

    func run(_ source: String, cache useCache: Bool = false, completion: Completion? = nil) {
        queue.async {
            let outcome = self.execute(source, useCache: useCache)
            guard let completion else { return }
            Task { @MainActor in completion(outcome) }
        }
    }

    private func execute(_ source: String, useCache: Bool) -> Result<NSAppleEventDescriptor, ScriptError> {
        let script: NSAppleScript
        if useCache, let cached = cache[source] {
            script = cached
        } else {
            guard let s = NSAppleScript(source: source) else { return .failure(.failed("Betik oluşturulamadı")) }
            var compileError: NSDictionary?
            if !s.compileAndReturnError(&compileError) {
                return .failure(.failed(compileError?[NSAppleScript.errorMessage] as? String ?? "Derleme hatası"))
            }
            script = s
            if useCache { cache[source] = s }
        }
        var err: NSDictionary?
        let result = script.executeAndReturnError(&err)
        if let err {
            let code = err[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -1743 || code == -1744 { return .failure(.notAuthorized) }
            let msg = err[NSAppleScript.errorMessage] as? String ?? "AppleScript hatası"
            return .failure(.failed("\(msg) (\(code))"))
        }
        return .success(result)
    }
}
