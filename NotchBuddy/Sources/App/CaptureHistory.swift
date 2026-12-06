#if !APPSTORE
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class CaptureHistory: ObservableObject {
    static let shared = CaptureHistory()
    static let keepDays = 30

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("HeyApex Eye/Captures", isDirectory: true)
    }

    enum Kind: Hashable {
        case zone
        case screen
        case annotated
    }

    struct Item: Identifiable, Hashable {
        let url: URL
        let date: Date
        let kind: Kind
        var id: URL { url }
    }

    @Published private(set) var items: [Item] = []

    private init() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        migrateLegacyCaptures()
        reload()
    }

    static func file(_ prefix: String, at date: Date = Date()) -> URL {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return folder.appendingPathComponent("\(prefix) \(f.string(from: date)).png")
    }

    func added(keeping: Set<URL> = []) {
        prune(keeping: keeping)
        reload()
    }

    func reload() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(
            at: Self.folder,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        items = files.filter { $0.pathExtension.lowercased() == "png" }.map { url in
            let name = url.deletingPathExtension().lastPathComponent
            let kind: Kind = name.hasSuffix(" annotated")
                ? .annotated
                : (name.hasPrefix("Screenshot ") ? .screen : .zone)
            let date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return Item(url: url, date: date, kind: kind)
        }.sorted { $0.date > $1.date }
    }

    private func prune(keeping: Set<URL>) {
        let limit = Date().addingTimeInterval(-Double(Self.keepDays) * 86_400)
        for item in items where item.date < limit && !keeping.contains(item.url) {
            try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
        }
    }

    private func migrateLegacyCaptures() {
        let fm = FileManager.default
        let oldTemp = fm.temporaryDirectory.appendingPathComponent("CoucouCaptures", isDirectory: true)
        if let files = try? fm.contentsOfDirectory(at: oldTemp, includingPropertiesForKeys: nil) {
            for f in files where f.pathExtension.lowercased() == "png" {
                let dest = Self.folder.appendingPathComponent(f.lastPathComponent)
                if !fm.fileExists(atPath: dest.path) {
                    try? fm.moveItem(at: f, to: dest)
                }
            }
        }
    }

    func open(_ item: Item) { NSWorkspace.shared.open(item.url) }
    func reveal(_ item: Item) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }

    func revealFolder() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.folder)
    }

    func copy(_ item: Item) {
        guard let png = try? Data(contentsOf: item.url) else { return }
        let board = NSPasteboard.general
        board.clearContents()
        let entry = NSPasteboardItem()
        entry.setData(png, forType: .png)
        if let tiff = NSImage(data: png)?.tiffRepresentation {
            entry.setData(tiff, forType: .tiff)
        }
        entry.setString(item.url.absoluteString, forType: .fileURL)
        board.writeObjects([entry])
    }

    func delete(_ item: Item) {
        try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
        reload()
    }

    private let thumbs = NSCache<NSURL, NSImage>()
    private struct Decoded: @unchecked Sendable { let image: CGImage }

    func thumbnail(_ url: URL) async -> NSImage? {
        if let cached = thumbs.object(forKey: url as NSURL) { return cached }
        let made = await Task.detached(priority: .utility) { () -> Decoded? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: 640,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                  ] as CFDictionary) else { return nil }
            return Decoded(image: cg)
        }.value
        guard let cg = made?.image else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        thumbs.setObject(image, forKey: url as NSURL)
        return image
    }
}

struct HubCapturesPage: View {
    @ObservedObject private var history = CaptureHistory.shared

    private struct DayGroup: Identifiable {
        let day: Date
        let items: [CaptureHistory.Item]
        var id: Date { day }
    }

    private var dayGroups: [DayGroup] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: history.items) { cal.startOfDay(for: $0.date) }
        return groups.keys.sorted(by: >).map { DayGroup(day: $0, items: groups[$0] ?? []) }
    }

    private func dayTitle(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    var body: some View {
        HubPageScaffold(
            title: "Screenshots",
            subtitle: "Every ⌘⇧S region capture and ⌘⇧2 full-screen shot, kept locally on your Mac for 30 days."
        ) {
            HStack(spacing: 8) {
                Button("Capture zone (⌘⇧S)") { ScreenCapture.shared.begin() }
                    .buttonStyle(HubButtonStyle())
                Button("Open folder") { history.revealFolder() }
                    .buttonStyle(HubButtonStyle(primary: true))
            }
        } content: {
            if history.items.isEmpty {
                HubCard {
                    HStack(spacing: 12) {
                        Image(systemName: "viewfinder")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(HubTheme.act)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("No screenshots in your 30-day vault yet")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(HubTheme.text)
                            Text("Press ⌘⇧S to select a region or ⌘⇧2 to capture the entire screen. Captures stay strictly on your Mac.")
                                .font(.system(size: 12))
                                .foregroundColor(HubTheme.secondary)
                        }
                    }
                }
            } else {
                ForEach(dayGroups) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        HubLabel(dayTitle(group.day))
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 210, maximum: 320), spacing: 14)],
                            alignment: .leading,
                            spacing: 14
                        ) {
                            ForEach(group.items) { item in
                                CaptureVaultTile(item: item)
                            }
                        }
                    }
                }
            }
        }
        .onAppear { history.reload() }
    }
}

private struct CaptureVaultTile: View {
    let item: CaptureHistory.Item
    @State private var image: NSImage?
    @State private var hover = false

    private var badge: String {
        switch item.kind {
        case .zone:      return "⌘⇧S"
        case .screen:    return "⌘⇧2"
        case .annotated: return "Annotated"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(HubTheme.card)
                    .overlay {
                        if let image {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .padding(6)
                        }
                    }
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(hover ? HubTheme.act.opacity(0.45) : HubTheme.line)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { CaptureHistory.shared.open(item) }
                    .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }

                if hover {
                    HStack(spacing: 4) {
                        HubIconButton(symbol: "doc.on.doc", help: "Copy image") {
                            CaptureHistory.shared.copy(item)
                        }
                        HubIconButton(symbol: "folder", help: "Show in Finder") {
                            CaptureHistory.shared.reveal(item)
                        }
                        HubIconButton(symbol: "trash", help: "Move to Trash") {
                            CaptureHistory.shared.delete(item)
                        }
                    }
                    .padding(5)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.68)))
                    .padding(6)
                }
            }
            HStack(spacing: 6) {
                Text(item.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(HubTheme.body)
                Spacer(minLength: 4)
                Text(badge)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundColor(HubTheme.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(HubTheme.line))
            }
        }
        .onHover { hover = $0 }
        .task(id: item.url) { image = await CaptureHistory.shared.thumbnail(item.url) }
    }
}
#endif
