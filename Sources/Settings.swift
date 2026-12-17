import AppKit
import ServiceManagement
import SwiftUI

/// What the settings window needs from the running app when a value changes.
struct SettingsActions {
    var layoutChanged: () -> Void
    var lyricsChanged: () -> Void
    var playersChanged: () -> Void
    var privacyChanged: () -> Void
    var screenshotsChanged: (Bool) -> Void
    var downloadsChanged: (Bool) -> Void
    var calendarChanged: (Bool) -> Void
    var connectAgents: () -> Void
    var usageChanged: () -> Void
}

@MainActor
final class SettingsWindow {
    private static var window: NSWindow?

    static func show(actions: SettingsActions) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 620),
                         styleMask: [.titled, .closable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = "Adacık Ayarları"
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: SettingsView(actions: actions))
        w.center()
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// A Bool preference bound to a SwiftUI toggle.
private struct PrefToggle: View {
    let title: String
    var detail: String? = nil
    let get: () -> Bool
    let set: (Bool) -> Void
    @State private var on = false

    var body: some View {
        Toggle(isOn: Binding(get: { on }, set: { on = $0; set($0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .onAppear { on = get() }
    }
}

struct SettingsView: View {
    let actions: SettingsActions

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var hoverDelay = Double(Prefs.hoverDelayMs)
    @State private var shelfClear = Prefs.shelfAutoClearHours
    @State private var meetingLead = Prefs.meetingLead
    @State private var focus = Prefs.focusMinutes
    @State private var rest = Prefs.breakMinutes
    @State private var approvalWait = Prefs.agentApprovalWait
    @State private var hooksInstalled = AgentHooks.isInstalled
    @State private var codexCopied = false
    @State private var hookError: String?

    var body: some View {
        Form {
            Section("Genel") {
                Toggle("Mac açılınca Adacık'ı başlat", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                VStack(alignment: .leading) {
                    HStack {
                        Text("Üzerine gelince açılma gecikmesi")
                        Spacer()
                        Text(hoverDelay < 1 ? "Hemen" : "\(Int(hoverDelay)) ms").foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: $hoverDelay, in: 0...800, step: 50)
                        .onChange(of: hoverDelay) { _, v in Prefs.hoverDelayMs = Int(v) }
                }
                PrefToggle(title: "Açılırken titreşim (trackpad)", get: { Prefs.haptics }, set: { Prefs.haptics = $0 })
            }

            Section("Müzik") {
                ForEach(PlayerKind.allCases, id: \.self) { kind in
                    PrefToggle(title: kind.displayName, get: { kind.isEnabled }, set: { kind.isEnabled = $0; actions.playersChanged() })
                }
                PrefToggle(title: "Kapalı adada şarkı adı hep görünsün",
                           detail: "Çentikli Mac'lerde ada biraz uzar ve şarkı adını sürekli gösterir.",
                           get: { Prefs.alwaysShowTitle }, set: { Prefs.alwaysShowTitle = $0; actions.layoutChanged() })
                PrefToggle(title: "Şarkı sözleri",
                           detail: "Açılırsa çalan şarkının adı, sanatçısı, albümü ve süresi lrclib.net'e gönderilir.",
                           get: { Prefs.lyrics }, set: { Prefs.lyrics = $0; actions.lyricsChanged() })
                PrefToggle(title: "Sözleri kapalı adada göster", get: { Prefs.lyricsOnIsland },
                           set: { Prefs.lyricsOnIsland = $0; actions.layoutChanged() })
            }

            Section("Yapay zekâ") {
                PrefToggle(title: "Yapay zekâ sekmesi", detail: "Claude Code / Codex durumu, kullanım sayacı ve Mac içi araçlar.",
                           get: { Prefs.aiTab }, set: { Prefs.aiTab = $0; actions.layoutChanged() })
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Claude Code bağlantısı")
                        Text(hooksInstalled ? "Bağlı. Yeni Claude Code oturumları adada görünür." : "Bağlı değil.")
                            .font(.caption).foregroundStyle(.secondary)
                        if let hookError { Text(hookError).font(.caption).foregroundStyle(.red) }
                    }
                    Spacer()
                    if hooksInstalled {
                        Button("Kaldır") {
                            do { try AgentHooks.uninstall(); hookError = nil } catch { hookError = error.localizedDescription }
                            hooksInstalled = AgentHooks.isInstalled
                        }
                    } else {
                        Button("Bağla…") { actions.connectAgents(); hooksInstalled = AgentHooks.isInstalled }
                    }
                }
                PrefToggle(title: "İzinleri adadan ver", detail: "Claude Code bir izin isteyince ada \"İzin ver / Reddet\" sorar. Değişiklik, bağlantı yeniden kurulunca geçerli olur.",
                           get: { Prefs.agentApprovals }, set: { Prefs.agentApprovals = $0 })
                Stepper("Adada bekleme süresi: \(approvalWait) sn", value: $approvalWait, in: 15...120, step: 5)
                    .onChange(of: approvalWait) { _, v in Prefs.agentApprovalWait = v }
                PrefToggle(title: "Bitince ve onay beklerken bildir", get: { Prefs.agentNotices }, set: { Prefs.agentNotices = $0 })
                PrefToggle(title: "Ajan çalışırken Mac uyumasın", get: { Prefs.keepAwakeForAgents }, set: { Prefs.keepAwakeForAgents = $0 })
                PrefToggle(title: "Günlük kullanım sayacı", detail: "Claude Code'un bu Mac'teki kayıtlarından token sayılır; hiçbir yere gönderilmez.",
                           get: { Prefs.aiUsage }, set: { Prefs.aiUsage = $0; actions.usageChanged() })
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Codex")
                        Spacer()
                        Button(codexCopied ? "Kopyalandı" : "Satırı kopyala") {
                            try? AgentHooks.writeScript()
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(AgentHooks.codexLine, forType: .string)
                            codexCopied = true
                        }
                    }
                    Text("Codex bitince haber almak için bu satırı ~/.codex/config.toml dosyasına ekle.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Görünüm") {
                PrefToggle(title: "Cam görünüm (çentiksiz Mac'ler)",
                           detail: "macOS 26'da çentiksiz ekranlarda ada siyah yerine sistemin cam malzemesini kullanır.",
                           get: { Prefs.liquidGlass }, set: { Prefs.liquidGlass = $0; actions.layoutChanged() })
            }

            Section("Takvim ve zamanlayıcı") {
                PrefToggle(title: "Takvim sekmesi", detail: "Etkinlikler yalnızca Mac'te okunur, hiçbir yere gönderilmez.",
                           get: { Prefs.calendar }, set: { Prefs.calendar = $0; actions.calendarChanged($0); actions.layoutChanged() })
                PrefToggle(title: "Toplantı hatırlatması", get: { Prefs.meetingReminder }, set: { Prefs.meetingReminder = $0 })
                Stepper("Hatırlatma: \(meetingLead) dk önce", value: $meetingLead, in: 1...30)
                    .onChange(of: meetingLead) { _, v in Prefs.meetingLead = v }
                PrefToggle(title: "Zamanlayıcı sekmesi", get: { Prefs.timer }, set: { Prefs.timer = $0; actions.layoutChanged() })
                Stepper("Pomodoro odak süresi: \(focus) dk", value: $focus, in: 5...90, step: 5)
                    .onChange(of: focus) { _, v in Prefs.focusMinutes = v }
                Stepper("Pomodoro mola süresi: \(rest) dk", value: $rest, in: 1...30)
                    .onChange(of: rest) { _, v in Prefs.breakMinutes = v }
                PrefToggle(title: "Süre dolunca ses çal", get: { Prefs.timerSound }, set: { Prefs.timerSound = $0 })
            }

            Section("Bildirimler") {
                PrefToggle(title: "Şarj bildirimi", get: { Prefs.chargeNotice }, set: { Prefs.chargeNotice = $0 })
                PrefToggle(title: "Düşük pil uyarısı", get: { Prefs.lowBattery }, set: { Prefs.lowBattery = $0 })
                PrefToggle(title: "AirPods / kulaklık bildirimi", get: { Prefs.deviceNotice }, set: { Prefs.deviceNotice = $0 })
                PrefToggle(title: "Ses seviyesi göstergesi", get: { Prefs.volumeHUD }, set: { Prefs.volumeHUD = $0 })
                PrefToggle(title: "Kamera / mikrofon göstergesi", get: { Prefs.privacy },
                           set: { Prefs.privacy = $0; actions.privacyChanged() })
                PrefToggle(title: "Wi-Fi / internet bildirimi", get: { Prefs.network }, set: { Prefs.network = $0 })
                PrefToggle(title: "İndirme ilerlemesi", detail: "İndirilenler klasörüne inen dosyaların ilerlemesi adada görünür.",
                           get: { Prefs.downloads }, set: { Prefs.downloads = $0; actions.downloadsChanged($0) })
                PrefToggle(title: "Ekran görüntüsü önizlemesi", get: { Prefs.screenshots },
                           set: { Prefs.screenshots = $0; actions.screenshotsChanged($0) })
            }

            Section("Raf ve araçlar") {
                PrefToggle(title: "Dosya rafı (çentiğe sürükle)", get: { Prefs.shelf }, set: { Prefs.shelf = $0; actions.layoutChanged() })
                Picker("Raftaki dosyaları otomatik kaldır", selection: $shelfClear) {
                    Text("Hiçbir zaman").tag(0)
                    Text("1 saat sonra").tag(1)
                    Text("1 gün sonra").tag(24)
                    Text("1 hafta sonra").tag(168)
                }
                .onChange(of: shelfClear) { _, v in Prefs.shelfAutoClearHours = v }
                PrefToggle(title: "Renk seçici düğmesi", get: { Prefs.colorPicker }, set: { Prefs.colorPicker = $0; actions.layoutChanged() })
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 620)
    }
}
