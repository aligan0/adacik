import SwiftUI

enum ExtraColors {
    static let timer = Color(red: 1.0, green: 0.62, blue: 0.2)
    static let rest = Color(red: 0.35, green: 0.85, blue: 0.95)
    static let download = Color(red: 0.3, green: 0.6, blue: 1.0)
    static let green = Color(red: 0.2, green: 0.86, blue: 0.4)
}

/// Small progress ring with a symbol in the middle.
struct ProgressRing: View {
    let fraction: Double?
    let color: Color
    let symbol: String
    var size: CGFloat = 18

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: 2)
            if let fraction {
                Circle()
                    .trim(from: 0, to: max(0.02, fraction))
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.4), value: fraction)
            } else {
                // Unknown size: a short arc that keeps turning.
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: RenderMode.snapshot)) { ctx in
                    Circle()
                        .trim(from: 0, to: 0.28)
                        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(ctx.date.timeIntervalSinceReferenceDate * 360))
                }
            }
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Collapsed island: timer / download

struct ActivityBar: View {
    let activity: IslandActivity
    let notch: CGSize
    var showTitle = false

    var body: some View {
        let small = notch.height < 28
        HStack(spacing: 0) {
            ring.frame(width: notch.height - (small ? 6 : 10))
            if showTitle {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity)
            } else {
                Spacer(minLength: notch.width)
            }
            Text(value)
                .font(.system(size: small ? 10.5 : 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .fixedSize()
                .contentTransition(.numericText(countsDown: true))
        }
        .padding(.horizontal, 9)
        .frame(height: notch.height)
    }

    @ViewBuilder private var ring: some View {
        let small = notch.height < 28
        switch activity {
        case .timer(_, let fraction, _, let paused, let rest):
            ProgressRing(fraction: 1 - fraction, color: rest ? ExtraColors.rest : ExtraColors.timer,
                         symbol: paused ? "pause.fill" : (rest ? "cup.and.saucer.fill" : "timer"),
                         size: small ? 15 : 18)
        case .download(_, let fraction):
            ProgressRing(fraction: fraction, color: ExtraColors.download, symbol: "arrow.down", size: small ? 15 : 18)
        case .agent(_, let waiting, _):
            ProgressRing(fraction: waiting ? 1 : nil, color: waiting ? ExtraColors.waiting : ExtraColors.agent,
                         symbol: waiting ? "hand.raised.fill" : "sparkles", size: small ? 15 : 18)
        }
    }

    private var color: Color {
        switch activity {
        case .timer(_, _, _, let paused, let rest): return paused ? .white.opacity(0.5) : (rest ? ExtraColors.rest : ExtraColors.timer)
        case .download: return ExtraColors.download
        case .agent(_, let waiting, _): return waiting ? ExtraColors.waiting : ExtraColors.agent
        }
    }

    private var value: String {
        switch activity {
        case .timer(let remaining, _, _, _, _): return timeString(Double(remaining))
        case .download(_, let fraction): return fraction.map { "%\(Int(($0 * 100).rounded(.down)))" } ?? "…"
        case .agent(_, let waiting, let elapsed): return waiting ? "Onay?" : timeString(Double(elapsed))
        }
    }

    private var title: String {
        switch activity {
        case .timer(_, _, let label, let paused, _): return paused ? "\(label) · duraklatıldı" : label
        case .download(let name, _): return name
        case .agent(let project, let waiting, _): return waiting ? "\(project) · onay bekliyor" : project
        }
    }
}

// MARK: - Expanded: timer page

struct TimerPageView: View {
    @ObservedObject var timer: TimerModel

    private let presets: [Double] = [1, 3, 5, 10, 15, 30]

    var body: some View {
        Group {
            if timer.isActive { running } else { picker }
        }
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    private var tint: Color { timer.phase == .rest ? ExtraColors.rest : ExtraColors.timer }

    private var running: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(tint.opacity(0.2), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: max(0.005, 1 - timer.fraction))
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.5), value: timer.fraction)
                Image(systemName: timer.phase == .rest ? "cup.and.saucer.fill" : (timer.phase == .focus ? "brain.head.profile" : "timer"))
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 64, height: 64)

            VStack(alignment: .leading, spacing: 2) {
                Text(timer.label + (timer.isPaused ? " · duraklatıldı" : ""))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                Text(timeString(timer.remaining.rounded(.up)))
                    .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(countsDown: true))
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                small("+1 dk", help: "1 dakika ekle") { timer.add(minutes: 1) }
                Button(action: { timer.isPaused ? timer.resume() : timer.pause() }) {
                    Image(systemName: timer.isPaused ? "play.fill" : "pause.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(IconButtonStyle(size: 18, box: 38))
                .help(timer.isPaused ? "Devam et" : "Duraklat")
                Button(action: timer.stop) { Image(systemName: "xmark") }
                    .buttonStyle(IconButtonStyle(size: 14, box: 32))
                    .help("Durdur")
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Zamanlayıcı")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                Spacer()
            }
            HStack(spacing: 6) {
                ForEach(presets, id: \.self) { m in
                    Button { timer.start(minutes: m) } label: {
                        VStack(spacing: 0) {
                            Text("\(Int(m))").font(.system(size: 17, weight: .semibold, design: .rounded))
                            Text("dk").font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                    }
                    .buttonStyle(TileButtonStyle())
                    .help("\(Int(m)) dakikalık zamanlayıcı başlat")
                }
            }
            Button(action: timer.startPomodoro) {
                HStack(spacing: 8) {
                    Image(systemName: "brain.head.profile").foregroundStyle(ExtraColors.timer)
                    Text("Pomodoro").font(.system(size: 12.5, weight: .semibold))
                    Text("\(Prefs.focusMinutes) dk odak, \(Prefs.breakMinutes) dk mola")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.5))
                    Spacer()
                    Image(systemName: "play.fill").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
            }
            .buttonStyle(TileButtonStyle())
        }
    }

    private func small(_ title: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 9)
                .frame(height: 26)
        }
        .buttonStyle(TileButtonStyle())
        .help(help)
    }
}

struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TileBody(configuration: configuration)
    }

    private struct TileBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        var body: some View {
            configuration.label
                .foregroundStyle(.white)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(hovering ? 0.16 : 0.09)))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

// MARK: - Expanded: calendar page

struct CalendarPageView: View {
    @ObservedObject var calendar: CalendarModel

    var body: some View {
        Group {
            switch calendar.access {
            case .notAsked:
                prompt(text: "Bugünün etkinliklerini ve yaklaşan toplantıları görmek için takvim erişimi ver. Etkinlikler Mac'ten çıkmaz.",
                       button: "Erişim ver", action: calendar.requestAccess)
            case .denied:
                prompt(text: "Takvim erişimi kapalı. Sistem Ayarları'ndan Adacık'a izin verebilirsin.",
                       button: "Ayarları Aç", action: calendar.openPrivacySettings)
            case .granted:
                list
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    private func prompt(text: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar").font(.system(size: 22)).foregroundStyle(.white.opacity(0.6))
            Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(button, action: action).controlSize(.small)
        }
        .frame(maxHeight: .infinity)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                Spacer()
                Button(action: calendar.openCalendarApp) {
                    Text("Takvim'i aç").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
            if calendar.events.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle").foregroundStyle(ExtraColors.green)
                    Text("Bugün başka etkinlik yok").foregroundStyle(.white.opacity(0.7))
                }
                .font(.system(size: 12.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if calendar.events.count <= 3 {
                VStack(spacing: 2) {
                    ForEach(calendar.events) { e in row(e) }
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(calendar.events) { e in row(e) }
                    }
                }
            }
        }
    }

    private func row(_ e: CalendarModel.Event) -> some View {
        let now = Date()
        let ongoing = !e.allDay && e.start <= now
        return HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 1.5).fill(e.color).frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(e.allDay ? "Tüm gün" : "\(e.start.formatted(date: .omitted, time: .shortened)) – \(e.end.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer(minLength: 6)
            if ongoing {
                Text("Şimdi").font(.system(size: 10, weight: .bold)).foregroundStyle(ExtraColors.green)
            } else if !e.allDay {
                Text(relative(e.start, now)).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.55))
            }
            if e.link != nil {
                Button { calendar.join(e) } label: {
                    Label("Katıl", systemImage: "video.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background(Capsule().fill(ExtraColors.green))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .help("Toplantı bağlantısını aç")
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 34)
    }

    private func relative(_ date: Date, _ now: Date) -> String {
        let m = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        if m < 60 { return "\(m) dk sonra" }
        return m % 60 == 0 ? "\(m / 60) sa sonra" : "\(m / 60) sa \(m % 60) dk sonra"
    }
}

// MARK: - Notices

struct TimerDoneNoticeView: View {
    let title: String
    let subtitle: String
    let rest: Bool
    let notch: CGSize
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: rest ? "cup.and.saucer.fill" : "bell.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(rest ? ExtraColors.rest : ExtraColors.timer)
                    .symbolEffect(.bounce, options: .repeat(3), value: appeared)
                Text(title)
                    .fixedSize()
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Spacer(minLength: notch.width + 8)
            Text(subtitle)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .frame(maxWidth: 100, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: notch.height)
        .onAppear { appeared = true }
    }
}

struct MeetingNoticeView: View {
    let title: String
    let minutes: Int
    let notch: CGSize
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ExtraColors.green)
                    .symbolEffect(.bounce, value: appeared)
                Text("\(minutes) dk sonra")
                    .fixedSize()
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Spacer(minLength: notch.width + 8)
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 100, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: notch.height)
        .onAppear { appeared = true }
    }
}

struct DownloadNoticeView: View {
    let name: String
    let notch: CGSize
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ExtraColors.download)
                    .symbolEffect(.bounce, value: appeared)
                Text("İndirildi")
                    .fixedSize()
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Spacer(minLength: notch.width + 8)
            Text(name)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 100, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: notch.height)
        .onAppear { appeared = true }
    }
}

struct ColorNoticeView: View {
    let hex: String
    let color: Color
    let notch: CGSize

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Circle().fill(color)
                    .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                    .frame(width: 14, height: 14)
                Text(hex)
                    .fixedSize()
                    .font(.system(size: 12, weight: .semibold).monospaced())
                    .foregroundStyle(.white)
            }
            Spacer(minLength: notch.width + 8)
            Text("Kopyalandı")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: 100, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: notch.height)
    }
}
