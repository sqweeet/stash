import AppKit
import SwiftUI

struct DragPayload {
    let id: UUID
    let url: URL
    let image: NSImage
}

/// AppKit-backed hit area for SwiftUI: hover, click/double-click, context menu and
/// — the important part — multi-file drag *out* of the shelf into any app.
struct InteractiveRegion: NSViewRepresentable {
    var shelfID: UUID?
    var onHover: ((Bool) -> Void)?
    var onClick: ((NSEvent) -> Void)?
    var onDoubleClick: (() -> Void)?
    var dragItems: (() -> [DragPayload])?
    var onDragBegan: ((Set<UUID>) -> Void)?
    var onDragEnded: ((Set<UUID>, NSDragOperation) -> Void)?
    var menu: (() -> NSMenu?)?
    /// Left click pops the menu (used by the chevron button).
    var menuOnClick = false

    func makeNSView(context: Context) -> InteractiveNSView {
        let view = InteractiveNSView()
        view.config = self
        return view
    }

    func updateNSView(_ view: InteractiveNSView, context: Context) {
        view.config = self
    }
}

final class InteractiveNSView: NSView, NSDraggingSource {
    var config: InteractiveRegion?
    var shelfID: UUID? { config?.shelfID }

    private var mouseDownEvent: NSEvent?
    private var isDragging = false
    private var draggedIDs: Set<UUID> = []
    private var trackingArea: NSTrackingArea?
    private var hovering = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }

    private func setHover(_ on: Bool) {
        guard hovering != on else { return }
        hovering = on
        config?.onHover?(on)
    }

    override func mouseDown(with event: NSEvent) {
        if config?.menuOnClick == true, let menu = config?.menu?() {
            let origin = NSPoint(x: bounds.maxX - menu.size.width + 6, y: bounds.minY - 6)
            menu.popUp(positioning: nil, at: origin, in: self)
            setHover(false)
            return
        }
        mouseDownEvent = event
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent, !isDragging, let provider = config?.dragItems else { return }
        let dx = event.locationInWindow.x - down.locationInWindow.x
        let dy = event.locationInWindow.y - down.locationInWindow.y
        guard hypot(dx, dy) > 3 else { return }

        let payload = provider()
        guard !payload.isEmpty else { return }
        isDragging = true
        draggedIDs = Set(payload.map(\.id))

        let anchor = convert(down.locationInWindow, from: nil)
        let items: [NSDraggingItem] = payload.enumerated().map { index, p in
            let item = NSDraggingItem(pasteboardWriter: p.url as NSURL)
            let size = p.image.size
            let jitter = CGFloat(min(index, 4)) * 4
            let frame = NSRect(x: anchor.x - size.width / 2 + jitter,
                               y: anchor.y - size.height / 2 - jitter,
                               width: size.width, height: size.height)
            item.setDraggingFrame(frame, contents: p.image)
            return item
        }
        let session = beginDraggingSession(with: items, event: down, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .stack
        config?.onDragBegan?(draggedIDs)
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownEvent = nil }
        guard !isDragging, mouseDownEvent != nil else { return }
        if event.clickCount >= 2 {
            config?.onDoubleClick?()
        } else {
            config?.onClick?(event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard config?.menuOnClick != true else { return nil }
        return config?.menu?()
    }

    // MARK: NSDraggingSource

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        switch context {
        case .outsideApplication: [.copy, .move, .link, .generic, .delete]
        default: [.copy, .move, .generic]
        }
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        isDragging = false
        mouseDownEvent = nil
        let ids = draggedIDs
        draggedIDs = []
        config?.onDragEnded?(ids, operation)
    }
}

/// Background that moves the panel when dragged (the "grab anywhere" feel).
struct WindowDragArea: NSViewRepresentable {
    var onMouseDown: (() -> Void)?

    func makeNSView(context: Context) -> DragAreaView {
        let v = DragAreaView()
        v.onMouseDown = onMouseDown
        return v
    }

    func updateNSView(_ v: DragAreaView, context: Context) {
        v.onMouseDown = onMouseDown
    }

    final class DragAreaView: NSView {
        var onMouseDown: (() -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            onMouseDown?()
            window?.performDrag(with: event)
        }
    }
}
