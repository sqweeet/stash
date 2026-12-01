import AppKit

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()

    override init() {
        super.init()
        if let button = item.button {
            button.image = Glyph.menuBarImage()
            button.image?.accessibilityDescription = "Stash"

            // Drop files on the menu bar icon → new shelf right below it.
            let drop = StatusDropView(frame: button.bounds)
            drop.autoresizingMask = [.width, .height]
            drop.onDrop = { pasteboard in
                let frame = button.window?.frame ?? .zero
                let point = NSPoint(x: frame.midX, y: frame.minY - Layout.collapsed.height / 2 - 12)
                ShelfManager.shared.newShelf(from: pasteboard, at: point)
            }
            button.addSubview(drop)
        }
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let settings = AppSettings.shared
        let manager = ShelfManager.shared

        let newShelf = ClosureMenuItem("New Shelf", symbol: "plus.rectangle.on.rectangle") {
            manager.newShelfAtCursor()
        }
        if settings.hotKeyEnabled, let key = settings.hotKey.menuKeyEquivalent {
            newShelf.keyEquivalent = key
            newShelf.keyEquivalentModifierMask = settings.hotKey.modifiers
        } else {
            newShelf.keyEquivalent = ""
        }
        menu.addItem(newShelf)

        let clipboardHasContent = Ingest.canRead(.general)
        menu.addItem(ClosureMenuItem("New Shelf from Clipboard", symbol: "doc.on.clipboard", enabled: clipboardHasContent) {
            manager.newShelf(from: .general)
        })

        if !manager.shelves.isEmpty {
            menu.addItem(.separator())
            let count = manager.shelves.count
            menu.addItem(ClosureMenuItem("Show Shelves (\(count))", symbol: "rectangle.stack") { manager.showAll() })
            menu.addItem(ClosureMenuItem("Close All Shelves", symbol: "xmark.rectangle") { manager.closeAll() })
        }

        menu.addItem(.separator())
        let shake = ClosureMenuItem("Shake to Open a Shelf", symbol: "hand.wave") {
            settings.shakeEnabled.toggle()
        }
        shake.state = settings.shakeEnabled ? .on : .off
        menu.addItem(shake)
        menu.addItem(ClosureMenuItem("Settings…", symbol: "gearshape", key: ",") {
            SettingsWindowController.shared.show()
        })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Quit Stash", key: "q") { NSApp.terminate(nil) })
    }
}

/// The Stash mark: shelf silhouette as a rounded outline with a dot on its corner.
/// Same geometry as scripts/MakeIcon.swift.
enum Glyph {
    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            draw(in: NSRect(x: 2, y: 2, width: 13.5, height: 13.5), stroke: 1.7, dotRadius: 2.6, gap: 1.3)
            return true
        }
        image.isTemplate = true
        return image
    }

    static func draw(in box: NSRect, stroke: CGFloat, dotRadius: CGFloat, gap: CGFloat) {
        let rect = box.insetBy(dx: stroke / 2, dy: stroke / 2)
        let radius = rect.width * 0.30
        let k = radius * (1 - 0.7071)
        let center = NSPoint(x: rect.maxX - k, y: rect.maxY - k)

        NSGraphicsContext.saveGraphicsState()
        let clip = NSBezierPath(rect: box.insetBy(dx: -box.width, dy: -box.height))
        clip.appendOval(in: NSRect(x: center.x - dotRadius - gap, y: center.y - dotRadius - gap,
                                   width: (dotRadius + gap) * 2, height: (dotRadius + gap) * 2))
        clip.windingRule = .evenOdd
        clip.addClip()
        let outline = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        outline.lineWidth = stroke
        NSColor.black.setStroke()
        outline.stroke()
        NSGraphicsContext.restoreGraphicsState()

        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: center.x - dotRadius, y: center.y - dotRadius,
                                    width: dotRadius * 2, height: dotRadius * 2)).fill()
    }
}

/// Invisible to clicks (they reach the status button), visible to drags.
final class StatusDropView: NSView {
    var onDrop: ((NSPasteboard) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(Ingest.readableTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        Ingest.canRead(sender.draggingPasteboard) ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDrop?(sender.draggingPasteboard)
        return true
    }
}
