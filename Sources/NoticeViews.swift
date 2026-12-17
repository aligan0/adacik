import SwiftUI

// MARK: - Lyrics

/// One lyric line; a new line slides up from below while the old one leaves upward.
struct LyricLine: View {
    let text: String
    let index: Int?
    let font: Font
    let color: Color
    var alignment: Alignment = .center

    var body: some View {
        ZStack(alignment: alignment) {
            Text(text)
                .font(font)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: alignment)
                .id(index ?? -1)
                .transition(.asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal: .move(edge: .top).combined(with: .opacity)))
        }
        .clipped()
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: index)
    }
}

// MARK: - Battery

struct BatteryIcon: View {
    /// 0...100
    let level: Double
    let charging: Bool
    var width: CGFloat = 22

    private var fill: Color {
        if charging { return Color(red: 0.2, green: 0.86, blue: 0.4) }
        return level <= 20 ? Color(red: 1, green: 0.27, blue: 0.23) : .white
    }

    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                RoundedRectangle(cornerRadius: width * 0.08, style: .continuous)
                    .fill(fill)
                    .frame(width: max(1.5, (width - 4) * CGFloat(min(max(level, 0), 100)) / 100))
                    .padding(2)
            }
            .frame(width: width, height: width * 0.5)
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.white.opacity(0.45))
                .frame(width: 1.5, height: width * 0.2)
        }
        .overlay {
            if charging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: width * 0.38, weight: .heavy))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 1)
                    .offset(x: -1)
            }
        }
    }
}

struct BatteryBadge: View {
    let level: Int
    let charging: Bool
    var minutes: Int? = nil
    var estimate: String? = nil

    @State private var hovering = false

    /// "1:05" style; shown in place of the percentage while hovering.
    private var short: String? {
        guard let m = minutes else { return nil }
        return String(format: "%d:%02d", m / 60, m % 60)
    }

    var body: some View {
        HStack(spacing: 4) {
            Group {
                if hovering, let short {
                    Text(short)
                } else {
                    Text("%\(level)")
                }
            }
            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.7))
            .contentTransition(.numericText())
            BatteryIcon(level: Double(level), charging: charging, width: 20)
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.2)) { hovering = h } }
        .help(estimate ?? (charging ? "Şarj oluyor" : "Pil"))
    }
}

struct BatteryRing: View {
    let fraction: Double
    let color: Color
    var size: CGFloat = 18

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.15), lineWidth: 2.6)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Charging notice

struct PowerNoticeView: View {
    let pluggedIn: Bool
    let charging: Bool
    let level: Int
    let notch: CGSize

    @State private var shownLevel: Double = 0
    @State private var bounce = 0

    private let green = Color(red: 0.2, green: 0.86, blue: 0.4)

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: pluggedIn ? "bolt.fill" : "powerplug")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(pluggedIn ? green : .white.opacity(0.8))
                    .symbolEffect(.bounce, value: bounce)
                    .symbolEffect(.pulse, options: .repeating, isActive: charging)
                Text(pluggedIn ? (charging ? "Şarj oluyor" : "Güç bağlı") : "Pil gücü")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            Spacer(minLength: notch.width + 8)
            HStack(spacing: 6) {
                Text("%\(level)")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(pluggedIn ? green : (level <= 20 ? .red : .white))
                BatteryIcon(level: shownLevel, charging: pluggedIn, width: 24)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: notch.height)
        .onAppear {
            guard !RenderMode.snapshot else { shownLevel = Double(level); return }
            withAnimation(.easeOut(duration: 1.0).delay(0.2)) { shownLevel = Double(level) }
            bounce += 1
        }
    }
}

// MARK: - AirPods / Bluetooth headphones notice

struct DeviceNoticeView: View {
    let name: String
    let symbol: String
    let battery: [BatteryPart]
    let notch: CGSize

    @State private var appeared = false
    @State private var ring: Double = 0

    private var summary: Int? {
        let buds = battery.filter { $0.label == "Sol" || $0.label == "Sağ" || $0.label == "Pil" }
        if let low = buds.map(\.level).min() { return low }
        return battery.first?.level
    }

    private var ringColor: Color {
        guard let s = summary else { return .white }
        return s <= 20 ? Color(red: 1, green: 0.27, blue: 0.23) : Color(red: 0.2, green: 0.86, blue: 0.4)
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .scaleEffect(appeared ? 1 : 0.3)
                    .rotationEffect(.degrees(appeared ? 0 : -30))
                    .opacity(appeared ? 1 : 0)
                Text(DeviceInfo.shortName(name))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            Spacer(minLength: notch.width + 8)
            if let s = summary {
                HStack(spacing: 6) {
                    Text("%\(s)")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(ringColor)
                    BatteryRing(fraction: ring, color: ringColor)
                }
                .help(battery.map { "\($0.label) %\($0.level)" }.joined(separator: " · "))
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
            } else {
                Text("Bağlandı")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: notch.height)
        .onAppear {
            if RenderMode.snapshot {
                appeared = true
                ring = Double(summary ?? 0) / 100
                return
            }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.55).delay(0.1)) { appeared = true }
            fillRing()
        }
        .onChange(of: battery) { _, _ in fillRing() }
    }

    private func fillRing() {
        guard let s = summary else { return }
        withAnimation(.easeOut(duration: 1.0).delay(0.15)) { ring = Double(s) / 100 }
    }
}

// MARK: - Volume

struct VolumeNoticeView: View {
    let level: Float
    let muted: Bool
    let notch: CGSize

    private var shown: Double { muted ? 0 : Double(level) }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: shown)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 22)
                Text(muted ? "Sessiz" : "%\(Int((shown * 100).rounded()))")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .contentTransition(.numericText(value: shown))
            }
            Spacer(minLength: notch.width + 8)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2))
                    Capsule().fill(muted ? Color.white.opacity(0.35) : .white)
                        .frame(width: max(6, geo.size.width * shown))
                }
            }
            .frame(width: 84, height: 6)
        }
        .padding(.horizontal, 12)
        .frame(height: notch.height)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: shown)
        .animation(.easeOut(duration: 0.2), value: muted)
    }
}

// MARK: - Low battery

struct LowBatteryNoticeView: View {
    let level: Int
    var minutes: Int? = nil
    let notch: CGSize

    @State private var shake = false
    private let red = Color(red: 1, green: 0.27, blue: 0.23)

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                BatteryIcon(level: Double(level), charging: false, width: 24)
                    .rotationEffect(.degrees(shake ? 0 : -9))
                    .animation(RenderMode.snapshot ? nil :
                        .spring(response: 0.12, dampingFraction: 0.15).repeatCount(5, autoreverses: true), value: shake)
                Text("Pil azaldı")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            Spacer(minLength: notch.width + 8)
            HStack(spacing: 6) {
                if let minutes {
                    Text(PowerMonitor.duration(minutes))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize()
                }
                Text("%\(level)")
                    .font(.system(size: 13, weight: .bold).monospacedDigit())
                    .foregroundStyle(red)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: notch.height)
        .onAppear { shake = true }
    }
}

// MARK: - Network

struct NetworkNoticeView: View {
    let connected: Bool
    let label: String
    let notch: CGSize

    @State private var appeared = false
    private let green = Color(red: 0.2, green: 0.86, blue: 0.4)
    private let red = Color(red: 1, green: 0.27, blue: 0.23)

    private var symbol: String {
        if label == "Ethernet" { return connected ? "network" : "network.slash" }
        return connected ? "wifi" : "wifi.slash"
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(connected ? green : red)
                    .symbolEffect(.variableColor.iterative.dimInactiveLayers, options: .repeat(2),
                                  isActive: connected && appeared && !RenderMode.snapshot)
                    .symbolEffect(.bounce, value: appeared)
                Text(connected ? "Bağlandı" : "Bağlantı yok")
                    .fixedSize()
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            Spacer(minLength: notch.width + 8)
            Text(connected ? label : "Çevrim dışı")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 96, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: notch.height)
        .onAppear { appeared = true }
    }
}

// MARK: - Camera / microphone

enum PrivacyColors {
    static let camera = Color(red: 0.2, green: 0.86, blue: 0.4)
    static let mic = Color(red: 1, green: 0.62, blue: 0.04)
}

struct PrivacyNoticeView: View {
    let camera: Bool
    let app: String?
    let notch: CGSize

    @State private var appeared = false
    private var color: Color { camera ? PrivacyColors.camera : PrivacyColors.mic }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: camera ? "video.fill" : "mic.fill")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(color))
                    .scaleEffect(appeared ? 1 : 0.4)
                Text(camera ? "Kamera" : "Mikrofon")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            Spacer(minLength: notch.width + 8)
            HStack(spacing: 6) {
                if let app {
                    Text(app)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .frame(maxWidth: 76, alignment: .trailing)
                }
                PrivacyDot(color: color)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: notch.height)
        .onAppear {
            if RenderMode.snapshot { appeared = true; return }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.5).delay(0.08)) { appeared = true }
        }
    }
}

/// The small green / orange "in use" dot, gently breathing.
struct PrivacyDot: View {
    let color: Color
    var size: CGFloat = 7
    @State private var glow = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: color.opacity(glow ? 0.9 : 0.3), radius: glow ? 4 : 1)
            .onAppear {
                guard !RenderMode.snapshot else { return }
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { glow = true }
            }
    }
}

/// Dots for whatever is in use: camera (green) and/or microphone (orange).
struct PrivacyDots: View {
    let status: PrivacyStatus

    var body: some View {
        HStack(spacing: 3) {
            if status.camera { PrivacyDot(color: PrivacyColors.camera, size: 6) }
            if status.mic { PrivacyDot(color: PrivacyColors.mic, size: 6) }
        }
        .help([status.camera ? "Kamera kullanımda" : nil,
               status.mic ? "Mikrofon kullanımda" + (status.micApp.map { " (\($0))" } ?? "") : nil]
            .compactMap { $0 }.joined(separator: " · "))
        .transition(.scale.combined(with: .opacity))
    }
}
