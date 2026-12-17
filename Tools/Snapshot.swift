// Renders the island in each state to PNG files (no screen access needed).
// Run with Tools/snapshot.sh <folder>
import AppKit
import SwiftUI

@main
@MainActor
enum Snapshot {
    struct Case {
        let name: String
        var expanded = false
        var peek = false
        var notice: IslandNotice? = nil
        var info: NowPlaying? = nil
        var lyricIndex: Int? = nil
        var charging = false
        var tab: IslandTab = .media
        var dropping = false
        var privacy = PrivacyStatus()
        var files: [URL] = []
        var mirror: MirrorModel.Phase = .off
        var minutes: Int? = nil
        var clip = false
    }

    static func main() {
        RenderMode.snapshot = true
        let out = URL(fileURLWithPath: CommandLine.arguments[1])
        let art = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: [.systemPink, .systemOrange, .systemPurple])!.draw(in: r, angle: 35)
            return true
        }
        let sample = NowPlaying(state: "playing", title: "Gece Yarısı Şarkısı", artist: "Örnek Sanatçı",
                                album: "Albüm", duration: 214, position: 81, volume: 64, shuffle: true,
                                repeatOn: false, artworkURL: "x", trackID: "1")
        let lyrics = Lyrics.parseLRC("""
        [00:10.00] İlk satır
        [00:20.00] Şehrin ışıkları sönerken yine seni düşündüm
        [00:30.00] Üçüncü satır
        """)
        let cases: [Case] = [
            Case(name: "live", info: sample),
            Case(name: "lyrics", info: sample, lyricIndex: 1),
            Case(name: "peek", peek: true, info: sample),
            Case(name: "expanded", expanded: true, info: sample, lyricIndex: 1, charging: true),
            Case(name: "expanded_idle", expanded: true),
            Case(name: "notice_charge", notice: .power(pluggedIn: true, charging: true, level: 76), charging: true),
            Case(name: "notice_unplug", notice: .power(pluggedIn: false, charging: false, level: 76)),
            Case(name: "notice_airpods", notice: .device(name: "AirPods Pro", symbol: DeviceInfo.symbol(for: "AirPods Pro"),
                                                         battery: [BatteryPart(label: "Sol", level: 82), BatteryPart(label: "Sağ", level: 78)])),
            Case(name: "notice_volume", notice: .volume(level: 0.62, muted: false)),
            Case(name: "notice_lowbattery", notice: .lowBattery(level: 9)),
            Case(name: "notice_offline", notice: .network(connected: false, label: "Wi-Fi")),
            Case(name: "notice_online", notice: .network(connected: true, label: "Ev Wi-Fi")),
            Case(name: "notice_mic", notice: .privacy(camera: false, app: "Toplantı"), privacy: PrivacyStatus(mic: true)),
            Case(name: "privacy_idle", privacy: PrivacyStatus(camera: true, mic: true)),
            Case(name: "privacy_live", info: sample, privacy: PrivacyStatus(camera: true)),
            Case(name: "shelf", expanded: true, info: sample, tab: .shelf,
                 files: ["/private/tmp/claude-501/s/698652966579/scratchpad/ornek/Sunum.pdf", "/private/tmp/claude-501/s/698652966579/scratchpad/ornek/Tatil.png",
                         "/private/tmp/claude-501/s/698652966579/scratchpad/ornek/Proje", "/private/tmp/claude-501/s/698652966579/scratchpad/ornek/Notlar.txt"].map { URL(fileURLWithPath: $0) }),
            Case(name: "shelf_empty", expanded: true, tab: .shelf),
            Case(name: "output", expanded: true, info: sample, tab: .output),
            Case(name: "screenshot_notice", notice: .screenshot(url: URL(fileURLWithPath: "/tmp/Ekran Resmi 2026-12-15 10.42.07.png"))),
            Case(name: "screenshot_page", expanded: true, tab: .screenshot),
            Case(name: "screenshot_clip_page", expanded: true, tab: .screenshot, clip: true),
            Case(name: "screenshot_clip_notice", notice: .screenshot(url: ClipboardScreenshotMonitor.cacheFolder.appendingPathComponent("Ekran Resmi.png")), clip: true),
            Case(name: "idle_estimate", expanded: true, minutes: 200),
            Case(name: "mirror", expanded: true, info: sample, tab: .mirror, mirror: .running),
            Case(name: "mirror_denied", expanded: true, tab: .mirror, mirror: .denied),
            Case(name: "shelf_drop", expanded: true, info: sample, tab: .shelf, dropping: true),
        ]
        for floating in [false, true] {
            let v = WelcomeView(floating: floating, demo: {}, done: {}).environment(\.colorScheme, .light)
                .background(Color.white)
            let r = ImageRenderer(content: v)
            r.scale = 2
            if let cg = r.cgImage {
                try! NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!
                    .write(to: out.appendingPathComponent(floating ? "welcome_float.png" : "welcome.png"))
            }
        }
        for c in cases {
            let state = IslandState()
            // SNAP_FLOAT=1 renders the design for Macs without a notch (24 pt menu bar).
            let float = ProcessInfo.processInfo.environment["SNAP_FLOAT"] != nil
            state.floating = float
            state.notchSize = float ? CGSize(width: IslandLayout.floatCore, height: 24 - 2 * IslandLayout.floatInset)
                : CGSize(width: 179, height: 32)
            state.expanded = c.expanded
            state.peeking = c.peek
            state.notice = c.notice
            state.tab = c.tab
            state.dropping = c.dropping
            state.privacy = c.privacy
            let shelf = ShelfModel(persist: false)
            shelf.loadPreview(c.files)
            let mirror = MirrorModel()
            mirror.loadPreview(c.mirror)
            let outputs = OutputDevices()
            outputs.loadPreview([
                OutputDevice(id: 1, name: "Dahili Hoparlörler", symbol: "laptopcomputer"),
                OutputDevice(id: 2, name: "AirPods Pro", symbol: DeviceInfo.symbol(for: "AirPods Pro")),
                OutputDevice(id: 3, name: "Harici Monitör", symbol: "tv"),
            ], current: 2)
            state.screenshot = c.clip ? ClipboardScreenshotMonitor.cacheFolder.appendingPathComponent("Ekran Resmi.png")
                : URL(fileURLWithPath: "/tmp/Ekran Resmi 2026-12-15 10.42.07.png")
            state.screenshotImage = art
            let model = PlayerModel()
            model.loadPreview(kind: .spotify, info: c.info, artwork: art, lyrics: lyrics, lyricIndex: c.lyricIndex)
            let power = PowerMonitor()
            power.loadPreview(level: 76, charging: c.charging, minutes: c.minutes)
            let size = IslandLayout.windowSize(state.notchSize)
            // SNAP_PLAIN=1 renders the island alone on a transparent background (for the website).
            let plain = ProcessInfo.processInfo.environment["SNAP_PLAIN"] != nil
            let view = ZStack(alignment: .top) {
                if !plain {
                    LinearGradient(colors: [Color(white: 0.55), Color(white: 0.35)], startPoint: .top, endPoint: .bottom)
                    Rectangle().fill(Color(white: 0.85)).frame(height: float ? 24 : 32) // fake menu bar
                }
                if !float {
                    Rectangle().fill(Color.black).frame(width: 179, height: 32) // physical notch
                }
                IslandView(state: state, model: model, power: power, shelf: shelf, mirror: mirror, outputs: outputs)
            }
            .frame(width: size.width, height: c.expanded ? size.height : 110)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let cg = renderer.cgImage else { print("render failed", c.name); continue }
            let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!
            try! data.write(to: out.appendingPathComponent("\(c.name).png"))
            print("wrote", c.name)
        }
    }
}
