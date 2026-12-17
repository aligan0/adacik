import SwiftUI
import AppKit

// MARK: - Notch shape (concave top corners, rounded bottom corners)

struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    /// Macs without a notch: every corner is rounded (a capsule or card that floats below the top edge).
    var floating = false

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        if floating {
            let r = min(bottomRadius, rect.height / 2, rect.width / 2)
            return Path(roundedRect: rect, cornerRadius: r, style: .continuous)
        }
        let t = topRadius
        let b = max(0, min(bottomRadius, rect.height - t, (rect.width - 2 * t) / 2))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t), control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY), control: CGPoint(x: rect.minX + t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b), control: CGPoint(x: rect.maxX - t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Root

/// Set by the snapshot tool so views render their final state without entry animations.
@MainActor enum RenderMode { static var snapshot = false }

struct IslandView: View {
    @ObservedObject var state: IslandState
    @ObservedObject var model: PlayerModel
    @ObservedObject var power: PowerMonitor
    @ObservedObject var shelf: ShelfModel
    @ObservedObject var mirror: MirrorModel
    @ObservedObject var outputs: OutputDevices
    @ObservedObject var timer: TimerModel
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var agents: AgentHub
    @ObservedObject var usage: UsageModel
    @ObservedObject var awake: KeepAwake

    var body: some View {
        let m = IslandLayout.mode(state, model)
        let size = IslandLayout.size(m, state: state, model: model)
        let bottom = state.floating ? IslandLayout.floatRadius(m, state: state, size: size)
            : m == .notice && state.notice?.isScreenshot == true ? 22 : IslandLayout.bottomRadius(m)
        let shape = NotchShape(topRadius: IslandLayout.topRadius(m), bottomRadius: bottom, floating: state.floating)

        ZStack(alignment: .top) {
            background(shape)
            content(m)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay {
            // A hairline keeps the floating island crisp on a dark menu bar.
            if state.floating {
                shape.stroke(Color.white.opacity(m == .expanded ? 0.1 : 0.14), lineWidth: 0.5)
            }
        }
        .shadow(color: glow(m), radius: m == .expanded ? 18 : 14, y: m == .expanded ? 8 : 2)
        .padding(.top, state.floating ? IslandLayout.floatInset : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: m)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: model.hasPlayerContent)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: state.tab)
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: state.privacy)
        .environment(\.colorScheme, .dark)
        .tint(model.tint)
    }

    /// Solid black blends with the notch; without a notch, macOS 26 can use Liquid Glass.
    @ViewBuilder private func background(_ shape: NotchShape) -> some View {
        if state.floating && Prefs.liquidGlass, #available(macOS 26.0, *) {
            shape.fill(Color.black.opacity(0.35))
                .glassEffect(.regular.tint(Color.black.opacity(0.25)), in: shape)
        } else {
            shape.fill(Color.black)
        }
    }

    private func glow(_ m: IslandMode) -> Color {
        switch m {
        case .expanded: return .black.opacity(0.55)
        case .peek, .lyrics: return .black.opacity(0.3)
        case .activity: return .black.opacity(0.25)
        case .notice:
            switch state.notice {
            case .power(true, _, _): return Color.green.opacity(0.55)
            case .lowBattery: return Color.red.opacity(0.55)
            case .network(false, _): return Color.red.opacity(0.35)
            case .privacy(let camera, _): return (camera ? PrivacyColors.camera : PrivacyColors.mic).opacity(0.4)
            case .volume: return .white.opacity(0.1)
            case .screenshot: return .black.opacity(0.35)
            case .timerDone(_, _, let rest): return (rest ? ExtraColors.rest : ExtraColors.timer).opacity(0.5)
            case .meeting: return ExtraColors.green.opacity(0.45)
            case .download: return ExtraColors.download.opacity(0.4)
            case .color(_, let r, let g, let b): return Color(red: r, green: g, blue: b).opacity(0.55)
            case .agent(_, _, let waiting): return (waiting ? ExtraColors.waiting : ExtraColors.agent).opacity(0.5)
            default: return .white.opacity(0.18)
            }
        default: return .clear
        }
    }

    @ViewBuilder private func content(_ m: IslandMode) -> some View {
        let notch = state.notchSize
        switch m {
        case .idle:
            Color.clear
        case .privacy:
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    if state.privacy.camera {
                        Image(systemName: "video.fill").foregroundStyle(PrivacyColors.camera)
                    }
                    if state.privacy.mic {
                        Image(systemName: "mic.fill").foregroundStyle(PrivacyColors.mic)
                    }
                }
                .font(.system(size: 9.5, weight: .bold))
                Spacer(minLength: notch.width)
                PrivacyDots(status: state.privacy)
            }
            .padding(.horizontal, 10 + IslandLayout.topRadius(.privacy))
            .frame(height: notch.height)
            .transition(.opacity)
        case .live:
            LiveBar(model: model, notch: notch, privacy: state.privacy, showTitle: state.floating)
                .padding(.horizontal, IslandLayout.topRadius(.live))
                .transition(.opacity)
        case .activity:
            if let activity = state.activity {
                ActivityBar(activity: activity, notch: notch, showTitle: state.floating)
                    .padding(.horizontal, IslandLayout.topRadius(.activity))
                    .transition(.opacity)
            }
        case .lyrics:
            VStack(spacing: 0) {
                LiveBar(model: model, notch: notch, privacy: state.privacy)
                LyricLine(text: model.currentLyric ?? "", index: model.lyricIndex,
                          font: .system(size: 12.5, weight: .semibold), color: .white.opacity(0.92))
                    .padding(.horizontal, 18)
                    .frame(height: IslandLayout.lyricsStrip - 4)
            }
            .padding(.horizontal, IslandLayout.topRadius(.lyrics))
            .transition(.opacity)
        case .peek:
            VStack(spacing: 0) {
                LiveBar(model: model, notch: notch, privacy: state.privacy)
                Text(peekText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .padding(.horizontal, 16)
                    .frame(height: 30)
            }
            .padding(.horizontal, IslandLayout.topRadius(.peek))
            .transition(.opacity)
        case .notice:
            Group {
                switch state.notice {
                case .power(let plugged, let charging, let level):
                    PowerNoticeView(pluggedIn: plugged, charging: charging, level: level, notch: notch)
                case .device(let name, let symbol, let battery):
                    DeviceNoticeView(name: name, symbol: symbol, battery: battery, notch: notch)
                case .volume(let level, let muted):
                    VolumeNoticeView(level: level, muted: muted, notch: notch)
                case .lowBattery(let level):
                    LowBatteryNoticeView(level: level, minutes: power.minutesLeft, notch: notch)
                case .network(let connected, let label):
                    NetworkNoticeView(connected: connected, label: label, notch: notch)
                case .privacy(let camera, let app):
                    PrivacyNoticeView(camera: camera, app: app, notch: notch)
                case .screenshot(let url):
                    ScreenshotNoticeView(url: url, image: state.screenshotImage, notch: notch)
                case .timerDone(let title, let subtitle, let rest):
                    TimerDoneNoticeView(title: title, subtitle: subtitle, rest: rest, notch: notch)
                case .meeting(let title, let minutes):
                    MeetingNoticeView(title: title, minutes: minutes, notch: notch)
                case .download(let name):
                    DownloadNoticeView(name: name, notch: notch)
                case .color(let hex, let r, let g, let b):
                    ColorNoticeView(hex: hex, color: Color(red: r, green: g, blue: b), notch: notch)
                case .agent(let title, let project, let waiting):
                    AgentNoticeView(title: title, project: project, waiting: waiting, notch: notch)
                case nil:
                    Color.clear
                }
            }
            .padding(.horizontal, IslandLayout.topRadius(.notice))
            .transition(.opacity.animation(.easeOut(duration: 0.2).delay(0.08)))
        case .expanded:
            ExpandedView(model: model, power: power, state: state, shelf: shelf, mirror: mirror,
                         outputs: outputs, timer: timer, calendar: calendar, agents: agents, usage: usage,
                         awake: awake, notch: notch)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .top))
                        .animation(.spring(response: 0.4, dampingFraction: 0.8).delay(0.06)),
                    removal: .opacity.animation(.easeOut(duration: 0.1))
                ))
        }
    }

    private var peekText: String {
        guard let i = model.info else { return "" }
        return i.artist.isEmpty ? i.title : "\(i.title) · \(i.artist)"
    }
}

// MARK: - Collapsed "live activity"

private struct LiveBar: View {
    @ObservedObject var model: PlayerModel
    let notch: CGSize
    var privacy = PrivacyStatus()
    /// Without a notch the middle of the pill is visible, so the song title goes there.
    var showTitle = false

    var body: some View {
        let small = notch.height < 28
        HStack(spacing: 0) {
            ArtworkView(image: model.artwork, size: notch.height - (small ? 6 : 10), radius: small ? 4 : 6)
            if showTitle, let info = model.info {
                Text(info.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity)
            } else {
                Spacer(minLength: notch.width)
            }
            Equalizer(playing: model.isLive, color: model.tint, height: small ? 10 : 13)
                .frame(width: notch.height - (small ? 6 : 10))
            if privacy.any {
                PrivacyDots(status: privacy).padding(.leading, 6)
            }
        }
        .padding(.horizontal, 7)
        .frame(height: notch.height)
    }
}

// MARK: - Expanded

private struct ExpandedView: View {
    @ObservedObject var model: PlayerModel
    @ObservedObject var power: PowerMonitor
    @ObservedObject var state: IslandState
    @ObservedObject var shelf: ShelfModel
    @ObservedObject var mirror: MirrorModel
    @ObservedObject var outputs: OutputDevices
    @ObservedObject var timer: TimerModel
    @ObservedObject var calendar: CalendarModel
    @ObservedObject var agents: AgentHub
    @ObservedObject var usage: UsageModel
    @ObservedObject var awake: KeepAwake
    let notch: CGSize

    var body: some View {
        VStack(spacing: 0) {
            topRow
                .padding(.top, state.floating ? 6 : 0)
                .frame(height: IslandLayout.topRowHeight(state))
            if state.tab == .output {
                OutputPickerView(outputs: outputs) {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { state.tab = .media }
                }
                .transition(.opacity)
            } else if state.tab == .screenshot, let url = state.screenshot {
                ScreenshotPageView(url: url, image: state.screenshotImage, shelf: shelf) {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { state.tab = .media }
                }
                .transition(.opacity)
            } else if state.tab == .mirror {
                MirrorView(mirror: mirror)
                    .transition(.opacity)
            } else if state.tab == .shelf {
                ShelfView(shelf: shelf, dropping: state.dropping)
                    .transition(.opacity)
            } else if state.tab == .timer {
                TimerPageView(timer: timer)
                    .transition(.opacity)
            } else if state.tab == .calendar {
                CalendarPageView(calendar: calendar)
                    .transition(.opacity)
            } else if state.tab == .ai {
                AIPageView(hub: agents, usage: usage, awake: awake) { state.connectAgents?() }
                    .transition(.opacity)
            } else if model.needsAutomationPermission {
                MessageView(
                    icon: "lock.shield",
                    text: "\(model.kind?.displayName ?? "Oynatıcı") kontrolü için Otomasyon izni gerekli.",
                    button: "Ayarları Aç", action: model.openAutomationSettings)
            } else if let info = model.info {
                player(info)
            } else {
                IdleView(model: model, power: power)
            }
        }
        .padding(.horizontal, 26)
    }

    // Items beside the physical notch.
    private var hasTabs: Bool { Prefs.shelf || Prefs.calendar || Prefs.timer || Prefs.aiTab }
    private var tabCount: Int { 1 + [Prefs.shelf, Prefs.calendar, Prefs.timer, Prefs.aiTab].filter { $0 }.count }

    private var topRow: some View {
        HStack(spacing: 2) {
            if hasTabs {
                tabButton(.media, help: "Müzik") {
                    if let icon = model.kind?.icon {
                        Image(nsImage: icon).resizable().frame(width: 15, height: 15)
                    } else {
                        Image(systemName: "music.note").font(.system(size: 11, weight: .semibold))
                    }
                }
                if Prefs.shelf {
                    tabButton(.shelf, help: "Dosya rafı") {
                        Image(systemName: shelf.items.isEmpty ? "tray" : "tray.full.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .overlay(alignment: .topTrailing) {
                                if !shelf.items.isEmpty {
                                    Text("\(shelf.items.count)")
                                        .font(.system(size: 7.5, weight: .bold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 3)
                                        .frame(minWidth: 11, minHeight: 11)
                                        .background(Capsule().fill(.white))
                                        .offset(x: 6, y: -5)
                                }
                            }
                    }
                }
                if Prefs.calendar {
                    tabButton(.calendar, help: "Takvim") {
                        Image(systemName: "calendar").font(.system(size: 11, weight: .semibold))
                    }
                }
                if Prefs.timer {
                    tabButton(.timer, help: "Zamanlayıcı") {
                        Image(systemName: "timer")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(timer.isActive ? ExtraColors.timer : .white)
                    }
                }
                if Prefs.aiTab {
                    tabButton(.ai, help: "Yapay zekâ: ajanlar ve araçlar") {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(agents.approvals.isEmpty ? (agents.anyRunning ? ExtraColors.agent : .white) : ExtraColors.waiting)
                    }
                }
            } else if let icon = model.kind?.icon {
                Image(nsImage: icon).resizable().frame(width: 15, height: 15)
            }
            if power.hasBattery && tabCount >= 5 {
                // Five tabs leave no room for the percentage; it shows on hover.
                BatteryIcon(level: Double(power.level), charging: power.isCharging || power.onAC, width: 20)
                    .help("%\(power.level)" + (power.estimateText.map { " · \($0)" } ?? ""))
                    .padding(.leading, 4)
            } else if power.hasBattery {
                BatteryBadge(level: power.level, charging: power.isCharging || power.onAC,
                             minutes: power.minutesLeft, estimate: power.estimateText)
                    .fixedSize()
                    .padding(.leading, 2)
            }
            Spacer(minLength: notch.width + 8)
            if state.privacy.any {
                PrivacyDots(status: state.privacy)
            }
            if Prefs.colorPicker { colorButton }
            outputButton
            if model.info != nil && state.tab == .media {
                ScrubBar(value: model.volume, range: 0...100, tint: .white,
                         onChanged: { model.isChangingVolume = true; model.setVolume($0) },
                         onEnded: { model.setVolume($0); model.isChangingVolume = false })
                    .frame(width: 50)
            }
            mirrorButton
        }
    }

    /// Screen color picker: the hex code of the picked color is copied.
    private var colorButton: some View {
        Button { state.pickColor?() } label: {
            Image(systemName: "eyedropper")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 20, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Renk seçici: ekrandan bir renk al, kodu kopyalansın")
    }

    /// Shows the current audio output; opens the device list.
    private var outputButton: some View {
        let on = state.tab == .output
        return Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { state.tab = on ? .media : .output }
        } label: {
            Image(systemName: outputs.currentDevice?.symbol ?? "speaker.wave.2.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(on ? 1 : 0.6))
                .frame(width: 20, height: 22)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(on ? 0.14 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Ses çıkışı: \(outputs.currentDevice?.name ?? "—")")
    }

    /// Opens the camera mirror; the camera starts only from this click.
    private var mirrorButton: some View {
        let on = state.tab == .mirror
        return Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                if on {
                    state.tab = .media
                } else {
                    state.tab = .mirror
                    mirror.start()
                }
            }
        } label: {
            Image(systemName: on ? "camera.fill" : "camera")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(on ? PrivacyColors.camera : .white.opacity(0.6))
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(on ? 0.14 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "Aynayı kapat" : "Ayna: kamerayı aç")
    }

    private func tabButton<Label: View>(_ tab: IslandTab, help: String, @ViewBuilder label: () -> Label) -> some View {
        Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { state.tab = tab }
        } label: {
            label()
                .foregroundStyle(.white.opacity(state.tab == tab ? 1 : 0.5))
                .opacity(state.tab == tab ? 1 : 0.6)
                .frame(width: 21, height: 22)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(state.tab == tab ? 0.14 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func player(_ info: NowPlaying) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button(action: { model.open() }) {
                    ArtworkView(image: model.artwork, size: 58, radius: 11)
                        .shadow(color: model.tint.opacity(0.25), radius: 10)
                }
                .buttonStyle(.plain)
                .help("\(model.kind?.displayName ?? "") uygulamasını aç")

                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title.isEmpty ? "Bilinmeyen parça" : info.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(info.artist)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                    if let lyric = model.currentLyric {
                        LyricLine(text: lyric, index: model.lyricIndex,
                                  font: .system(size: 11.5, weight: .medium), color: model.tint,
                                  alignment: .leading)
                            .frame(height: 16)
                    }
                }
                Spacer(minLength: 8)
                Equalizer(playing: info.isPlaying, color: model.tint, height: 18)
            }

            HStack(spacing: 8) {
                Text(timeString(model.position)).frame(width: 38, alignment: .trailing)
                ScrubBar(value: min(model.position, max(info.duration, 1)), range: 0...max(info.duration, 1),
                         tint: .white,
                         onChanged: { model.isScrubbing = true; model.position = $0 },
                         onEnded: { model.isScrubbing = false; model.seek(to: $0) })
                Text("-" + timeString(max(0, info.duration - model.position))).frame(width: 42, alignment: .leading)
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))

            HStack(spacing: 0) {
                control("shuffle", help: "Karıştır", active: info.shuffle, action: model.toggleShuffle)
                control("gobackward.15", help: "15 sn geri") { model.skip(by: -15) }
                control("backward.fill", help: "Önceki", size: 18, action: model.previous)
                Button(action: model.playPause) {
                    Image(systemName: info.isPlaying ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(IconButtonStyle(size: 26, box: 44))
                .help(info.isPlaying ? "Duraklat" : "Oynat")
                .frame(maxWidth: .infinity)
                control("forward.fill", help: "Sonraki", size: 18, action: model.next)
                control("goforward.15", help: "15 sn ileri") { model.skip(by: 15) }
                control("repeat", help: "Tekrarla", active: info.repeatOn, action: model.toggleRepeat)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    private func control(_ symbol: String, help: String, size: CGFloat = 14, active: Bool? = nil,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(IconButtonStyle(size: size, box: 32, active: active, tint: model.tint))
            .help(help)
            .frame(maxWidth: .infinity)
    }
}

/// Shown when nothing is loaded: clock, date and quick launchers.
private struct IdleView: View {
    @ObservedObject var model: PlayerModel
    @ObservedObject var power: PowerMonitor

    var body: some View {
        HStack(alignment: .center) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.date, format: .dateTime.hour().minute())
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    HStack(spacing: 8) {
                        Text(ctx.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        if let estimate = power.estimateText {
                            Label(estimate, systemImage: power.isCharging ? "bolt.fill" : "battery.75percent")
                                .labelStyle(EstimateLabelStyle(charging: power.isCharging))
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text(model.errorText ?? (model.kind == nil ? "Çalan bir şey yok" : "Şarkı seçilmedi"))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    ForEach(PlayerKind.allCases.filter { $0.isEnabled }, id: \.self) { k in
                        Button(action: { model.open(k) }) {
                            if let icon = k.icon {
                                Image(nsImage: icon).resizable().frame(width: 30, height: 30)
                            }
                        }
                        .buttonStyle(.plain)
                        .help("\(k.displayName) uygulamasını aç")
                    }
                }
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 14)
    }
}

private struct EstimateLabelStyle: LabelStyle {
    let charging: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(charging ? Color(red: 0.2, green: 0.86, blue: 0.4) : .white.opacity(0.55))
            configuration.title
        }
    }
}

// MARK: - Building blocks

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.white.opacity(0.1))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.42))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct Equalizer: View {
    let playing: Bool
    let color: Color
    let height: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let phase = t * (3.2 + Double(i) * 1.35) + Double(i) * 1.7
                    let level = playing ? 0.3 + 0.7 * abs(sin(phase) * cos(phase * 0.43)) : 0.22
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: max(3, height * level))
                }
            }
            .frame(height: height)
            .animation(.linear(duration: 0.05), value: playing)
        }
    }
}

struct ScrubBar: View {
    let value: Double
    let range: ClosedRange<Double>
    let tint: Color
    let onChanged: (Double) -> Void
    let onEnded: (Double) -> Void

    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let span = range.upperBound - range.lowerBound
            let fraction = span > 0 ? min(max((value - range.lowerBound) / span, 0), 1) : 0
            let barHeight: CGFloat = (hovering || dragging) ? 7 : 4
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.2))
                Capsule().fill(tint).frame(width: max(barHeight, width * CGFloat(fraction)))
            }
            .frame(height: barHeight)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        dragging = true
                        onChanged(valueAt(g.location.x, width))
                    }
                    .onEnded { g in
                        dragging = false
                        onEnded(valueAt(g.location.x, width))
                    }
            )
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering || dragging)
        }
        .frame(height: 16)
    }

    private func valueAt(_ x: CGFloat, _ width: CGFloat) -> Double {
        let f = Double(min(max(x / max(width, 1), 0), 1))
        return range.lowerBound + f * (range.upperBound - range.lowerBound)
    }
}

private struct MessageView: View {
    let icon: String
    let text: String
    let button: String?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 22)).foregroundStyle(.white.opacity(0.6))
            Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
            Spacer(minLength: 0)
            if let button { Button(button, action: action).controlSize(.small) }
        }
        .frame(maxHeight: .infinity)
        .padding(.bottom, 10)
    }
}

struct IconButtonStyle: ButtonStyle {
    var size: CGFloat
    var box: CGFloat
    var active: Bool? = nil
    var tint: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        IconButtonBody(configuration: configuration, size: size, box: box, active: active, tint: tint)
    }
}

private struct IconButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let size: CGFloat
    let box: CGFloat
    let active: Bool?
    let tint: Color
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: box, height: box)
            .background(Circle().fill(Color.white.opacity(hovering ? 0.12 : 0)))
            .overlay(alignment: .bottom) {
                if active == true {
                    Circle().fill(tint).frame(width: 4, height: 4).offset(y: -1)
                }
            }
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: hovering)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }

    private var color: Color {
        if active == true { return tint }
        if active == false { return .white.opacity(hovering ? 0.9 : 0.5) }
        return .white.opacity(hovering ? 1 : 0.9)
    }
}

func timeString(_ t: Double) -> String {
    let s = Int(max(0, t.isFinite ? t : 0))
    if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
    return String(format: "%d:%02d", s / 60, s % 60)
}
