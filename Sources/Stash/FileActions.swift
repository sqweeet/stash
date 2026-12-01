import AppKit

@MainActor
enum FileActions {
    static func open(_ urls: [URL]) {
        urls.forEach { NSWorkspace.shared.open($0) }
    }

    static func reveal(_ urls: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    static func copyToPasteboard(_ urls: [URL]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
    }

    static func airDrop(_ urls: [URL]) {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)
    }

    /// Copies files into `dir`, never overwriting. Returns how many succeeded.
    nonisolated static func copyItems(_ urls: [URL], to dir: URL) -> Int {
        var done = 0
        for url in urls {
            let dest = Storage.uniqueURL(in: dir, name: url.lastPathComponent)
            if (try? FileManager.default.copyItem(at: url, to: dest)) != nil { done += 1 }
        }
        return done
    }

    struct ZipError: Error {}

    /// Builds a .zip next to our cache. Several sources are staged as symlinks
    /// (zip follows them) so nothing gets duplicated on disk before compression.
    nonisolated static func makeZip(_ urls: [URL]) throws -> URL {
        let fm = FileManager.default
        let staging = Storage.newFolder()
        defer { try? fm.removeItem(at: staging) }

        var names: [String] = []
        for url in urls {
            let link = Storage.uniqueURL(in: staging, name: url.lastPathComponent)
            try fm.createSymbolicLink(at: link, withDestinationURL: url)
            names.append("./" + link.lastPathComponent)
        }

        let archiveName = urls.count == 1
            ? urls[0].deletingPathExtension().lastPathComponent + ".zip"
            : "Archive (\(Fmt.files(urls.count))).zip"
        let output = Storage.newFolder().appendingPathComponent(archiveName)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = staging
        process.arguments = ["-r", "-q", "-X", output.path] + names
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ZipError() }
        return output
    }
}

/// NSMenuItem that runs a closure — keeps menu building declarative.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, symbol: String? = nil, key: String = "", modifiers: NSEvent.ModifierFlags = [.command],
         enabled: Bool = true, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
        keyEquivalentModifierMask = modifiers
        isEnabled = enabled
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { handler() }
}

enum DragImage {
    /// Drag preview: content thumbnails get rounded corners like on the shelf.
    @MainActor
    static func make(for item: ShelfItem, maxSide: CGFloat) -> NSImage {
        let source = item.displayImage
        let isContent = item.hasContentThumbnail
        let s = source.size
        let scale = min(maxSide / max(s.width, 1), maxSide / max(s.height, 1))
        let size = isContent ? NSSize(width: s.width * scale, height: s.height * scale)
                             : NSSize(width: maxSide, height: maxSide)
        let radius = maxSide * 0.09
        return NSImage(size: size, flipped: false) { rect in
            if isContent {
                NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
            }
            source.draw(in: rect)
            return true
        }
    }
}
