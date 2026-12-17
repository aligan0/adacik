import AppKit
import SwiftUI

@MainActor
final class PlayerModel: ObservableObject {
    /// The player currently shown (nil when neither Spotify nor Music is running).
    @Published private(set) var kind: PlayerKind?
    @Published private(set) var info: NowPlaying?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var needsAutomationPermission = false
    @Published private(set) var errorText: String?
    @Published private(set) var lyrics: Lyrics?
    @Published private(set) var lyricIndex: Int?

    /// Interpolated playback position (seconds) shown in the scrubber.
    @Published var position: Double = 0
    @Published var volume: Double = 50

    var isScrubbing = false
    var isChangingVolume = false
    var onTrackChange: (() -> Void)?

    var isLive: Bool { info?.isPlaying == true }
    var hasPlayerContent: Bool { info != nil }
    var currentLyric: String? {
        guard let lyrics, let i = lyricIndex, lyrics.lines.indices.contains(i) else { return nil }
        return lyrics.lines[i].text
    }

    private var expanded = false
    private var preferred: PlayerKind?
    private var pollTimer: Timer?
    private var tickTimer: Timer?
    private var fetchedAt = Date()
    private var inFlight = false
    private var artworkKey = ""
    private var artworkCache: [String: NSImage] = [:]
    private var volumeTask: Task<Void, Never>?
    private var lastTrackID = ""
    private var tokens: [NSObjectProtocol] = []
    private var lyricsKey = ""

    var tint: Color {
        kind == .music ? Color(red: 0.98, green: 0.26, blue: 0.36) : Color(red: 0.12, green: 0.84, blue: 0.38)
    }

    // MARK: Lifecycle

    func start() {
        // Players broadcast state changes; react instantly instead of waiting for a poll.
        let dnc = DistributedNotificationCenter.default()
        let names: [(String, PlayerKind)] = [
            ("com.spotify.client.PlaybackStateChanged", .spotify),
            ("com.apple.Music.playerInfo", .music),
        ]
        for (name, k) in names {
            tokens.append(dnc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] note in
                let state = note.userInfo?["Player State"] as? String
                MainActor.assumeIsolated { self?.playerNotified(k, state: state) }
            })
        }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            tokens.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                guard PlayerKind.allCases.contains(where: { $0.bundleID == id }) else { return }
                MainActor.assumeIsolated {
                    _ = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 800_000_000)
                        self?.refresh(force: true)
                    }
                }
            })
        }
        schedulePolling()
        refresh(force: true)
    }

    func setExpanded(_ e: Bool) {
        expanded = e
        schedulePolling()
        if e { refresh(force: true) }
    }

    private func schedulePolling() {
        pollTimer?.invalidate()
        tickTimer?.invalidate()
        tickTimer = nil
        let poll = Timer(timeInterval: expanded ? 1.0 : 3.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(poll, forMode: .common)
        pollTimer = poll
        // Runs while collapsed too so lyrics stay in sync; it only publishes on line changes.
        let tick = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(tick, forMode: .common)
        tickTimer = tick
    }

    private func playerNotified(_ k: PlayerKind, state: String?) {
        if state == "Playing" { preferred = k }
        refresh(force: true)
    }

    private func pickKind() -> PlayerKind? {
        let running = PlayerKind.allCases.filter { $0.isEnabled && $0.isRunning }
        if running.count <= 1 { return running.first }
        if let p = preferred, running.contains(p) { return p }
        if let k = kind, running.contains(k) { return k }
        return running.first
    }

    // MARK: State

    func refresh(force: Bool = false) {
        let k = pickKind()
        if k != kind {
            kind = k
            info = nil
            artwork = nil
            artworkKey = ""
            errorText = nil
            needsAutomationPermission = false
            clearLyrics()
        }
        guard let k else { return }
        if inFlight && !force { return }
        inFlight = true
        ScriptRunner.shared.run(k.statusScript, cache: true) { [weak self] result in
            guard let self else { return }
            self.inFlight = false
            guard self.kind == k else { return }
            switch result {
            case .success(let d):
                self.apply(NowPlaying.parse(d))
            case .failure(.notAuthorized):
                self.needsAutomationPermission = true
            case .failure(let e):
                self.errorText = e.message
            }
        }
    }

    private func apply(_ np: NowPlaying?) {
        needsAutomationPermission = false
        errorText = nil
        let previousID = lastTrackID
        info = np
        fetchedAt = Date()
        guard let np else {
            artwork = nil
            artworkKey = ""
            clearLyrics()
            return
        }
        if !isScrubbing { position = np.position }
        if !isChangingVolume && volumeTask == nil { volume = np.volume }
        loadArtwork(for: np)
        loadLyrics(for: np)
        updateLyricIndex(at: np.position)
        lastTrackID = np.trackID
        if !previousID.isEmpty, previousID != np.trackID, np.isPlaying { onTrackChange?() }
    }

    private var currentTime: Double {
        guard let info else { return 0 }
        guard info.isPlaying else { return info.position }
        return min(info.duration, info.position + Date().timeIntervalSince(fetchedAt))
    }

    private func tick() {
        guard let info, info.isPlaying, !isScrubbing else { return }
        let t = currentTime
        if expanded { position = t }
        updateLyricIndex(at: t)
    }

    // MARK: Lyrics

    private func updateLyricIndex(at t: Double) {
        let i = lyrics?.index(at: t + 0.25)
        if i != lyricIndex { lyricIndex = i }
    }

    private func clearLyrics() {
        lyricsKey = ""
        if lyrics != nil { lyrics = nil }
        if lyricIndex != nil { lyricIndex = nil }
    }

    func lyricsPreferenceChanged() {
        clearLyrics()
        if let info { loadLyrics(for: info) }
    }

    private func loadLyrics(for np: NowPlaying) {
        guard Prefs.lyrics, !np.title.isEmpty, np.duration > 0 else { clearLyrics(); return }
        let key = np.trackID.isEmpty ? "\(np.artist)|\(np.title)" : np.trackID
        guard key != lyricsKey else { return }
        clearLyrics()
        lyricsKey = key
        Task { [weak self] in
            let found = await LyricsProvider.shared.lyrics(
                title: np.title, artist: np.artist, album: np.album, duration: np.duration)
            guard let self, self.lyricsKey == key else { return }
            self.lyrics = found
            self.updateLyricIndex(at: self.currentTime)
        }
    }

    private func loadArtwork(for np: NowPlaying) {
        guard let kind else { return }
        let key = kind == .spotify ? np.artworkURL : np.trackID
        guard !key.isEmpty else { artwork = nil; return }
        guard key != artworkKey else { return }
        artworkKey = key
        if let cached = artworkCache[key] { artwork = cached; return }
        if artworkCache.count > 40 { artworkCache.removeAll() }

        switch kind {
        case .spotify:
            // Only Spotify's own image servers, over https.
            guard let url = URL(string: key), url.scheme == "https",
                  let host = url.host?.lowercased(),
                  ["scdn.co", "spotifycdn.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return }
            Task { [weak self] in
                guard let response = try? await URLSession.shared.data(from: url),
                      let img = NSImage(data: response.0) else { return }
                guard let self, self.artworkKey == key else { return }
                self.artworkCache[key] = img
                self.artwork = img
            }
        case .music:
            let script = PlayerKind.music.wrap("return data of artwork 1 of current track")
            ScriptRunner.shared.run(script) { [weak self] result in
                guard let self, self.artworkKey == key else { return }
                if case .success(let d) = result, let img = NSImage(data: d.data) {
                    self.artworkCache[key] = img
                    self.artwork = img
                } else {
                    self.artwork = nil
                }
            }
        }
    }

    // MARK: Commands

    private func command(_ body: String, refresh: Bool = true) {
        guard let k = kind, k.isRunning else { return }
        ScriptRunner.shared.run(k.wrap(body)) { [weak self] result in
            if case .failure(.notAuthorized) = result { self?.needsAutomationPermission = true }
        }
        guard refresh else { return }
        // Commands and status share a serial queue, so this read sees the new state.
        self.refresh(force: true)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            self?.refresh(force: true)
        }
    }

    func playPause() {
        if var i = info {
            i.position = position
            i.state = i.isPlaying ? "paused" : "playing"
            info = i
            fetchedAt = Date()
        }
        command("playpause")
    }

    func next() { command("next track") }
    func previous() { command("previous track") }

    func seek(to seconds: Double) {
        guard let d = info?.duration, d > 0 else { return }
        let t = max(0, min(d - 0.5, seconds))
        position = t
        info?.position = t
        fetchedAt = Date()
        updateLyricIndex(at: t)
        command("set player position to \(String(format: "%.2f", t))")
    }

    func skip(by delta: Double) { seek(to: position + delta) }

    func setVolume(_ v: Double) {
        volume = v
        guard volumeTask == nil else { return } // throttle: the latest value is sent when the task fires
        volumeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 70_000_000)
            guard let self else { return }
            self.volumeTask = nil
            self.command("set sound volume to \(Int(self.volume.rounded()))", refresh: false)
        }
    }

    func toggleShuffle() {
        guard let kind else { return }
        info?.shuffle.toggle()
        command(kind.shuffleToggleScript)
    }

    func toggleRepeat() {
        guard let kind else { return }
        info?.repeatOn.toggle()
        command(kind.repeatToggleScript)
    }

    func open(_ k: PlayerKind? = nil) {
        guard let url = (k ?? kind)?.appURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}

#if SNAPSHOT
extension PlayerModel {
    /// Test hook used by Tools/Snapshot.swift to render the UI with sample data.
    func loadPreview(kind: PlayerKind, info: NowPlaying?, artwork: NSImage?, lyrics: Lyrics? = nil, lyricIndex: Int? = nil) {
        self.lyrics = lyrics
        self.lyricIndex = lyricIndex
        self.kind = kind
        self.info = info
        self.artwork = artwork
        self.position = info?.position ?? 0
        self.volume = info?.volume ?? 50
    }
}
#endif
