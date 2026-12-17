import AppKit
import EventKit
import SwiftUI

// MARK: - Live activity shown on the collapsed island (timer, download)

enum IslandActivity: Equatable {
    case timer(remaining: Int, fraction: Double, label: String, paused: Bool, rest: Bool)
    case download(name: String, fraction: Double?)
    case agent(project: String, waiting: Bool, elapsed: Int)
}

// MARK: - Timer / Pomodoro

@MainActor
final class TimerModel: ObservableObject {
    enum Phase: Equatable { case timer, focus, rest }

    @Published private(set) var phase: Phase = .timer
    @Published private(set) var endDate: Date?
    @Published private(set) var pausedRemaining: TimeInterval?
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var now = Date()

    /// Called with the phase that just ended.
    var onFinish: ((Phase) -> Void)?
    private var ticker: Timer?

    var isActive: Bool { endDate != nil || pausedRemaining != nil }
    var isPaused: Bool { pausedRemaining != nil }
    var remaining: TimeInterval {
        if let p = pausedRemaining { return p }
        guard let e = endDate else { return 0 }
        return max(0, e.timeIntervalSince(now))
    }
    /// Elapsed share of the whole duration, 0...1.
    var fraction: Double { total > 0 ? min(1, max(0, 1 - remaining / total)) : 0 }
    var label: String {
        switch phase {
        case .focus: return "Odak"
        case .rest: return "Mola"
        case .timer: return "Zamanlayıcı"
        }
    }

    func start(minutes: Double, phase: Phase = .timer) {
        total = minutes * 60
        endDate = Date().addingTimeInterval(total)
        pausedRemaining = nil
        self.phase = phase
        now = Date()
        startTicker()
    }

    func startPomodoro() { start(minutes: Double(Prefs.focusMinutes), phase: .focus) }

    func pause() {
        guard let e = endDate else { return }
        pausedRemaining = max(0, e.timeIntervalSinceNow)
        endDate = nil
        ticker?.invalidate()
    }

    func resume() {
        guard let p = pausedRemaining else { return }
        endDate = Date().addingTimeInterval(p)
        pausedRemaining = nil
        now = Date()
        startTicker()
    }

    func add(minutes: Double) {
        let d = minutes * 60
        total += d
        if let e = endDate { endDate = e.addingTimeInterval(d) } else if let p = pausedRemaining { pausedRemaining = p + d }
        now = Date()
    }

    func stop() {
        endDate = nil
        pausedRemaining = nil
        total = 0
        phase = .timer
        ticker?.invalidate()
    }

    private func startTicker() {
        ticker?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func tick() {
        now = Date()
        guard let e = endDate, now >= e else { return }
        let finished = phase
        endDate = nil
        ticker?.invalidate()
        if finished == .focus {
            // Pomodoro: a short break starts on its own; the next focus block waits for the user.
            start(minutes: Double(Prefs.breakMinutes), phase: .rest)
        } else {
            total = 0
            phase = .timer
        }
        onFinish?(finished)
    }

    #if SNAPSHOT
    func loadPreview(remaining: TimeInterval, total: TimeInterval, phase: Phase) {
        self.total = total
        self.phase = phase
        pausedRemaining = remaining
    }
    #endif
}

// MARK: - Calendar

@MainActor
final class CalendarModel: ObservableObject {
    enum Access { case notAsked, granted, denied }

    struct Event: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool
        let color: Color
        let link: URL?
    }

    @Published private(set) var access: Access = .notAsked
    @Published private(set) var events: [Event] = []

    /// Called once per meeting, `Prefs.meetingLead` minutes before it starts.
    var onReminder: ((Event, Int) -> Void)?
    private let store = EKEventStore()
    private var reminded: Set<String> = []
    private var ticker: Timer?
    private var observer: Any?

    func start() {
        updateAccess()
        guard access == .granted else { return }
        reload()
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            }
        }
        if ticker == nil {
            let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            }
            RunLoop.main.add(t, forMode: .common)
            ticker = t
        }
    }

    /// Asks macOS for calendar access; only ever called from the user's click.
    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.start() }
            }
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    func openCalendarApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
    }

    func join(_ event: Event) {
        if let link = event.link { NSWorkspace.shared.open(link) }
    }

    private func updateAccess() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .notAsked
        default: access = .denied
        }
    }

    func reload() {
        updateAccess()
        guard access == .granted else { events = []; return }
        let now = Date()
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: now)
        guard let end = cal.date(byAdding: .day, value: 1, to: dayStart) else { return }
        let predicate = store.predicateForEvents(withStart: dayStart, end: end, calendars: nil)
        events = store.events(matching: predicate)
            .filter { $0.endDate > now && $0.status != .canceled }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
            .map { e in
                Event(id: e.calendarItemIdentifier + "\(e.startDate.timeIntervalSince1970)",
                      title: (e.title?.isEmpty == false ? e.title! : "Adsız etkinlik"),
                      start: e.startDate, end: e.endDate, allDay: e.isAllDay,
                      color: Color(nsColor: e.calendar?.color ?? .systemBlue),
                      link: Self.meetingLink(e))
            }
        checkReminders(now: now)
    }

    private func checkReminders(now: Date) {
        guard Prefs.meetingReminder else { return }
        let lead = TimeInterval(Prefs.meetingLead * 60)
        for e in events where !e.allDay && !reminded.contains(e.id) {
            let until = e.start.timeIntervalSince(now)
            if until > 0 && until <= lead {
                reminded.insert(e.id)
                onReminder?(e, max(1, Int((until / 60).rounded(.up))))
            }
        }
    }

    /// Finds a video-call link in the event's URL, location or notes.
    static func meetingLink(_ e: EKEvent) -> URL? {
        // Only https links whose real host is one of these services; "evil.com/?zoom.us" does not count.
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com", "facetime.apple.com"]
        let candidates = [e.url?.absoluteString, e.location, e.notes].compactMap { $0 }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in candidates {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let url = match.url, url.scheme?.lowercased() == "https",
                      let host = url.host?.lowercased() else { continue }
                if hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }

    #if SNAPSHOT
    func loadPreview(_ list: [Event], access: Access = .granted) { events = list; self.access = access }
    #endif
}

// MARK: - Downloads

/// Follows downloads in the Downloads folder through the progress that browsers publish
/// for each file (the same progress Finder draws). No file contents are read.
@MainActor
final class DownloadMonitor: ObservableObject {
    struct Item: Equatable {
        let key: ObjectIdentifier
        var name: String
        /// nil while the total size is unknown.
        var fraction: Double?
    }

    @Published private(set) var current: Item?
    /// Called with the file name when a download completes.
    var onFinished: ((String) -> Void)?

    private var subscriber: Any?
    private var tracked: [ObjectIdentifier: Progress] = [:]
    private var order: [ObjectIdentifier] = []
    private var lastFraction: [ObjectIdentifier: Double] = [:]
    private var poll: Timer?

    func start() {
        guard subscriber == nil,
              let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        subscriber = Progress.addSubscriber(forFileURL: dir) { [weak self] progress in
            nonisolated(unsafe) let p = progress
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.published(p) } }
            return {
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.unpublished(p) } }
            }
        }
    }

    func stop() {
        if let subscriber { Progress.removeSubscriber(subscriber) }
        subscriber = nil
        tracked.removeAll(); order.removeAll(); lastFraction.removeAll()
        poll?.invalidate(); poll = nil
        current = nil
    }

    private func published(_ p: Progress) {
        // Only downloads: file copies and moves into the folder publish progress too.
        if let kind = p.userInfo[.fileOperationKindKey] as? Progress.FileOperationKind, kind != .downloading { return }
        let key = ObjectIdentifier(p)
        debugLog.notice("download started")
        tracked[key] = p
        order.removeAll { $0 == key }
        order.append(key)
        startPolling()
        refresh()
    }

    private func unpublished(_ p: Progress) {
        let key = ObjectIdentifier(p)
        guard tracked[key] != nil else { return }
        let done = p.isFinished || (lastFraction[key] ?? 0) >= 0.995 || p.fractionCompleted >= 0.995
            || (p.totalUnitCount > 0 && p.completedUnitCount >= p.totalUnitCount)
        let name = Self.displayName(p)
        tracked[key] = nil
        order.removeAll { $0 == key }
        lastFraction[key] = nil
        debugLog.notice("download ended, done=\(done, privacy: .public)")
        if done && !p.isCancelled { onFinished?(name) }
        if tracked.isEmpty { poll?.invalidate(); poll = nil }
        refresh()
    }

    private func startPolling() {
        guard poll == nil else { return }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        poll = t
    }

    private func refresh() {
        guard let key = order.last, let p = tracked[key] else { current = nil; return }
        let known = p.totalUnitCount > 0 && !p.isIndeterminate
        let f = known ? min(1, max(0, p.fractionCompleted)) : nil
        if let f { lastFraction[key] = f }
        let item = Item(key: key, name: Self.displayName(p), fraction: f)
        if item != current { current = item }
    }

    /// File name without the browser's temporary extension.
    static func displayName(_ p: Progress) -> String {
        guard let url = p.fileURL ?? (p.userInfo[.fileURLKey] as? URL) else { return "Dosya" }
        var name = url.lastPathComponent
        for ext in [".download", ".crdownload", ".part", ".opdownload", ".partial"] where name.lowercased().hasSuffix(ext) {
            name = String(name.dropLast(ext.count))
        }
        return name
    }

    #if SNAPSHOT
    func loadPreview(name: String, fraction: Double?) {
        current = Item(key: ObjectIdentifier(self), name: name, fraction: fraction)
    }
    #endif
}

// MARK: - Color picker

enum ColorPick {
    static func hex(_ color: NSColor) -> (String, Double, Double, Double)? {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        let r = Double(c.redComponent), g = Double(c.greenComponent), b = Double(c.blueComponent)
        let hex = String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
        return (hex, r, g, b)
    }
}
