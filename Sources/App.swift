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

        let header = NSMenuItem(title: "Kontrol edilecek oynatıcılar", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for kind in PlayerKind.allCases {
            let item = NSMenuItem(title: kind.displayName, action: #selector(toggleKind(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = kind.rawValue
            item.state = kind.isEnabled ? .on : .off
            item.indentationLevel = 1
            menu.addItem(item)
        }

        menu.addItem(.separator())
        addToggle(menu, "Şarkı sözleri", Prefs.lyrics, #selector(toggleLyrics))
        addToggle(menu, "Sözleri adada göster", Prefs.lyricsOnIsland, #selector(toggleLyricsOnIsland), indent: 1)
        addToggle(menu, "Şarj bildirimi", Prefs.chargeNotice, #selector(toggleCharge))
        addToggle(menu, "AirPods / kulaklık bildirimi", Prefs.deviceNotice, #selector(toggleDevice))
        addToggle(menu, "Düşük pil uyarısı", Prefs.lowBattery, #selector(toggleLowBattery))
        addToggle(menu, "Ses seviyesi göstergesi", Prefs.volumeHUD, #selector(toggleVolume))
        addToggle(menu, "Kamera / mikrofon göstergesi", Prefs.privacy, #selector(togglePrivacy))
        addToggle(menu, "Wi-Fi / internet bildirimi", Prefs.network, #selector(toggleNetwork))
        addToggle(menu, "Dosya rafı (çentiğe sürükle)", Prefs.shelf, #selector(toggleShelf))
        addToggle(menu, "Ekran görüntüsü önizlemesi", Prefs.screenshots, #selector(toggleScreenshots))
        addToggle(menu, "Açılırken titreşim (trackpad)", Prefs.haptics, #selector(toggleHaptics))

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
                             ("Ekran görüntüsü", #selector(demoScreenshot))] {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            demoMenu.addItem(item)
        }
        demo.submenu = demoMenu
        menu.addItem(demo)
        menu.addItem(.separator())

        let login = NSMenuItem(title: "Girişte başlat", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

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

    @objc private func toggleKind(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = PlayerKind(rawValue: raw) else { return }
        kind.isEnabled.toggle()
        controller.model.refresh(force: true)
    }

    private func addToggle(_ menu: NSMenu, _ title: String, _ on: Bool, _ action: Selector, indent: Int = 0) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        item.indentationLevel = indent
        menu.addItem(item)
    }

    @objc private func toggleHaptics() { Prefs.haptics.toggle() }
    @objc private func toggleCharge() { Prefs.chargeNotice.toggle() }
    @objc private func toggleDevice() { Prefs.deviceNotice.toggle() }
    @objc private func toggleLowBattery() { Prefs.lowBattery.toggle() }
    @objc private func toggleVolume() { Prefs.volumeHUD.toggle() }
    @objc private func toggleNetwork() { Prefs.network.toggle() }
    @objc private func toggleShelf() { Prefs.shelf.toggle(); controller.state.prefsVersion += 1 }
    @objc private func togglePrivacy() {
        Prefs.privacy.toggle()
        controller.refreshPrivacy()
    }

    @objc private func toggleScreenshots() {
        Prefs.screenshots.toggle()
        controller.setScreenshotWatching(Prefs.screenshots)
    }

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

    @objc private func toggleLyrics() {
        Prefs.lyrics.toggle()
        controller.model.lyricsPreferenceChanged()
    }

    @objc private func toggleLyricsOnIsland() {
        Prefs.lyricsOnIsland.toggle()
        controller.state.prefsVersion += 1
    }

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

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Giriş öğesi ayarlanamadı"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func openAutomation() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}
