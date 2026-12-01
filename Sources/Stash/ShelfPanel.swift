import AppKit
import Carbon.HIToolbox
import QuickLookUI
import SwiftUI

/// Borderless, non-activating floating panel: it can take drops and keyboard
/// focus without stealing activation from the app you are working in.
final class ShelfPanel: NSPanel {
    weak var controller: ShelfController?

    init(size: CGSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false // drawn by SwiftUI so it can animate with the card
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = false
        worksWhenModal = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, controller?.handleKeyDown(event) == true { return }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        controller?.escape()
    }

    // MARK: Quick Look

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = controller
        panel.delegate = controller
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Content view of the panel: hosts SwiftUI and is the drop destination.
final class ShelfDropView: NSView {
    unowned let controller: ShelfController

    init(controller: ShelfController) {
        self.controller = controller
        super.init(frame: .zero)
        let host = FirstMouseHostingView(rootView: ShelfRootView(shelf: controller.shelf, controller: controller))
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        registerForDraggedTypes(Ingest.readableTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Visible card in this view's coordinates (the rest is shadow margin).
    var cardRect: NSRect {
        let s = controller.shelf.cardSize
        return NSRect(x: (bounds.width - s.width) / 2, y: bounds.height - Layout.margin - s.height,
                      width: s.width, height: s.height)
    }

    private func evaluate(_ info: NSDraggingInfo) -> NSDragOperation {
        guard controller.canAccept(info) else {
            controller.setTargeted(false)
            return []
        }
        let p = convert(info.draggingLocation, from: nil)
        guard cardRect.insetBy(dx: -8, dy: -8).contains(p) else {
            controller.setTargeted(false)
            return []
        }
        controller.setTargeted(true)
        let mask = info.draggingSourceOperationMask
        if mask.contains(.copy) { return .copy }
        if mask.contains(.generic) { return .generic }
        if mask.contains(.link) { return .link }
        return mask.contains(.move) ? .move : []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { evaluate(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { evaluate(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { controller.setTargeted(false) }
    override func draggingEnded(_ sender: NSDraggingInfo) { controller.setTargeted(false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { evaluate(sender) != [] }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { controller.performDrop(sender) }
}
