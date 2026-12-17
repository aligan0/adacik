import AppKit
import SwiftUI

extension ExtraColors {
    static let agent = Color(red: 0.72, green: 0.55, blue: 1.0)
    static let waiting = Color(red: 1.0, green: 0.7, blue: 0.25)
}

/// "3 dk 12 sn" / "1 sa 4 dk"
func elapsedText(_ seconds: Int) -> String {
    if seconds < 60 { return "\(seconds) sn" }
    if seconds < 3600 { return "\(seconds / 60) dk \(seconds % 60) sn" }
    return "\(seconds / 3600) sa \((seconds % 3600) / 60) dk"
}

// MARK: - Expanded: AI page

struct AIPageView: View {
    @ObservedObject var hub: AgentHub
    @ObservedObject var usage: UsageModel
    @ObservedObject var awake: KeepAwake
    let connect: () -> Void

    enum Section { case agents, tools }
    @State private var section: Section = .agents

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if section == .agents {
                if let approval = hub.approvals.first {
                    ApprovalCard(approval: approval, now: hub.now, hub: hub)
                } else {
                    sessionList
                }
            } else {
                ClipboardAIView()
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private var header: some View {
        HStack(spacing: 6) {
            segment("Ajanlar", .agents)
            segment("Araçlar", .tools)
            Spacer()
            if usage.available && Prefs.aiUsage {
                Text("Bugün \(usage.today.replies) yanıt · \(UsageModel.compact(usage.today.total)) token")
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.5))
                    .help("Claude Code'un bu Mac'teki kayıtlarından sayılır. Giriş \(UsageModel.compact(usage.today.input)), çıktı \(UsageModel.compact(usage.today.output)), önbellek \(UsageModel.compact(usage.today.cacheRead + usage.today.cacheWrite)).")
            }
            Button { awake.manual.toggle() } label: {
                Image(systemName: awake.active ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(awake.active ? ExtraColors.waiting : .white.opacity(0.55))
                    .frame(width: 24, height: 20)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(awake.manual ? 0.14 : 0)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(awake.manual ? "Uyanık kal: açık (kapatmak için tıkla)"
                  : awake.active ? "Ajan çalıştığı için Mac uyanık tutuluyor" : "Uyanık kal: Mac uykuya geçmesin")
        }
    }

    private func segment(_ title: String, _ s: Section) -> some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { section = s } } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(section == s ? 1 : 0.5))
                .padding(.horizontal, 9)
                .frame(height: 20)
                .background(Capsule().fill(Color.white.opacity(section == s ? 0.14 : 0)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var sessionList: some View {
        if !AgentHooks.isInstalled && hub.sessions.isEmpty {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").font(.system(size: 22)).foregroundStyle(ExtraColors.agent)
                Text("Claude Code çalışırken durumu burada gör, bitince haber al, izinleri adadan ver.")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Ayarlar…", action: connect).controlSize(.small)
                    .help("Bağlantı yalnızca Ayarlar penceresinden kurulur")
            }
            .frame(maxHeight: .infinity)
        } else if hub.sessions.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(ExtraColors.agent)
                Text("Çalışan bir ajan yok. Claude Code'u başlatınca burada görünür.")
                    .foregroundStyle(.white.opacity(0.6))
            }
            .font(.system(size: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 2) {
                ForEach(hub.sessions.suffix(3)) { s in row(s) }
            }
            Spacer(minLength: 0)
        }
    }

    private func row(_ s: AgentHub.Session) -> some View {
        HStack(spacing: 9) {
            StatusDot(state: s.state)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(s.project).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(s.agent).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.4))
                }
                Text(s.detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 6)
            if s.state == .running {
                Text(elapsedText(Int(hub.now.timeIntervalSince(s.startedAt))))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(ExtraColors.agent)
            }
            Button { AgentHub.bringToFront(pid: s.pid) } label: {
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Ajanın çalıştığı pencereye git")
        }
        .padding(.horizontal, 6)
        .frame(height: 34)
    }
}

struct StatusDot: View {
    let state: AgentHub.State
    var body: some View {
        let color: Color = switch state {
        case .running: ExtraColors.agent
        case .waiting: ExtraColors.waiting
        case .done: ExtraColors.green
        case .idle: .white.opacity(0.35)
        }
        Circle().fill(color).frame(width: 8, height: 8)
            .overlay {
                if state == .running || state == .waiting {
                    Circle().stroke(color.opacity(0.5), lineWidth: 2).scaleEffect(1.8)
                        .opacity(RenderMode.snapshot ? 0.6 : 0.8)
                }
            }
    }
}

private struct ApprovalCard: View {
    let approval: AgentHub.Approval
    let now: Date
    @ObservedObject var hub: AgentHub
    /// The buttons wait a moment after the card appears, so a click meant for something else can't approve.
    @State private var armed = RenderMode.snapshot

    var body: some View {
        let left = max(0, Int(approval.deadline.timeIntervalSince(now).rounded(.up)))
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ExtraColors.waiting)
                .frame(width: 36, height: 36)
                .background(Circle().fill(ExtraColors.waiting.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(approval.agent) izin istiyor · \(approval.project)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                command
                    .help(approval.summary)
                Button { hub.answer(approval, allow: nil) } label: {
                    Text("İzin için basılı tut · Terminalde yanıtla · \(left) sn")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 6)
            VStack(spacing: 6) {
                HoldToApprove(enabled: armed) { hub.answer(approval, allow: true) }
                Button { hub.answer(approval, allow: false) } label: {
                    Text("Reddet")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 92, height: 26)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .disabled(!armed)
                .opacity(armed ? 1 : 0.45)
            }
        }
        .frame(maxHeight: .infinity)
        .task(id: approval.id) {
            armed = RenderMode.snapshot
            try? await Task.sleep(for: .milliseconds(900))
            withAnimation(.easeOut(duration: 0.15)) { armed = true }
        }
    }

    /// The whole command, never shortened: a long one scrolls instead of hiding its middle.
    @ViewBuilder private var command: some View {
        let text = Text(approval.summary)
            .font(.system(size: 12, weight: .semibold, design: approval.tool == "Bash" ? .monospaced : .default))
            .foregroundStyle(.white)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        if approval.summary.count <= 120 {
            text.fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                ScrollView { text.fixedSize(horizontal: false, vertical: true) }
                    .frame(height: 46)
                Text("Uzun komut: tamamını kaydırarak oku")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ExtraColors.waiting)
            }
        }
    }
}

/// Summarize / translate / fix the clipboard text with the on-device model.
private struct ClipboardAIView: View {
    @State private var result: String?
    @State private var working = false
    @State private var error: String?
    @State private var copied = false

    var body: some View {
        if let reason = OnDeviceAI.unavailableReason, !RenderMode.snapshot {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").font(.system(size: 20)).foregroundStyle(.white.opacity(0.6))
                Text("Panodaki metni Mac'in içinde, internetsiz özetle ve çevir. \(reason)")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    job("Özetle", "text.append", .summarize)
                    job("İngilizceye", "globe", .toEnglish)
                    job("Türkçeye", "character.bubble", .toTurkish)
                    job("Düzelt", "checkmark.seal", .fix)
                }
                Group {
                    if working {
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Mac'in içinde çalışıyor…") }
                    } else if let error {
                        Text(error).foregroundStyle(Color(red: 1, green: 0.5, blue: 0.45))
                    } else if let result {
                        HStack(alignment: .top) {
                            ScrollView { Text(result).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(result, forType: .string)
                                copied = true
                            } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                                .buttonStyle(IconButtonStyle(size: 12, box: 26))
                                .help("Sonucu kopyala")
                        }
                    } else {
                        Text("Bir metni kopyala (⌘C), sonra yukarıdan ne yapılacağını seç. Metin Mac'ten çıkmaz.")
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.85))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private func job(_ title: String, _ icon: String, _ job: OnDeviceAI.Job) -> some View {
        Button {
            // The clipboard is read only now, because the user asked for it.
            guard let text = NSPasteboard.general.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                error = "Panoda metin yok. Önce bir metni kopyala."
                result = nil
                return
            }
            working = true; error = nil; copied = false
            Task { @MainActor in
                do { result = try await OnDeviceAI.run(job, text: text) } catch { self.error = error.localizedDescription; result = nil }
                working = false
            }
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 9)
                .frame(height: 24)
        }
        .buttonStyle(TileButtonStyle())
        .disabled(working)
    }
}

// MARK: - Notices

struct AgentNoticeView: View {
    let title: String
    let project: String
    let waiting: Bool
    let notch: CGSize
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: waiting ? "hand.raised.fill" : "checkmark.seal.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(waiting ? ExtraColors.waiting : ExtraColors.agent)
                    .symbolEffect(.bounce, options: .repeat(waiting ? 2 : 1), value: appeared)
                Text(title)
                    .fixedSize()
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Spacer(minLength: notch.width + 8)
            Text(project)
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


/// "İzin ver" works only when pressed and held for half a second, so a stray click can never approve.
private struct HoldToApprove: View {
    let enabled: Bool
    let action: () -> Void
    @State private var pressing = false
    @State private var progress: CGFloat = 0

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(ExtraColors.green.opacity(0.55))
            Capsule().fill(ExtraColors.green)
                .frame(width: 92 * progress)
            Text(pressing ? "Tut…" : "İzin ver")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 92)
        }
        .frame(width: 92, height: 26)
        .clipShape(Capsule())
        .opacity(enabled ? 1 : 0.45)
        .contentShape(Capsule())
        .onLongPressGesture(minimumDuration: 0.5, maximumDistance: 12) {
            guard enabled else { return }
            if Prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
            action()
        } onPressingChanged: { down in
            guard enabled else { return }
            pressing = down
            if down {
                withAnimation(.linear(duration: 0.5)) { progress = 1 }
            } else {
                withAnimation(.easeOut(duration: 0.15)) { progress = 0 }
            }
        }
        .help("Komutu okuduysan yarım saniye basılı tut")
        .accessibilityLabel("İzin ver")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if enabled { action() } }
    }
}
