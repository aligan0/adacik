import AppKit
import ServiceManagement
import SwiftUI

/// First-launch window: shows where the island lives and how to use it.
@MainActor
final class WelcomeWindow {
    private static var window: NSWindow?
    private static let shownKey = "welcomeShown"

    static func showIfFirstLaunch(floating: Bool, demo: @escaping () -> Void) {
        guard !UserDefaults.standard.bool(forKey: shownKey) else { return }
        show(floating: floating, demo: demo)
    }

    static func show(floating: Bool, demo: @escaping () -> Void) {
        UserDefaults.standard.set(true, forKey: shownKey)
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = WelcomeView(floating: floating, demo: demo) { close() }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 560),
                         styleMask: [.titled, .closable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: view)
        w.center()
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func close() {
        window?.close()
        window = nil
    }
}

struct WelcomeView: View {
    let floating: Bool
    let demo: () -> Void
    let done: () -> Void
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            illustration
                .frame(maxWidth: .infinity)
                .frame(height: 110)
                .background(
                    LinearGradient(colors: [Color(red: 0.07, green: 0.09, blue: 0.2), Color(red: 0.2, green: 0.17, blue: 0.35)],
                                   startPoint: .top, endPoint: .bottom))

            VStack(alignment: .leading, spacing: 16) {
                Text("Adacık'a hoş geldin")
                    .font(.system(size: 24, weight: .bold))
                    .padding(.bottom, 2)
                step("cursorarrow.rays", floating
                     ? "Fareyi ekranın en üstünde, menü çubuğunun ortasındaki siyah kapsüle götür. Ada açılır."
                     : "Fareyi kamera çentiğine götür. Ada açılır.")
                step("music.note", "Spotify veya Apple Music'te şarkı çal. İlk seferde macOS kontrol izni ister, \"Tamam\" de.")
                step("tray.and.arrow.down", floating
                     ? "Dosyaları adaya sürükle: rafta dursun ya da AirDrop ile gönder."
                     : "Dosyaları çentiğe sürükle: rafta dursun ya da AirDrop ile gönder.")
                step("capsule.fill", "Ayarlar ve denemeler menü çubuğundaki kapsül simgesinde.")

                Toggle("Mac açılınca Adacık'ı başlat", isOn: $launchAtLogin)
                    .toggleStyle(.checkbox)
                    .padding(.top, 4)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }

                HStack {
                    Button("Bir bildirim göster") { demo() }
                    Spacer()
                    Button("Başla") { done() }
                        .keyboardShortcut(.defaultAction)
                }
                .controlSize(.large)
                .padding(.top, 6)

                Text("Adacık bağımsız, açık kaynak bir projedir; Apple veya Spotify ile bağlantılı değildir.")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(26)
        }
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func step(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 22)
            Text(text)
                .font(.system(size: 13.5))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A little Mac menu bar with the island in its middle and the pointer on it.
    private var illustration: some View {
        ZStack(alignment: .top) {
            ZStack {
                Rectangle().fill(.white.opacity(0.16))
                HStack {
                    Text("Dosya   Düzen").font(.system(size: 11, weight: .medium)).opacity(0.75)
                    Spacer()
                    Text("10:42").font(.system(size: 11, weight: .medium)).opacity(0.75)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                if floating {
                    Capsule().fill(.black)
                        .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 0.5))
                        .frame(width: 150, height: 20)
                        .overlay(
                            HStack {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 13, height: 13)
                                Text("Şarkı").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                                Spacer()
                                Image(systemName: "waveform").font(.system(size: 10, weight: .bold)).foregroundStyle(.green)
                            }
                            .padding(.horizontal, 6))
                } else {
                    UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9)
                        .fill(.black)
                        .frame(width: 150, height: 26)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(height: floating ? 24 : 26)

            Image(systemName: "cursorarrow")
                .font(.system(size: 22))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 2)
                .offset(x: 30, y: floating ? 14 : 16)

            Text(floating ? "Ada burada: menü çubuğunun ortası" : "Ada burada: kamera çentiği")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .padding(.top, 62)
        }
    }
}
