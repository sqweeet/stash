import AppKit

@MainActor
final class ShelfManager {
    static let shared = ShelfManager()

    private(set) var shelves: [ShelfController] = []

    @discardableResult
    func makeShelf(at point: NSPoint, summoned: Bool = false) -> ShelfController {
        let controller = ShelfController()
        controller.shelf.summoned = summoned
        controller.onClose = { [weak self] closed in
            self?.shelves.removeAll { $0 === closed }
        }
        shelves.append(controller)
        controller.present(centeredAt: point)
        return controller
    }

    /// Shake detected during a drag: pop an empty shelf right under the cursor.
    func summonShelf(at point: NSPoint) {
        makeShelf(at: point, summoned: true)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    func dragSessionEnded() {
        guard AppSettings.shared.closeUnusedShelves else { return }
        // Give the drop (and promise delivery) a moment to land.
        onMain(after: 0.45) { [weak self] in
            guard let self else { return }
            for c in self.shelves where c.shelf.summoned && c.shelf.items.isEmpty && c.shelf.pending == 0 {
                c.close()
            }
        }
    }

    func newShelfAtCursor() {
        makeShelf(at: NSEvent.mouseLocation)
    }

    func newShelf(with urls: [URL]) {
        guard !urls.isEmpty else { return }
        makeShelf(at: NSEvent.mouseLocation).add(urls.map(Ingest.stabilize))
    }

    func newShelf(from pasteboard: NSPasteboard, at point: NSPoint? = nil) {
        makeShelf(at: point ?? NSEvent.mouseLocation).ingest(pasteboard)
    }

    func showAll() {
        shelves.forEach { $0.panel.orderFrontRegardless() }
    }

    func closeAll() {
        shelves.forEach { $0.close() }
    }
}
