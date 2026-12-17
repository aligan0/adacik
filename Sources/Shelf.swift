import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Model

/// Files parked on the island. Only references are kept; files are never copied or moved.
@MainActor
final class ShelfModel: ObservableObject {
    @Published private(set) var items: [URL] = []
    /// A file is being dragged out of the shelf right now.
    var isDraggingOut = false

    private let key = "shelfItems"

    init(persist: Bool = true) {
        guard persist else { return }
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        items = paths.map { URL(fileURLWithPath: $0) }
        prune()
    }

    func add(_ urls: [URL]) {
        let fresh = urls.map(\.standardizedFileURL).filter { !items.contains($0) }
        guard !fresh.isEmpty else { return }
        items.append(contentsOf: fresh)
        var added = addedDates
        for u in fresh { added[u.path] = Date().timeIntervalSince1970 }
        addedDates = added
        save()
    }

    /// When each entry was put on the shelf (for automatic clearing).
    private var addedDates: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: "shelfAdded") as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "shelfAdded") }
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
        save()
    }

    func clear() {
        items.removeAll()
        save()
    }

    /// Drops entries whose files were deleted or moved away.
    func prune() {
        let hours = Prefs.shelfAutoClearHours
        let added = addedDates
        let now = Date().timeIntervalSince1970
        let kept = items.filter { url in
            guard FileManager.default.fileExists(atPath: url.path) else { return false }
            guard hours > 0 else { return true }
            // Entries from before this setting existed count as added now.
            let t = added[url.path] ?? now
            return now - t < Double(hours) * 3600
        }
        if kept.count != items.count { items = kept; save() }
        if hours > 0 { addedDates = added.filter { k, _ in kept.contains { $0.path == k } }.merging(
            Dictionary(uniqueKeysWithValues: kept.filter { added[$0.path] == nil }.map { ($0.path, now) })) { a, _ in a } }
    }

    func open(_ url: URL) { NSWorkspace.shared.open(url) }
    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }

    private func save() {
        UserDefaults.standard.set(items.map(\.path), forKey: key)
    }

    static func fileURLs(from providers: [NSItemProvider]) async -> [URL] {
        var urls: [URL] = []
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            let url: URL? = await withCheckedContinuation { cont in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in cont.resume(returning: url) }
            }
            if let url, url.isFileURL { urls.append(url) }
        }
        return urls
    }

    #if SNAPSHOT
    func loadPreview(_ urls: [URL]) { items = urls }
    #endif
}

// MARK: - Views

/// Expanded shelf: drop zones while dragging, otherwise the parked files.
struct ShelfView: View {
    @ObservedObject var shelf: ShelfModel
    let dropping: Bool

    @State private var overShelf = false
    @State private var overAirDrop = false

    var body: some View {
        Group {
            if dropping {
                HStack(spacing: 10) {
                    dropZone(icon: "tray.and.arrow.down.fill", title: "Rafa bırak", active: overShelf)
                        .fileDrop(isTargeted: $overShelf) { shelf.add($0) }
                    dropZone(icon: "dot.radiowaves.up.forward", title: "AirDrop", active: overAirDrop)
                        .frame(width: 130)
                        .fileDrop(isTargeted: $overAirDrop) { shelf.airDrop($0) }
                }
            } else if shelf.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.system(size: 22))
                    Text("Dosyaları buraya, çentiğe sürükle")
                        .font(.system(size: 11.5, weight: .medium))
                    Text("Raftan alıp istediğin yere bırakabilirsin")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.35))
                }
                .foregroundStyle(.white.opacity(0.55))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(dashed(active: false))
                .fileDrop { shelf.add($0) }
            } else {
                HStack(spacing: 10) {
                    HorizontalScroll {
                        HStack(spacing: 6) {
                            ForEach(shelf.items, id: \.self) { url in
                                ShelfItemView(url: url, shelf: shelf)
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .frame(maxHeight: .infinity)
                    .fileDrop { shelf.add($0) }
                    VStack(spacing: 6) {
                        Button { shelf.airDrop(shelf.items) } label: {
                            Image(systemName: "dot.radiowaves.up.forward")
                        }
                        .buttonStyle(IconButtonStyle(size: 13, box: 30))
                        .help("Hepsini AirDrop ile gönder")
                        Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { shelf.clear() } } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(IconButtonStyle(size: 12, box: 30))
                        .help("Rafı temizle")
                    }
                }
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 12)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: overShelf)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: overAirDrop)
    }

    private func dropZone(icon: String, title: String, active: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .medium))
                .symbolEffect(.bounce, value: active)
            Text(title).font(.system(size: 11.5, weight: .semibold))
        }
        .foregroundStyle(active ? Color.accentColor : .white.opacity(0.7))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(dashed(active: active))
        .scaleEffect(active ? 1.03 : 1)
    }

    private func dashed(active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(active ? Color.accentColor : Color.white.opacity(0.25),
                          style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(active ? Color.accentColor.opacity(0.15) : Color.white.opacity(0.04)))
    }
}

extension View {
    /// Accepts dropped files. Skipped in snapshot renders, which cannot draw drop targets.
    @MainActor @ViewBuilder
    func fileDrop(isTargeted: Binding<Bool>? = nil, perform: @escaping @MainActor ([URL]) -> Void) -> some View {
        if RenderMode.snapshot {
            self
        } else {
            onDrop(of: [.fileURL], isTargeted: isTargeted) { providers in
                Task { @MainActor in perform(await ShelfModel.fileURLs(from: providers)) }
                return true
            }
        }
    }
}

private struct HorizontalScroll<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        if RenderMode.snapshot {
            content.frame(maxWidth: .infinity, alignment: .leading).clipped()
        } else {
            ScrollView(.horizontal, showsIndicators: false) { content }
        }
    }
}

private struct ShelfItemView: View {
    let url: URL
    @ObservedObject var shelf: ShelfModel
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 3) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 40, height: 40)
            Text(url.lastPathComponent)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .truncationMode(.middle)
                .frame(width: 64, height: 26, alignment: .top)
        }
        .padding(.top, 6)
        .frame(width: 70)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(hovering ? 0.1 : 0)))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { shelf.remove(url) } } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.85), Color(white: 0.3))
                }
                .buttonStyle(.plain)
                .help("Raftan kaldır")
                .offset(x: 2, y: -2)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { shelf.open(url) }
        .onDrag {
            shelf.isDraggingOut = true
            return NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
        }
        .contextMenu {
            Button("Aç") { shelf.open(url) }
            Button("Finder'da göster") { shelf.reveal(url) }
            Button("AirDrop ile gönder") { shelf.airDrop([url]) }
            Divider()
            Button("Raftan kaldır") { shelf.remove(url) }
        }
        .help(url.path)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}
