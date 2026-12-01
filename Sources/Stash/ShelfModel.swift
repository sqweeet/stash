import AppKit
import Observation
import QuickLookThumbnailing
import SwiftUI

enum Layout {
    /// Transparent room around the card for its shadow.
    static let margin: CGFloat = 50
    static let cornerRadius: CGFloat = 30
    static let collapsed = CGSize(width: 204, height: 212)

    static let header: CGFloat = 46
    static let footer: CGFloat = 54
    static let tile = CGSize(width: 94, height: 104)
    static let columns = 3
    static let gridSpacing: CGFloat = 8
    static let gridPadding: CGFloat = 12

    static var expandedWidth: CGFloat {
        CGFloat(columns) * tile.width + CGFloat(columns - 1) * gridSpacing + gridPadding * 2
    }

    static func expandedSize(itemCount: Int) -> CGSize {
        let rows = max(1, Int((Double(itemCount) / Double(columns)).rounded(.up)))
        let visible = min(rows, 3)
        var grid = CGFloat(visible) * tile.height + CGFloat(visible - 1) * gridSpacing + gridPadding * 2
        if rows > 3 { grid += tile.height * 0.45 } // peek of the next row hints at scrolling
        return CGSize(width: max(expandedWidth, collapsed.width), height: header + grid + footer)
    }
}

@MainActor
@Observable
final class ShelfItem: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let owned: Bool
    let byteSize: Int64?
    let icon: NSImage
    var thumbnail: NSImage?
    var thumbnailIsIcon = true

    init(url: URL, owned: Bool) {
        self.url = url
        self.owned = owned
        name = url.lastPathComponent
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey, .isPackageKey])
        let isFolder = (values?.isDirectory ?? false) && !(values?.isPackage ?? false)
        byteSize = isFolder ? nil : values?.fileSize.map(Int64.init)
        icon = NSWorkspace.shared.icon(forFile: url.path)
    }

    /// True when the thumbnail shows real content (image, PDF page, text), not a file icon.
    var hasContentThumbnail: Bool { thumbnail != nil && !thumbnailIsIcon }
    var displayImage: NSImage { thumbnail ?? icon }

    func loadThumbnail() {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 180, height: 180), scale: scale, representationTypes: .all
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            guard let rep else { return }
            let image = rep.nsImage
            let isIcon = rep.type == .icon
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    withAnimation(.easeOut(duration: 0.25)) {
                        self.thumbnail = image
                        self.thumbnailIsIcon = isIcon
                    }
                }
            }
        }
    }
}

struct Toast: Equatable {
    let id = UUID()
    let text: String
    let symbol: String
}

@MainActor
@Observable
final class Shelf {
    let id = UUID()
    var items: [ShelfItem] = []
    /// Files still arriving (promises, zipping).
    var pending = 0
    var isTargeted = false
    var isExpanded = false
    var appeared = false
    /// Drives the staggered entrance of header / body / footer after the card pops in.
    var revealed = false
    var cardSize = Layout.collapsed
    var selection: Set<UUID> = []
    var draggingOut: Set<UUID> = []
    var hoveringStack = false
    var dropPulse = 0
    var bounce = 0
    var toast: Toast?
    /// Opened by a shake and still empty — closes itself if nothing gets dropped.
    var summoned = false

    var totalBytes: Int64 { items.compactMap(\.byteSize).reduce(0, +) }

    var summary: String {
        if items.count == 1 { return items[0].name }
        let size = totalBytes > 0 ? " · " + Fmt.bytes(totalBytes) : ""
        return Fmt.files(items.count) + size
    }
}

enum Fmt {
    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let n10 = n % 10, n100 = n % 100
        if n10 == 1 && n100 != 11 { return one }
        if (2...4).contains(n10) && !(12...14).contains(n100) { return few }
        return many
    }

    static func files(_ n: Int) -> String { n == 1 ? "1 file" : "\(n) files" }

    static func bytes(_ b: Int64) -> String {
        b.formatted(.byteCount(style: .file).locale(Locale(identifier: "en_US")))
    }
}

/// Runs `work` on the main actor after `delay` seconds.
func onMain(after delay: TimeInterval = 0, _ work: @escaping @MainActor @Sendable () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        MainActor.assumeIsolated { work() }
    }
}
