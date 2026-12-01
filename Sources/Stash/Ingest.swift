import AppKit
import UniformTypeIdentifiers

/// A file that landed on a shelf. `owned` = it lives in Stash's own cache.
struct Incoming {
    let url: URL
    let owned: Bool
}

enum Storage {
    static let root: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Stash/Drops", isDirectory: true)
    }()

    static func newFolder() -> URL {
        let url = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Shelves are not persisted, so everything cached by a previous run is garbage.
    static func purge() {
        try? FileManager.default.removeItem(at: root)
    }

    /// Files in temp locations (screenshot thumbnail drags, app caches) can vanish
    /// right after the drop — those get copied into our cache.
    static func isVolatile(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        let prefixes = ["/var/folders/", "/private/var/folders/", "/tmp/", "/private/tmp/"]
        return prefixes.contains { path.hasPrefix($0) } || path.contains("/TemporaryItems/")
    }

    static func uniqueURL(in dir: URL, name: String) -> URL {
        let fm = FileManager.default
        var candidate = dir.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var i = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)")
            i += 1
        }
        return candidate
    }

    static func sanitize(_ name: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        return s.isEmpty ? "Untitled" : s
    }

    static var stamp: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return f.string(from: Date())
    }
}

/// Turns anything dropped or pasted into files: real files, file promises
/// (Photos, Mail, browsers), raw images, web links (.webloc) and text (.txt).
@MainActor
enum Ingest {
    static let urlName = NSPasteboard.PasteboardType("public.url-name")
    static let jpeg = NSPasteboard.PasteboardType("public.jpeg")
    static let heic = NSPasteboard.PasteboardType("public.heic")

    static let readableTypes: [NSPasteboard.PasteboardType] = {
        var types: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .png, .tiff, jpeg, heic, .string]
        types += NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
        return types
    }()

    static func canRead(_ pb: NSPasteboard) -> Bool {
        guard let types = pb.types else { return false }
        return !Set(types).isDisjoint(with: readableTypes)
    }

    static func read(_ pb: NSPasteboard) -> (files: [Incoming], promises: [NSFilePromiseReceiver]) {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            return (urls.map(stabilize), [])
        }
        if let promises = pb.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver],
           !promises.isEmpty {
            return ([], promises)
        }
        var files: [Incoming] = []
        for item in pb.pasteboardItems ?? [] {
            if let f = image(from: item) ?? weblink(from: item) ?? text(from: item) {
                files.append(f)
            }
        }
        return (files, [])
    }

    static func stabilize(_ url: URL) -> Incoming {
        guard Storage.isVolatile(url) else { return Incoming(url: url, owned: false) }
        let dest = Storage.newFolder().appendingPathComponent(url.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: url, to: dest) // APFS clone — instant
            return Incoming(url: dest, owned: true)
        } catch {
            return Incoming(url: url, owned: false)
        }
    }

    private static func write(_ data: Data, name: String) -> Incoming? {
        let url = Storage.newFolder().appendingPathComponent(name)
        do {
            try data.write(to: url)
            return Incoming(url: url, owned: true)
        } catch {
            return nil
        }
    }

    private static func image(from item: NSPasteboardItem) -> Incoming? {
        let base = "Image \(Storage.stamp)"
        if let d = item.data(forType: .png) { return write(d, name: base + ".png") }
        if let d = item.data(forType: jpeg) { return write(d, name: base + ".jpg") }
        if let d = item.data(forType: heic) { return write(d, name: base + ".heic") }
        if let d = item.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: d),
           let png = rep.representation(using: .png, properties: [:]) {
            return write(png, name: base + ".png")
        }
        return nil
    }

    private static func weblink(from item: NSPasteboardItem) -> Incoming? {
        var raw = item.string(forType: .URL)
        if raw == nil, let s = item.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !s.contains(where: \.isWhitespace), s.lowercased().hasPrefix("http") {
            raw = s
        }
        guard let raw, let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }

        let title = item.string(forType: urlName)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = Storage.sanitize(String(((title?.isEmpty == false ? title : nil) ?? url.host ?? "Link").prefix(60)))
        guard let plist = try? PropertyListSerialization.data(fromPropertyList: ["URL": raw], format: .xml, options: 0) else { return nil }
        return write(plist, name: name + ".webloc")
    }

    private static func text(from item: NSPasteboardItem) -> Incoming? {
        guard let s = item.string(forType: .string) else { return nil }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let firstLine = trimmed.components(separatedBy: .newlines).first ?? ""
        let name = Storage.sanitize(String(firstLine.prefix(40)))
        return write(Data(s.utf8), name: name + ".txt")
    }
}
