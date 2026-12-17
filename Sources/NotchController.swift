import AppKit
import Combine
import SwiftUI

// MARK: - Shared state & layout

@MainActor
final class IslandState: ObservableObject {
    @Published var expanded = false
    /// Brief "peek" shown when the track changes while collapsed.
    @Published var peeking = false
    /// Charging / AirPods banner currently on screen.
    @Published var notice: IslandNotice?
    @Published var notchSize = CGSize(width: 180, height: 32)
    /// No physical notch: the island is a floating pill inside the menu bar and opens as a detached card.
    @Published var floating = false
    /// Bumped when a preference that affects layout changes.
    @Published var prefsVersion = 0
    /// Which page the expanded island shows.
    @Published var tab: IslandTab = .media
    /// Files are being dragged over the island.
    @Published var dropping = false
    /// Camera / microphone currently in use (drives the green / orange dots).
    @Published var privacy = PrivacyStatus()
    /// Latest screenshot and its thumbnail.
    @Published var screenshot: URL?
    @Published var screenshotImage: NSImage?
    /// Timer or download shown on the collapsed island.
    @Published var activity: IslandActivity?
    /// Starts the screen color picker (set by the controller).
    var pickColor: (() -> Void)?
    /// Opens the Settings window (the island never connects Claude Code by itself).
    var openSettings: (() -> Void)?
}

enum IslandTab { case media, shelf, calendar, timer, ai, mirror, output, screenshot }

enum IslandMode { case idle, privacy, live, lyrics, peek, activity, notice, expanded }

enum IslandLayout {
    static let expandedWidth: CGFloat = 560
    static let expandedPlayerHeight: CGFloat = 160
    static let expandedIdleHeight: CGFloat = 94
    static let shelfHeight: CGFloat = 116
    static let mirrorHeight: CGFloat = 196
    static let outputHeight: CGFloat = 136
    static let screenshotHeight: CGFloat = 170
    static let calendarHeight: CGFloat = 140
    static let timerHeight: CGFloat = 132
    static let aiHeight: CGFloat = 150
    /// Wider ears for the collapsed timer / download, so "12:34" fits.
    static let activityEarExtra: CGFloat = 14
    static let screenshotNoticeHeight: CGFloat = 76
    /// Extra width on each side for the camera / microphone dot.
    static let indicatorExtra: CGFloat = 12
    static let shadowPad: CGFloat = 30
    /// Gap between the screen's top edge and the floating island (Macs without a notch).
    static let floatInset: CGFloat = 1
    /// Collapsed width reserved in the middle of the floating pill (there is no camera to avoid).
    static let floatCore: CGFloat = 40
    /// Song title shown in the middle of the floating pill.
    static let floatTitle: CGFloat = 150

    /// Corner radius of the floating island: a capsule when collapsed, a rounded card when open.
    @MainActor static func floatRadius(_ mode: IslandMode, state: IslandState, size: CGSize) -> CGFloat {
        switch mode {
        case .expanded: return 24
        case .peek, .lyrics: return 18
        case .notice where state.notice?.isScreenshot == true: return 22
        default: return size.height / 2
        }
    }

    static func topRadius(_ mode: IslandMode) -> CGFloat { mode == .expanded ? 14 : 6 }
    static func bottomRadius(_ mode: IslandMode) -> CGFloat {
        switch mode {
        case .expanded: return 30
        case .peek, .lyrics: return 16
        default: return 10
        }
    }

    static func ear(_ notch: CGSize) -> CGFloat { notch.height + 8 }
    static let noticeEar: CGFloat = 122
    static let lyricsStrip: CGFloat = 28

    /// Single source of truth for which shape the island takes.
    @MainActor static func mode(_ state: IslandState, _ model: PlayerModel) -> IslandMode {
        if state.expanded { return .expanded }
        if state.notice != nil { return .notice }
        if state.peeking && model.isLive { return .peek }
        if state.activity != nil { return .activity }
        if model.isLive {
            if Prefs.lyricsOnIsland && model.currentLyric != nil { return .lyrics }
            return Prefs.alwaysShowTitle && !state.floating ? .peek : .live
        }
        return state.privacy.any ? .privacy : .idle
    }

    @MainActor static func size(_ mode: IslandMode, state: IslandState, model: PlayerModel) -> CGSize {
        let notch = state.notchSize
        let t = topRadius(mode)
        let extra = state.privacy.any ? 2 * indicatorExtra : 0
        let ear = ear(notch)
        switch mode {
        case .idle:
            return CGSize(width: notch.width + 2 * t, height: notch.height)
        case .privacy:
            return CGSize(width: notch.width + 2 * ear + 2 * t, height: notch.height)
        case .live:
            let title = state.floating ? floatTitle : 0
            return CGSize(width: notch.width + 2 * ear + 2 * t + extra + title, height: notch.height)
        case .activity:
            let title = state.floating ? floatTitle : 0
            return CGSize(width: notch.width + 2 * (ear + activityEarExtra) + 2 * t + title, height: notch.height)
        case .lyrics:
            return CGSize(width: max(notch.width + 2 * ear + 2 * t + 120 + extra, 380), height: notch.height + lyricsStrip)
        case .peek:
            return CGSize(width: max(notch.width + 2 * ear + 2 * t + 90 + extra, 340), height: notch.height + 34)
        case .notice:
            if state.notice?.isScreenshot == true {
                return CGSize(width: max(notch.width + 2 * noticeEar + 2 * t, 400),
                              height: notch.height + screenshotNoticeHeight)
            }
            return CGSize(width: notch.width + 2 * noticeEar + 2 * t, height: notch.height)
        case .expanded:
            let body: CGFloat
            switch state.tab {
            case .shelf: body = shelfHeight
            case .mirror: body = mirrorHeight
            case .output: body = outputHeight
            case .screenshot: body = screenshotHeight
            case .calendar: body = calendarHeight
            case .timer: body = timerHeight
            case .ai: body = aiHeight
            case .media: body = model.hasPlayerContent ? expandedPlayerHeight : expandedIdleHeight
            }
            return CGSize(width: expandedWidth, height: topRowHeight(state) + body)
        }
    }

    /// Height of the expanded island's top row: the notch height, or a roomier row when floating.
    @MainActor static func topRowHeight(_ state: IslandState) -> CGFloat {
        state.floating ? 34 : state.notchSize.height
    }

    static func windowSize(_ notch: CGSize) -> CGSize {
        CGSize(width: expandedWidth + 2 * shadowPad,
               height: max(notch.height, 34) + max(expandedPlayerHeight, mirrorHeight) + shadowPad + 2 * floatInset)
    }
}

// MARK: - Window

final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Allow the window to sit over the menu bar / notch.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    required init(rootView: Content) { super.init(rootView: rootView) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: File promises
    // Some drags carry a promise instead of a file (the macOS screenshot thumbnail, Photos,
    // Mail attachments). SwiftUI's onDrop ignores those, so they are handled here.

    /// Called with the drop point (window coordinates) and the received files.
    var onPromisedFiles: ((NSPoint, [URL]) -> Void)?
    /// Where promised files are written.
    var promiseDestination: (() -> URL)?

    private static var promiseTypes: [NSPasteboard.PasteboardType] {
        NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    }

    static func isPromiseOnly(_ pb: NSPasteboard) -> Bool {
        let types = pb.types ?? []
        return types.contains(where: promiseTypes.contains) && !types.contains(.fileURL)
    }

    func registerPromiseTypes() {
        let current = registeredDraggedTypes
        let missing = Self.promiseTypes.filter { !current.contains($0) }
        if !missing.isEmpty { registerForDraggedTypes(current + missing) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        registerPromiseTypes()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if Self.isPromiseOnly(sender.draggingPasteboard) { return .copy }
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if Self.isPromiseOnly(sender.draggingPasteboard) { return .copy }
        return super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if Self.isPromiseOnly(sender.draggingPasteboard) { return true }
        return super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        guard Self.isPromiseOnly(pb), let destination = promiseDestination?(),
              let receivers = pb.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
              !receivers.isEmpty else {
            return super.performDragOperation(sender)
        }
        let point = sender.draggingLocation
        let queue = OperationQueue()
        let group = DispatchGroup()
        let lock = NSLock()
        nonisolated(unsafe) var urls: [URL] = []
        for receiver in receivers {
            group.enter()
            receiver.receivePromisedFiles(atDestination: destination, options: [:], operationQueue: queue) { url, error in
                if error == nil { lock.lock(); urls.append(url); lock.unlock() }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.onPromisedFiles?(point, urls) }
        }
        return true
    }
}

// MARK: - Controller

@MainActor
final class NotchController {
    let model = PlayerModel()
    let state = IslandState()
    let power = PowerMonitor()
    let shelf = ShelfModel()
    let mirror = MirrorModel()
    let outputs = OutputDevices()
    let timerModel = TimerModel()
    let calendar = CalendarModel()
    let downloads = DownloadMonitor()
    let agents = AgentHub()
    let usage = UsageModel()
    let awake = KeepAwake()
    private var activityWatch: [AnyCancellable] = []
    private var sampler: NSColorSampler?
    private var sampling = false
    private let screenshots = ScreenshotMonitor()
    private let clipboardShots = ClipboardScreenshotMonitor()
    private var tabWatch: AnyCancellable?
    private var cameraQuietUntil = Date()
    private let audio = AudioRouteMonitor()
    private let volume = VolumeMonitor()
    private let privacy = PrivacyMonitor()
    private let network = NetworkMonitor()
    private var dragBaseline = NSPasteboard(name: .drag).changeCount
    private let panel = NotchPanel()
    private var hosting: FirstMouseHostingView<IslandView>?
    private var noticeTask: Task<Void, Never>?

    private var screen: NSScreen?
    private var notchCenterX: CGFloat = 0
    private var monitors: [Any] = []
    private var timer: Timer?
    private var hoverStart: Date?
    private var leftAt: Date?
    private var peekTask: Task<Void, Never>?

    init() {
        let hosting = FirstMouseHostingView(rootView: IslandView(state: state, model: model, power: power, shelf: shelf, mirror: mirror, outputs: outputs,
                                                               timer: timerModel, calendar: calendar,
                                                               agents: agents, usage: usage, awake: awake))
        panel.contentView = hosting
        hosting.promiseDestination = { ScreenshotMonitor.screenshotFolder() }
        hosting.onPromisedFiles = { [weak self] point, urls in self?.receivedPromisedFiles(urls, at: point) }
        self.hosting = hosting
        layoutWindow()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.layoutWindow() }
        }

        let handler: (NSEvent) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { event in
            handler(event)
            return event
        }) {
            monitors.append(l)
        }

        model.onTrackChange = { [weak self] in self?.peek() }
        model.start()

        power.onSourceChange = { [weak self] pluggedIn in
            guard Prefs.chargeNotice else { return }
            self?.showPowerNotice(pluggedIn: pluggedIn)
        }
        power.start()

        audio.onBluetoothConnected = { [weak self] name in
            guard Prefs.deviceNotice else { return }
            self?.showDeviceNotice(name: name)
        }
        audio.start()

        power.onLowBattery = { [weak self] level in
            guard Prefs.lowBattery else { return }
            self?.showNotice(.lowBattery(level: level), seconds: 4.5)
        }

        volume.onChange = { [weak self] level, muted in
            guard Prefs.volumeHUD else { return }
            self?.showVolume(level: level, muted: muted)
        }
        volume.start()

        // The camera runs only while the mirror page is on screen.
        tabWatch = state.$tab.sink { [weak self] tab in
            if tab != .mirror { self?.mirror.stop() }
        }
        mirror.onActiveChange = { [weak self] active in
            guard let self else { return }
            // Our own mirror should not light the "camera in use" indicator.
            if !active { self.cameraQuietUntil = Date().addingTimeInterval(2.5) }
            self.refreshPrivacy()
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_700_000_000)
                self?.refreshPrivacy()
            }
        }

        privacy.onChange = { [weak self] old, new in self?.privacyChanged(old: old, new: new) }
        privacy.start()
        refreshPrivacy()

        network.onChange = { [weak self] connected, label in
            guard Prefs.network else { return }
            self?.showNotice(.network(connected: connected, label: label), seconds: 3)
        }
        network.start()

        outputs.start()
        setupExtras()
        screenshots.onScreenshot = { [weak self] url in self?.showScreenshot(url) }
        clipboardShots.onScreenshot = { [weak self] url in self?.showScreenshot(url) }
        if Prefs.screenshots { screenshots.start(); clipboardShots.start() }

        if UserDefaults.standard.bool(forKey: "mirrorStatus") { MirrorModel.logDiagnostics() }
        panel.orderFrontRegardless()
        // Slow safety net in case mouse-moved events are missed.
        ensureTimer(interval: 0.25)
    }

    // MARK: Geometry

    /// `-floatingIsland YES` forces the notch-less design (for testing on a notched Mac).
    private let forceFloating = UserDefaults.standard.bool(forKey: "floatingIsland")

    /// Prefers the built-in display with a notch; otherwise shows a floating pill in the menu bar
    /// of the main screen.
    func layoutWindow() {
        let notched = forceFloating ? nil : NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        guard let screen = notched ?? NSScreen.main ?? NSScreen.screens.first else { return }
        self.screen = screen
        let f = screen.frame

        var notch: CGSize
        notchCenterX = f.midX
        if !forceFloating, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           screen.safeAreaInsets.top > 0 {
            notch = CGSize(width: f.width - left.width - right.width, height: screen.safeAreaInsets.top)
            notchCenterX = f.minX + left.width + notch.width / 2
            state.floating = false
        } else {
            // Menu bar height (24 pt on most Macs; it may be hidden, in which case use 24).
            var bar = f.maxY - screen.visibleFrame.maxY
            if bar < 20 || bar > 40 { bar = 24 }
            notch = CGSize(width: IslandLayout.floatCore, height: bar - 2 * IslandLayout.floatInset)
            state.floating = true
        }
        state.notchSize = notch

        let w = IslandLayout.windowSize(notch)
        panel.setFrame(NSRect(x: notchCenterX - w.width / 2, y: f.maxY - w.height,
                              width: w.width, height: w.height), display: true)
    }

    private var currentMode: IslandMode { IslandLayout.mode(state, model) }

    private func islandRect(_ mode: IslandMode) -> NSRect {
        guard let screen else { return .zero }
        let s = IslandLayout.size(mode, state: state, model: model)
        let top = state.floating ? IslandLayout.floatInset : 0
        return NSRect(x: notchCenterX - s.width / 2, y: screen.frame.maxY - s.height - top, width: s.width, height: s.height)
    }

    // MARK: Mouse tracking

    /// `-pinExpanded YES` launch argument keeps the island open (for screenshots / debugging).
    private let pinned = UserDefaults.standard.bool(forKey: "pinExpanded")

    private func mouseMoved() {
        if pinned { expand(); return }
        if sampling { return }
        let p = NSEvent.mouseLocation
        let buttonDown = NSEvent.pressedMouseButtons & 1 != 0
        if !buttonDown {
            shelf.isDraggingOut = false
            dragBaseline = NSPasteboard(name: .drag).changeCount
        }
        let fileDrag = buttonDown && isDraggingFiles()

        if state.expanded {
            let inside = islandRect(.expanded).insetBy(dx: -12, dy: -12).contains(p)
            let dragging = buttonDown && (model.isScrubbing || model.isChangingVolume || shelf.isDraggingOut)
                || mirror.awaitingPermission
            let dropping = fileDrag && !shelf.isDraggingOut
            if state.dropping != dropping {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    state.dropping = dropping
                    if dropping { state.tab = .shelf }
                }
            }
            if inside || dragging {
                leftAt = nil
            } else {
                if leftAt == nil { leftAt = Date() }
                if let leftAt, Date().timeIntervalSince(leftAt) > 0.25 { collapse() }
            }
            ensureTimer(interval: 1.0 / 30)
            return
        }

        // Trigger zone: the visible island plus a little slack, up to the very top edge.
        // Dragged files get a wider zone so the shelf is easy to hit.
        var zone = islandRect(currentMode).insetBy(dx: fileDrag ? -60 : -10, dy: fileDrag ? -30 : -4)
        zone.size.height += 4
        if fileDrag && zone.contains(p) {
            expand(dropping: true)
            ensureTimer(interval: 1.0 / 30)
        } else if !buttonDown && zone.contains(p) {
            if hoverStart == nil { hoverStart = Date() }
            if let hoverStart, Date().timeIntervalSince(hoverStart) >= Double(Prefs.hoverDelayMs) / 1000 { expand() }
            ensureTimer(interval: 1.0 / 30)
        } else if fileDrag {
            hoverStart = nil
            ensureTimer(interval: 1.0 / 30)
        } else {
            hoverStart = nil
            ensureTimer(interval: 0.25)
        }
    }

    /// True while a drag session that carries files is in progress anywhere on screen.
    private func isDraggingFiles() -> Bool {
        guard Prefs.shelf else { return false }
        let board = NSPasteboard(name: .drag)
        guard board.changeCount != dragBaseline else { return false }
        if FirstMouseHostingView<IslandView>.isPromiseOnly(board) { return true }
        return board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    private func ensureTimer(interval: TimeInterval) {
        if let timer, abs(timer.timeInterval - interval) < 0.001 { return }
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Transitions

    private func expand(dropping: Bool = false) {
        guard !state.expanded else { return }
        hoverStart = nil
        leftAt = nil
        peekTask?.cancel()
        noticeTask?.cancel()
        model.setExpanded(true)
        shelf.prune()
        let fromScreenshot = state.notice?.isScreenshot == true && state.screenshot != nil
        withAnimation(.spring(response: 0.42, dampingFraction: 0.74)) {
            state.peeking = false
            state.notice = nil
            state.dropping = dropping
            if dropping {
                state.tab = .shelf
            } else if !agents.approvals.isEmpty && Prefs.aiTab {
                state.tab = .ai
            } else if fromScreenshot {
                state.tab = .screenshot
            } else if !model.hasPlayerContent && !shelf.items.isEmpty && Prefs.shelf {
                state.tab = .shelf
            } else {
                state.tab = .media
            }
            state.expanded = true
        }
        panel.ignoresMouseEvents = false
        hosting?.registerPromiseTypes()
        if Prefs.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    private func collapse() {
        guard state.expanded else { return }
        leftAt = nil
        panel.ignoresMouseEvents = true
        model.setExpanded(false)
        mirror.stop()
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
            state.expanded = false
            state.dropping = false
        }
    }

    private func peek() {
        guard !state.expanded, model.isLive else { return }
        peekTask?.cancel()
        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { state.peeking = true }
        peekTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self else { return }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { self.state.peeking = false }
        }
    }

    // MARK: Notices (charging, AirPods)

    func showPowerNotice(pluggedIn: Bool) {
        let charging = pluggedIn && power.level < 100
        showNotice(.power(pluggedIn: pluggedIn, charging: charging, level: power.level), seconds: 3.2)
    }

    func showDeviceNotice(name: String, battery: [BatteryPart]? = nil) {
        let symbol = DeviceInfo.symbol(for: name)
        showNotice(.device(name: name, symbol: symbol, battery: battery ?? []), seconds: 4)
        guard battery == nil else { return }
        // Battery levels show up a moment after the connection.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            let parts = await DeviceInfo.batteryLevels(for: name)
            guard let self, !parts.isEmpty,
                  case .device(let n, let sym, _) = self.state.notice, n == name else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                self.state.notice = .device(name: n, symbol: sym, battery: parts)
            }
        }
    }

    func showVolume(level: Float, muted: Bool) {
        let notice = IslandNotice.volume(level: level, muted: muted)
        if state.notice?.isVolume == true, !state.expanded {
            // Already on screen: update in place so the bar slides instead of the island re-opening.
            state.notice = notice
            scheduleNoticeEnd(after: 1.6)
        } else {
            showNotice(notice, seconds: 1.6)
        }
    }

    func demoVolume() {
        let start = volume.current
        Task { [weak self] in
            for step in [0.25, 0.4, 0.55, 0.7, 0.55] as [Float] {
                self?.showVolume(level: step, muted: false)
                try? await Task.sleep(nanoseconds: 220_000_000)
            }
            self?.showVolume(level: start.0, muted: start.1)
        }
    }

    // MARK: Camera / microphone

    private var privacyDemo: PrivacyStatus?

    private func privacyChanged(old: PrivacyStatus, new: PrivacyStatus) {
        refreshPrivacy()
        guard Prefs.privacy, privacyDemo == nil else { return }
        if new.camera && !old.camera && !mirrorMasksCamera {
            showNotice(.privacy(camera: true, app: nil), seconds: 2.8)
        } else if new.mic && !old.mic {
            showNotice(.privacy(camera: false, app: new.micApp), seconds: 2.8)
        }
    }

    private var mirrorMasksCamera: Bool { mirror.isActive || Date() < cameraQuietUntil }

    func refreshPrivacy() {
        var target = Prefs.privacy ? (privacyDemo ?? privacy.status) : PrivacyStatus()
        if privacyDemo == nil && mirrorMasksCamera { target.camera = false }
        guard target != state.privacy else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { state.privacy = target }
    }

    func demoPrivacy(camera: Bool) {
        let fake = PrivacyStatus(camera: camera, mic: !camera, micApp: camera ? nil : "FaceTime")
        privacyDemo = fake
        refreshPrivacy()
        showNotice(.privacy(camera: camera, app: fake.micApp), seconds: 2.8)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 7_000_000_000)
            guard let self, self.privacyDemo == fake else { return }
            self.privacyDemo = nil
            self.refreshPrivacy()
        }
    }

    /// Files that arrived from a promise drag (e.g. the screenshot thumbnail).
    private func receivedPromisedFiles(_ urls: [URL], at point: NSPoint) {
        debugLog.notice("promise drop: \(urls.count, privacy: .public) file(s)")
        guard !urls.isEmpty else { return }
        screenshots.ignore(urls)
        // The AirDrop zone is the right-hand part of the drop page.
        let rect = islandRect(.expanded)
        let screenX = panel.frame.minX + point.x
        if state.dropping && screenX > rect.maxX - 26 - 130 {
            shelf.airDrop(urls)
        } else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                shelf.add(urls)
                state.tab = .shelf
            }
        }
        if Prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    }

    func showDemo(_ notice: IslandNotice) { showNotice(notice, seconds: 3.5) }

    // MARK: Timer, calendar, downloads, color picker

    private func setupExtras() {
        state.pickColor = { [weak self] in self?.pickColor() }
        activityWatch = [
            timerModel.objectWillChange.sink { [weak self] _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.refreshActivity() } }
            },
            downloads.objectWillChange.sink { [weak self] _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.refreshActivity() } }
            },
            agents.objectWillChange.sink { [weak self] _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.refreshActivity() } }
            },
        ]
        agents.onDone = { [weak self] s in
            let seconds = Int(Date().timeIntervalSince(s.startedAt))
            self?.showNotice(.agent(title: seconds >= 5 ? "Bitti · \(elapsedText(seconds))" : "\(s.agent) bitti", project: s.project,
                                    waiting: false), seconds: 4)
            if Prefs.timerSound { NSSound(named: "Glass")?.play() }
        }
        agents.onWaiting = { [weak self] s in
            self?.showNotice(.agent(title: "Onay bekliyor", project: s.project, waiting: true), seconds: 4)
            if Prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
        }
        agents.onApproval = { [weak self] in
            guard let self, self.state.expanded else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { self.state.tab = .ai }
        }
        agents.start()
        usage.start()
        timerModel.onFinish = { [weak self] phase in self?.timerFinished(phase) }
        calendar.onReminder = { [weak self] event, minutes in
            self?.showNotice(.meeting(title: event.title, minutes: minutes), seconds: 8)
            if Prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
        }
        if Prefs.calendar { calendar.start() }
        downloads.onFinished = { [weak self] name in
            guard Prefs.downloads else { return }
            self?.showNotice(.download(name: name), seconds: 3.5)
        }
        if Prefs.downloads { downloads.start() }
    }

    func setDownloadsWatching(_ on: Bool) {
        if on { downloads.start() } else { downloads.stop() }
        refreshActivity()
    }

    func setCalendarEnabled(_ on: Bool) {
        if on { calendar.start() }
        if !on && state.tab == .calendar { state.tab = .media }
    }

    func refreshActivity() {
        awake.agents(running: agents.anyRunning)
        var next: IslandActivity?
        let focus = agents.focus
        if let f = focus, f.state == .waiting {
            next = .agent(project: f.project, waiting: true, elapsed: 0)
        } else if Prefs.downloads, let d = downloads.current {
            next = .download(name: d.name, fraction: d.fraction)
        } else if timerModel.isActive {
            next = .timer(remaining: Int(timerModel.remaining.rounded(.up)), fraction: timerModel.fraction,
                          label: timerModel.label, paused: timerModel.isPaused, rest: timerModel.phase == .rest)
        } else if let f = focus {
            next = .agent(project: f.project, waiting: false, elapsed: Int(agents.now.timeIntervalSince(f.startedAt)))
        }
        guard next != state.activity else { return }
        if (next == nil) != (state.activity == nil) {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { state.activity = next }
        } else {
            withAnimation(.easeOut(duration: 0.25)) { state.activity = next }
        }
    }

    private func timerFinished(_ phase: TimerModel.Phase) {
        let notice: IslandNotice
        switch phase {
        case .focus: notice = .timerDone(title: "Mola zamanı", subtitle: "\(Prefs.breakMinutes) dk mola", rest: true)
        case .rest: notice = .timerDone(title: "Mola bitti", subtitle: "Odaklanma zamanı", rest: false)
        case .timer: notice = .timerDone(title: "Süre doldu", subtitle: "Zamanlayıcı", rest: false)
        }
        if Prefs.timerSound { NSSound(named: "Glass")?.play() }
        if Prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
        showNotice(notice, seconds: 6)
    }

    func demoDownload() {
        Task { [weak self] in
            for f in stride(from: 0.0, through: 1.0, by: 0.08) {
                guard let self else { return }
                withAnimation(.easeOut(duration: 0.25)) { self.state.activity = .download(name: "Sunum.pdf", fraction: f) }
                try? await Task.sleep(nanoseconds: 180_000_000)
            }
            guard let self else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { self.state.activity = nil }
            self.showNotice(.download(name: "Sunum.pdf"), seconds: 3.5)
            self.refreshActivity()
        }
    }

    /// Asks first, then adds Adacık's hooks to Claude Code's settings.
    func connectAgents() {
        collapse()
        let alert = NSAlert()
        alert.messageText = "Claude Code'a bağlansın mı?"
        alert.informativeText = """
        Adacık, Claude Code ayar dosyasına (~/.claude/settings.json) küçük "hook" kayıtları ekler. Böylece ajanın durumu adada görünür ve izin istekleri adaya gelir.

        • Diğer ayarların değişmez; dosyanın bir yedeği yanına kaydedilir.
        • Adacık kapalıyken Claude Code her zamanki gibi çalışır.
        • Adadan cevaplanmayan izinler \(Prefs.agentApprovalWait) sn sonra terminale düşer; adadan hiçbir şey kendiliğinden onaylanmaz.
        • İstediğin zaman Ayarlar'dan kaldırabilirsin.
        """
        alert.addButton(withTitle: "Bağla")
        alert.addButton(withTitle: "Vazgeç")
        // Return and Escape both cancel: only a deliberate click on "Bağla" connects.
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try AgentHooks.install(approvals: Prefs.agentApprovals)
            showNotice(.agent(title: "Claude Code bağlandı", project: "Yeni oturumlarda", waiting: false), seconds: 3.5)
        } catch {
            let fail = NSAlert()
            fail.messageText = "Bağlanamadı"
            fail.informativeText = error.localizedDescription
            fail.runModal()
        }
        state.prefsVersion += 1
    }

    /// Opens the system magnifier; the picked color's hex code goes to the clipboard.
    func pickColor() {
        collapse()
        sampling = true
        let s = NSColorSampler()
        sampler = s
        s.show { [weak self] color in
            nonisolated(unsafe) let picked = color
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.sampler = nil
                    self.sampling = false
                    guard let picked, let (hex, r, g, b) = ColorPick.hex(picked) else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(hex, forType: .string)
                    self.showNotice(.color(hex: hex, red: r, green: g, blue: b), seconds: 3)
                }
            }
        }
    }

    // MARK: Screenshots

    func setScreenshotWatching(_ on: Bool) {
        if on { screenshots.start(); clipboardShots.start() } else { screenshots.stop(); clipboardShots.stop() }
    }

    func showScreenshot(_ url: URL) {
        state.screenshot = url
        state.screenshotImage = ScreenshotActions.thumbnail(url)
        if state.expanded {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { state.tab = .screenshot }
        } else {
            showNotice(.screenshot(url: url), seconds: 6)
        }
    }

    private func showNotice(_ notice: IslandNotice, seconds: Double) {
        guard !state.expanded else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) {
            state.peeking = false
            state.notice = notice
        }
        scheduleNoticeEnd(after: seconds)
    }

    private func scheduleNoticeEnd(after seconds: Double) {
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { self.state.notice = nil }
        }
    }
}
