import AppKit
import ServiceManagement

@main
@MainActor
enum AdacikMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var controller: NotchController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = NotchController()
        controller.state.openSettings = { [weak self] in self?.showSettings() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Adacık")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        WelcomeWindow.showIfFirstLaunch(floating: controller.state.floating) { [weak self] in self?.demoCharge() }
    }

    @objc private func showWelcome() {
        WelcomeWindow.show(floating: controller.state.floating) { [weak self] in self?.demoCharge() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let title = NSMenuItem(title: "Adacık", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Ayarlar…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())

        let demo = NSMenuItem(title: "Animasyonları dene", action: nil, keyEquivalent: "")
        let demoMenu = NSMenu()
        for (title, sel) in [("Şarj kablosu takıldı", #selector(demoCharge)),
                             ("Şarj kablosu çıkarıldı", #selector(demoUnplug)),
                             ("AirPods bağlandı", #selector(demoAirPods)),
                             ("Düşük pil", #selector(demoLowBattery)),
                             ("Ses seviyesi", #selector(demoVolume)),
                             ("Kamera açıldı", #selector(demoCamera)),
                             ("Mikrofon açıldı", #selector(demoMic)),
                             ("Wi-Fi koptu", #selector(demoOffline)),
                             ("Wi-Fi bağlandı", #selector(demoOnline)),
                             ("Ekran görüntüsü", #selector(demoScreenshot)),
                             ("Zamanlayıcı bitti", #selector(demoTimer)),
                             ("Toplantı hatırlatması", #selector(demoMeeting)),
                             ("Dosya indirme", #selector(demoDownload)),
                             ("Renk seçildi", #selector(demoColor)),
                             ("Yapay zekâ ajanı bitti", #selector(demoAgent))] {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            demoMenu.addItem(item)
        }
        demo.submenu = demoMenu
        menu.addItem(demo)
        menu.addItem(.separator())

        let welcome = NSMenuItem(title: "Nasıl kullanılır…", action: #selector(showWelcome), keyEquivalent: "")
        welcome.target = self
        menu.addItem(welcome)

        let about = NSMenuItem(title: "Adacık hakkında", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        let automation = NSMenuItem(title: "Otomasyon izinleri…", action: #selector(openAutomation), keyEquivalent: "")
        automation.target = self
        menu.addItem(automation)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Adacık'tan Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func showSettings() {
        let c = controller!
        SettingsWindow.show(actions: SettingsActions(
            layoutChanged: { c.state.prefsVersion += 1 },
            lyricsChanged: { c.model.lyricsPreferenceChanged() },
            playersChanged: { c.model.refresh(force: true) },
            privacyChanged: { c.refreshPrivacy() },
            screenshotsChanged: { c.setScreenshotWatching($0) },
            downloadsChanged: { c.setDownloadsWatching($0) },
            calendarChanged: { c.setCalendarEnabled($0) },
            connectAgents: { c.connectAgents() },
            usageChanged: { c.usage.refresh() }))
    }

    @objc private func demoTimer() { controller.showDemo(.timerDone(title: "Süre doldu", subtitle: "Zamanlayıcı", rest: false)) }
    @objc private func demoMeeting() { controller.showDemo(.meeting(title: "Haftalık ekip toplantısı", minutes: 5)) }
    @objc private func demoDownload() { controller.demoDownload() }
    @objc private func demoAgent() { controller.showDemo(.agent(title: "Bitti · 3 dk 12 sn", project: "adacik", waiting: false)) }
    @objc private func demoColor() { controller.showDemo(.color(hex: "#FF8A3D", red: 1, green: 0.54, blue: 0.24)) }

    /// Writes a sample image to the temp folder and shows it like a fresh screenshot.
    @objc private func demoScreenshot() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Ekran Resmi (deneme).png")
        let image = NSImage(size: NSSize(width: 1440, height: 900), flipped: false) { r in
            NSGradient(colors: [.systemIndigo, .systemTeal, .systemPink])!.draw(in: r, angle: 30)
            let text = "Adacık" as NSString
            text.draw(at: NSPoint(x: 520, y: 420), withAttributes: [
                .font: NSFont.systemFont(ofSize: 72, weight: .bold), .foregroundColor: NSColor.white])
            return true
        }
        if let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
            controller.showScreenshot(url)
        }
    }

    @objc private func demoLowBattery() { controller.showDemo(.lowBattery(level: 9)) }
    @objc private func demoVolume() { controller.demoVolume() }
    @objc private func demoCamera() { controller.demoPrivacy(camera: true) }
    @objc private func demoMic() { controller.demoPrivacy(camera: false) }
    @objc private func demoOffline() { controller.showDemo(.network(connected: false, label: "Wi-Fi")) }
    @objc private func demoOnline() { controller.showDemo(.network(connected: true, label: "Ev Wi-Fi")) }

    @objc private func demoCharge() { controller.showPowerNotice(pluggedIn: true) }
    @objc private func demoUnplug() { controller.showPowerNotice(pluggedIn: false) }
    @objc private func showAbout() {
        let credits = NSAttributedString(
            string: "Ücretsiz ve açık kaynak (MIT lisansı). Yazılım olduğu gibi, garantisiz sunulur.\n\n"
                + "Adacık bağımsız bir projedir; Apple Inc. veya Spotify AB ile bağlantılı değildir, "
                + "onlar tarafından desteklenmez. Apple, Mac, AirPods, Apple Music ve Spotify adları "
                + "sahiplerinin markalarıdır ve yalnızca uyumluluğu belirtmek için kullanılır.\n\n"
                + "Şarkı sözleri lrclib.net'ten alınır; hakları sahiplerine aittir.",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    @objc private func demoAirPods() {
        controller.showDeviceNotice(name: "AirPods Pro", battery: [
            BatteryPart(label: "Sol", level: 82), BatteryPart(label: "Sağ", level: 78), BatteryPart(label: "Kutu", level: 64),
        ])
    }

    @objc private func openAutomation() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}
