import AppKit
import SwiftUI
import os

let debugLog = Logger(subsystem: "local.adacik", category: "debug")

// MARK: - Watcher

/// Watches the folder macOS saves screenshots to and reports each new one.
/// A file counts as a screenshot when macOS tagged it with kMDItemIsScreenCapture.
@MainActor
final class ScreenshotMonitor {
    var onScreenshot: ((URL) -> Void)?

    private var source: DispatchSourceFileSystemObject?
    private var folder: URL?
    private var seen = Set<String>()
    private var pending: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    /// False until the folder could be listed once (e.g. while the Desktop permission prompt is open).
    private var hasBaseline = false
    /// Files Adacık itself put in the folder; never shown as new screenshots.
    private var ignored = Set<String>()

    func ignore(_ urls: [URL]) {
        for url in urls { ignored.insert(url.lastPathComponent); seen.insert(url.lastPathComponent) }
    }

    nonisolated static func screenshotFolder() -> URL {
        let defaults = UserDefaults(suiteName: "com.apple.screencapture")
        if let path = defaults?.string(forKey: "location"), !path.isEmpty {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { return url }
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    func start() {
        stop()
        let folder = Self.screenshotFolder()
        self.folder = folder
        if let names = Self.listing(folder) { seen = Set(names); hasBaseline = true }
        let fd = open(folder.path, O_EVTONLY)
        debugLog.notice("screenshots: watching folder fd=\(fd, privacy: .public) files=\(self.seen.count, privacy: .public)")
        guard fd >= 0, hasBaseline else {
            // No access yet (permission prompt pending or denied): try again shortly.
            if fd >= 0 { close(fd) }
            retry = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                self?.start()
            }
            return
        }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.folderChanged() }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    func stop() {
        retry?.cancel()
        retry = nil
        source?.cancel()
        source = nil
    }

    private func folderChanged() {
        // The file is renamed into place a moment after the folder changes.
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self, let folder = self.folder else { return }
            guard let now = Self.listing(folder) else { return }
            let fresh = now.filter { !self.seen.contains($0) && !self.ignored.contains($0) }
            self.seen = Set(now)
            let shots = fresh.map { folder.appendingPathComponent($0) }
                .filter { Self.isScreenshot($0) }
                .sorted { Self.created($0) > Self.created($1) }
            debugLog.notice("screenshots: \(fresh.count, privacy: .public) new file(s), \(shots.count, privacy: .public) screenshot(s)")
            if let newest = shots.first { self.onScreenshot?(newest) }
        }
    }

    /// nil when the folder cannot be read.
    private static func listing(_ folder: URL) -> [String]? {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.filter { !$0.hasPrefix(".") }
    }

    private static func created(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }

    static func isScreenshot(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard ["png", "jpg", "jpeg", "heic", "tiff", "pdf", "mov"].contains(ext) else { return false }
        let attr = "com.apple.metadata:kMDItemIsScreenCapture"
        return getxattr(url.path, attr, nil, 0, 0, 0) > 0
    }
}

// MARK: - Actions

enum ScreenshotActions {
    static func copy(_ url: URL) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if let image = NSImage(contentsOf: url) {
            pb.writeObjects([url as NSURL, image])
        } else {
            pb.writeObjects([url as NSURL])
        }
    }

    static func edit(_ url: URL) {
        let preview = URL(fileURLWithPath: "/System/Applications/Preview.app")
        NSWorkspace.shared.open([url], withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration(),
                                completionHandler: nil)
    }

    static func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    static func trash(_ url: URL) { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }

    static func thumbnail(_ url: URL) -> NSImage? {
        NSImage(contentsOf: url) ?? NSWorkspace.shared.icon(forFile: url.path)
    }
}

// MARK: - Views

/// Collapsed notice: the island drops down with a thumbnail of the new screenshot.
struct ScreenshotNoticeView: View {
    let url: URL
    let image: NSImage?
    let notch: CGSize

    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Ekran görüntüsü")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .fixedSize()
                Spacer(minLength: notch.width + 8)
                Text(ClipboardScreenshotMonitor.isClipboardShot(url) ? "Panoda" : "Kaydedildi")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize()
            }
            .frame(height: notch.height)
            HStack(spacing: 12) {
                thumb
                    .frame(width: 96, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                    .scaleEffect(appeared ? 1 : 0.5, anchor: .top)
                    .opacity(appeared ? 1 : 0)
                VStack(alignment: .leading, spacing: 3) {
                    Text(url.deletingPathExtension().lastPathComponent)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("Kopyalamak, düzenlemek ya da sürüklemek için üzerine gel")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .padding(.bottom, 10)
        }
        .padding(.horizontal, 14)
        .onAppear {
            if RenderMode.snapshot { appeared = true; return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.65).delay(0.1)) { appeared = true }
        }
    }

    @ViewBuilder private var thumb: some View {
        if let image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            Color.white.opacity(0.1)
        }
    }
}

/// Expanded page for the latest screenshot: drag it out or pick an action.
struct ScreenshotPageView: View {
    let url: URL
    let image: NSImage?
    @ObservedObject var shelf: ShelfModel
    let onDone: () -> Void

    @State private var copied = false
    @State private var textState: String?
    /// Where a clipboard screenshot was saved, once the user saved it.
    @State private var saved: URL?

    private var isClipboard: Bool { ClipboardScreenshotMonitor.isClipboardShot(url) }
    /// The file to act on: the saved copy if there is one.
    private var file: URL { saved ?? url }

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Color.white.opacity(0.1)
                }
            }
            .frame(maxWidth: 220, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: 6)
            .onDrag {
                shelf.isDraggingOut = true
                return NSItemProvider(contentsOf: file) ?? NSItemProvider(object: file as NSURL)
            }
            .help("Sürükleyip istediğin yere bırak")

            VStack(alignment: .leading, spacing: 2) {
                action(copied ? "checkmark" : "doc.on.doc", copied ? "Kopyalandı" : "Kopyala") {
                    ScreenshotActions.copy(file)
                    withAnimation { copied = true }
                }
                action("text.viewfinder", textState ?? "Metni kopyala") {
                    textState = "Okunuyor…"
                    let source = file
                    Task { @MainActor in
                        // Text recognition runs on this Mac (Vision); nothing is sent anywhere.
                        if let text = await OnDeviceAI.recognizeText(in: source) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                            withAnimation { textState = "Metin kopyalandı" }
                        } else {
                            withAnimation { textState = "Metin bulunamadı" }
                        }
                    }
                }
                action("pencil.tip.crop.circle", "Düzenle") { ScreenshotActions.edit(saveIfNeeded() ?? file); onDone() }
                action("tray.and.arrow.down", shelf.items.contains(file.standardizedFileURL) ? "Rafta" : "Rafa ekle") {
                    if let f = saveIfNeeded() { shelf.add([f]) }
                }
                if isClipboard && saved == nil {
                    action("square.and.arrow.down", "Masaüstüne kaydet") { _ = saveIfNeeded() }
                } else {
                    action("folder", "Finder'da göster") { ScreenshotActions.reveal(file); onDone() }
                }
                if !isClipboard {
                    action("trash", "Çöpe at", destructive: true) { ScreenshotActions.trash(url); onDone() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 6)
        .padding(.bottom, 14)
    }

    /// Clipboard shots live in a cache folder; save a real copy before keeping or editing it.
    private func saveIfNeeded() -> URL? {
        guard isClipboard else { return url }
        if let saved { return saved }
        let dest = ScreenshotActions.saveToFolder(url)
        withAnimation { saved = dest }
        return dest
    }

    private func action(_ icon: String, _ title: String, destructive: Bool = false,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 16)
                Text(title)
                Spacer(minLength: 0)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(destructive ? Color(red: 1, green: 0.4, blue: 0.36) : .white.opacity(0.9))
            .padding(.horizontal, 8)
            .frame(height: 23)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
    }
}

/// List row that highlights on hover.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration)
    }

    private struct RowBody: View {
        let configuration: Configuration
        @State private var hovering = false
        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.18 : hovering ? 0.1 : 0)))
                .onHover { hovering = $0 }
        }
    }
}

// MARK: - Output picker

struct OutputPickerView: View {
    @ObservedObject var outputs: OutputDevices
    let onPick: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Ses çıkışı")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
                .padding(.leading, 8)
            VerticalScroll {
                VStack(spacing: 2) {
                    ForEach(outputs.devices) { device in
                        let on = device.id == outputs.current
                        Button {
                            outputs.select(device)
                            onPick()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: device.symbol)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(on ? .black : .white)
                                    .frame(width: 24, height: 24)
                                    .background(Circle().fill(on ? Color.white : Color.white.opacity(0.12)))
                                Text(device.name)
                                    .font(.system(size: 12.5, weight: on ? .semibold : .regular))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                if on {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 30)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RowButtonStyle())
                    }
                }
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 12)
    }
}

private struct VerticalScroll<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        if RenderMode.snapshot {
            content.frame(maxHeight: .infinity, alignment: .top).clipped()
        } else {
            ScrollView(.vertical, showsIndicators: false) { content }
        }
    }
}

// MARK: - Clipboard screenshots

/// Notices screenshots copied straight to the clipboard (Ctrl+Shift+Cmd+3/4). Those never
/// become files, so the image is written to a cache file to drag, edit or save it.
/// An image only counts when macOS's screenshot tool is running at that moment, so
/// "Copy Image" in other apps does not trigger it.
@MainActor
final class ClipboardScreenshotMonitor {
    var onScreenshot: ((URL) -> Void)?
    private var timer: Timer?
    private var lastChange = NSPasteboard.general.changeCount

    static let cacheFolder: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Adacik/Pano", isDirectory: true)
    }()

    static func isClipboardShot(_ url: URL) -> Bool {
        url.deletingLastPathComponent().standardizedFileURL == cacheFolder.standardizedFileURL
    }

    func start() {
        stop()
        lastChange = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount
        let types = pb.types ?? []
        guard types.contains(.png) || types.contains(.tiff),
              !types.contains(.fileURL), !types.contains(.html), !types.contains(.string),
              Self.screenshotToolRunning() else { return }
        guard let data = pb.data(forType: .png) ?? pb.data(forType: .tiff).flatMap(Self.pngData) else { return }
        debugLog.notice("screenshots: clipboard image \(data.count, privacy: .public) bytes")
        if let url = save(data) { onScreenshot?(url) }
    }

    private static func pngData(_ tiff: Data) -> Data? {
        NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }

    private func save(_ data: Data) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.cacheFolder, withIntermediateDirectories: true)
        // Keep only the last few clipboard shots.
        if let old = try? fm.contentsOfDirectory(at: Self.cacheFolder, includingPropertiesForKeys: [.creationDateKey]) {
            let sorted = old.sorted {
                ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
                    > ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
            }
            sorted.dropFirst(4).forEach { try? fm.removeItem(at: $0) }
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let url = Self.cacheFolder.appendingPathComponent("Ekran Resmi \(formatter.string(from: Date())).png")
        return (try? data.write(to: url)) != nil ? url : nil
    }

    /// True while `screencapture` or its UI helper is alive.
    static func screenshotToolRunning() -> Bool {
        if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.screencaptureui").isEmpty == false {
            return true
        }
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return false }
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var name = [CChar](repeating: 0, count: 64)
        for pid in pids.prefix(Int(max(n, 0))) where pid > 0 {
            if proc_name(pid, &name, UInt32(name.count)) > 0 {
                let s = String(cString: name)
                if s == "screencapture" || s == "screencaptureui" { return true }
            }
        }
        return false
    }
}

extension ScreenshotActions {
    /// Moves a clipboard screenshot from the cache into the screenshot folder.
    static func saveToFolder(_ url: URL) -> URL? {
        let dest = ScreenshotMonitor.screenshotFolder().appendingPathComponent(url.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
            return dest
        } catch {
            return nil
        }
    }
}
