import AppKit
import Carbon.HIToolbox
import QuickLookUI
import SwiftUI

@MainActor
final class ShelfController: NSObject {
    let shelf = Shelf()
    let panel: ShelfPanel
    var onClose: ((ShelfController) -> Void)?

    private var dropView: ShelfDropView?
    private var closing = false
    private var lastClicked: UUID?
    private var previewURLs: [URL] = []
    private var sharePicker: NSSharingServicePicker?

    private static let promiseQueue: OperationQueue = {
        let q = OperationQueue()
        q.qualityOfService = .userInitiated
        return q
    }()

    override init() {
        panel = ShelfPanel(size: Self.windowSize(for: Layout.collapsed))
        super.init()
        panel.controller = self
        let view = ShelfDropView(controller: self)
        dropView = view
        panel.contentView = view
    }

    static func windowSize(for card: CGSize) -> CGSize {
        CGSize(width: card.width + Layout.margin * 2, height: card.height + Layout.margin * 2)
    }

    // MARK: - Presentation

    func present(centeredAt point: NSPoint) {
        let size = Self.windowSize(for: shelf.cardSize)
        let frame = NSRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                           width: size.width, height: size.height)
        panel.setFrame(clamp(frame), display: false)
        panel.orderFrontRegardless()
        // Render the hidden state first, otherwise SwiftUI has nothing to animate from.
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        onMain(after: 0.016) { [weak self] in
            guard let self else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) {
                self.shelf.appeared = true
            }
            self.shelf.revealed = true // parts cascade in with their own delays
            if self.shelf.items.isEmpty {
                onMain(after: 0.28) { [weak self] in self?.shelf.bounce += 1 }
            }
        }
    }

    func close() {
        guard !closing else { return }
        closing = true
        if QLPreviewPanel.sharedPreviewPanelExists(), let ql = QLPreviewPanel.shared(),
           ql.isVisible, ql.dataSource === self {
            ql.orderOut(nil)
        }
        withAnimation(.easeIn(duration: 0.16)) {
            shelf.appeared = false
        } completion: { [weak self] in
            guard let self else { return }
            self.panel.orderOut(nil)
            self.onClose?(self)
        }
    }

    /// Keeps the card fully on the screen it is on.
    private func clamp(_ frame: NSRect) -> NSRect {
        let card = frame.insetBy(dx: Layout.margin, dy: Layout.margin)
        let center = NSPoint(x: card.midX, y: card.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? panel.screen ?? NSScreen.main
        else { return frame }
        let visible = screen.visibleFrame.insetBy(dx: 6, dy: 6)
        var dx: CGFloat = 0, dy: CGFloat = 0
        if card.minX < visible.minX { dx = visible.minX - card.minX } else if card.maxX > visible.maxX { dx = visible.maxX - card.maxX }
        if card.minY < visible.minY { dy = visible.minY - card.minY } else if card.maxY > visible.maxY { dy = visible.maxY - card.maxY }
        return frame.offsetBy(dx: dx, dy: dy)
    }

    /// Resizes the window around the card, keeping the card's top edge and center fixed.
    private func setWindow(cardSize: CGSize) {
        let old = panel.frame
        let size = Self.windowSize(for: cardSize)
        let frame = NSRect(x: old.midX - size.width / 2, y: old.maxY - size.height,
                           width: size.width, height: size.height)
        panel.setFrame(clamp(frame), display: true)
    }

    /// Smoothly morphs the card: grow the (transparent) window first, animate the
    /// card in SwiftUI, then shrink the window to fit once the spring settles.
    private func transitionCard(to size: CGSize, expanded: Bool) {
        let current = shelf.cardSize
        setWindow(cardSize: CGSize(width: max(current.width, size.width), height: max(current.height, size.height)))
        onMain { [weak self] in
            guard let self else { return }
            withAnimation(.spring(response: 0.46, dampingFraction: 0.82)) {
                self.shelf.cardSize = size
                self.shelf.isExpanded = expanded
            } completion: { [weak self] in
                guard let self, self.shelf.cardSize == size else { return }
                self.setWindow(cardSize: size)
            }
        }
    }

    func toggleExpanded() { setExpanded(!shelf.isExpanded) }

    func setExpanded(_ on: Bool) {
        guard on != shelf.isExpanded else { return }
        if on && shelf.items.isEmpty { return }
        if !on { shelf.selection = [] }
        transitionCard(to: on ? Layout.expandedSize(itemCount: shelf.items.count) : Layout.collapsed, expanded: on)
    }

    private func refreshExpandedSize() {
        guard shelf.isExpanded else { return }
        let target = Layout.expandedSize(itemCount: shelf.items.count)
        if target != shelf.cardSize { transitionCard(to: target, expanded: true) }
    }

    // MARK: - Items

    func add(_ incoming: [Incoming]) {
        let existing = Set(shelf.items.map { $0.url.standardizedFileURL.path })
        var seen = existing
        let fresh = incoming.compactMap { inc -> ShelfItem? in
            let key = inc.url.standardizedFileURL.path
            guard !seen.contains(key) else { return nil }
            seen.insert(key)
            return ShelfItem(url: inc.url, owned: inc.owned)
        }
        guard !fresh.isEmpty else { return }
        shelf.summoned = false
        withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) {
            shelf.items.append(contentsOf: fresh)
        }
        shelf.dropPulse += 1
        fresh.forEach { $0.loadThumbnail() }
        refreshExpandedSize()
    }

    func ingest(_ pasteboard: NSPasteboard) {
        let (files, promises) = Ingest.read(pasteboard)
        add(files)
        receive(promises)
    }

    private func receive(_ promises: [NSFilePromiseReceiver]) {
        guard !promises.isEmpty else { return }
        let folder = Storage.newFolder()
        for promise in promises {
            shelf.pending += max(1, promise.fileNames.count)
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: Self.promiseQueue) { [weak self] url, error in
                onMain {
                    guard let self else { return }
                    self.shelf.pending = max(0, self.shelf.pending - 1)
                    if error == nil { self.add([Incoming(url: url, owned: true)]) }
                    self.closeIfAbandoned()
                }
            }
        }
        shelf.summoned = false
        // Guard against sources that never fulfil their promise.
        onMain(after: 30) { [weak self] in
            guard let self, self.shelf.pending > 0 else { return }
            self.shelf.pending = 0
            self.closeIfAbandoned()
        }
    }

    func remove(_ ids: Set<UUID>, closeWhenEmpty: Bool = true) {
        guard !ids.isEmpty else { return }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) {
            shelf.items.removeAll { ids.contains($0.id) }
            shelf.selection.subtract(ids)
        }
        if shelf.items.isEmpty && shelf.pending == 0 {
            if closeWhenEmpty { close() }
        } else {
            refreshExpandedSize()
        }
    }

    private func closeIfAbandoned() {
        if shelf.items.isEmpty && shelf.pending == 0 { close() }
    }

    private func items(for ids: [UUID]) -> [ShelfItem] {
        ids.compactMap { id in shelf.items.first { $0.id == id } }
    }

    private func urls(for ids: [UUID]) -> [URL] { items(for: ids).map(\.url) }

    /// Explicit ids → those; otherwise the selection; otherwise the whole shelf.
    private func targetIDs(_ ids: [UUID]? = nil) -> [UUID] {
        if let ids { return ids }
        if !shelf.selection.isEmpty { return shelf.items.map(\.id).filter(shelf.selection.contains) }
        return shelf.items.map(\.id)
    }

    // MARK: - Drop in

    func canAccept(_ info: NSDraggingInfo) -> Bool {
        if let source = info.draggingSource as? InteractiveNSView, source.shelfID == shelf.id { return false }
        return Ingest.canRead(info.draggingPasteboard)
    }

    func setTargeted(_ on: Bool) {
        guard shelf.isTargeted != on else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
            shelf.isTargeted = on
        }
        if on { shelf.bounce += 1 }
    }

    func performDrop(_ info: NSDraggingInfo) -> Bool {
        ingest(info.draggingPasteboard)
        setTargeted(false)
        return true
    }

    // MARK: - Drag out

    func payload(for ids: [UUID], maxSide: CGFloat) -> [DragPayload] {
        items(for: ids).map { DragPayload(id: $0.id, url: $0.url, image: DragImage.make(for: $0, maxSide: maxSide)) }
    }

    func dragIDs(from id: UUID) -> [UUID] {
        shelf.selection.contains(id) ? targetIDs() : [id]
    }

    func dragBegan(_ ids: Set<UUID>) {
        withAnimation(.easeOut(duration: 0.2)) { shelf.draggingOut = ids }
    }

    func dragEnded(_ ids: Set<UUID>, operation: NSDragOperation) {
        withAnimation(.easeOut(duration: 0.25)) { shelf.draggingOut = [] }
        guard !operation.isEmpty else { return }
        // A move/trash means the file is no longer where we point — always drop it.
        let gone = operation.contains(.move) || operation.contains(.delete)
        if gone || AppSettings.shared.removeAfterDragOut {
            remove(ids)
        }
    }

    // MARK: - Mouse

    func backgroundMouseDown() {
        if !shelf.selection.isEmpty {
            withAnimation(.easeOut(duration: 0.15)) { shelf.selection = [] }
        }
        panel.makeKey()
    }

    func stackClicked() {
        panel.makeKey()
        shelf.selection = []
    }

    func stackDoubleClicked() {
        if shelf.items.count == 1 { FileActions.open(urls(for: targetIDs())) } else { setExpanded(true) }
    }

    func tileClicked(_ id: UUID, event: NSEvent) {
        panel.makeKey()
        let flags = event.modifierFlags
        withAnimation(.easeOut(duration: 0.12)) {
            if flags.contains(.command) {
                shelf.selection.formSymmetricDifference([id])
            } else if flags.contains(.shift), let anchor = lastClicked {
                let order = shelf.items.reversed().map(\.id) // grid shows newest first
                if let a = order.firstIndex(of: anchor), let b = order.firstIndex(of: id) {
                    shelf.selection.formUnion(order[min(a, b)...max(a, b)])
                }
            } else {
                shelf.selection = [id]
            }
        }
        lastClicked = id
    }

    func tileDoubleClicked(_ id: UUID) {
        FileActions.open(urls(for: dragIDs(from: id)))
    }

    // MARK: - Keyboard

    func handleKeyDown(_ event: NSEvent) -> Bool {
        let cmd = event.modifierFlags.contains(.command)
        switch Int(event.keyCode) {
        case kVK_Space where !cmd:
            quickLook()
        case kVK_Delete, kVK_ForwardDelete:
            remove(Set(shelf.selection))
        case kVK_Return where !cmd:
            FileActions.open(urls(for: targetIDs()))
        case kVK_ANSI_A where cmd:
            if !shelf.isExpanded { setExpanded(true) }
            shelf.selection = Set(shelf.items.map(\.id))
        case kVK_ANSI_C where cmd:
            copyToPasteboard()
        case kVK_ANSI_V where cmd:
            ingest(.general)
        case kVK_ANSI_W where cmd:
            close()
        default:
            return false
        }
        return true
    }

    func escape() {
        if shelf.isExpanded { setExpanded(false) }
        else if shelf.items.isEmpty { close() }
        else { panel.resignKey() }
    }

    // MARK: - Actions

    func copyToPasteboard(_ ids: [UUID]? = nil) {
        let urls = urls(for: targetIDs(ids))
        guard !urls.isEmpty else { return }
        FileActions.copyToPasteboard(urls)
        showToast(urls.count == 1 ? "Copied" : "Copied \(urls.count)", symbol: "doc.on.doc.fill")
    }

    func quickLook(_ ids: [UUID]? = nil) {
        previewURLs = urls(for: targetIDs(ids))
        guard !previewURLs.isEmpty, let ql = QLPreviewPanel.shared() else { return }
        if ql.isVisible && ql.dataSource === self {
            ql.orderOut(nil)
            return
        }
        NSApp.activate()
        panel.makeKey()
        ql.makeKeyAndOrderFront(nil)
        ql.reloadData()
    }

    func compress(_ ids: [UUID]? = nil) {
        let targets = targetIDs(ids)
        let urls = urls(for: targets)
        guard !urls.isEmpty else { return }
        withAnimation { shelf.pending += 1 }
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Result { try FileActions.makeZip(urls) }
            await MainActor.run {
                guard let self else { return }
                withAnimation { self.shelf.pending = max(0, self.shelf.pending - 1) }
                switch result {
                case .success(let zip):
                    self.add([Incoming(url: zip, owned: true)])
                    self.remove(Set(targets), closeWhenEmpty: false)
                    self.showToast("Archive ready", symbol: "doc.zipper")
                case .failure:
                    self.showToast("Couldn't compress", symbol: "exclamationmark.triangle.fill")
                }
            }
        }
    }

    func saveToDownloads(_ ids: [UUID]? = nil) {
        let urls = urls(for: targetIDs(ids))
        guard !urls.isEmpty else { return }
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        Task.detached(priority: .userInitiated) { [weak self] in
            let done = FileActions.copyItems(urls, to: dir)
            await MainActor.run {
                if done == urls.count {
                    self?.showToast("Saved to Downloads", symbol: "arrow.down.circle.fill")
                } else {
                    self?.showToast("Saved \(done) of \(urls.count)", symbol: "exclamationmark.triangle.fill")
                }
            }
        }
    }

    func moveToFolder(_ ids: [UUID]? = nil) {
        let targets = items(for: targetIDs(ids))
        guard !targets.isEmpty else { return }
        let open = NSOpenPanel()
        open.canChooseFiles = false
        open.canChooseDirectories = true
        open.canCreateDirectories = true
        open.prompt = "Move"
        open.message = "Where should \(Fmt.files(targets.count)) go?"
        open.level = .modalPanel
        NSApp.activate()
        open.begin { [weak self] response in
            guard response == .OK, let dir = open.url, let self else { return }
            var moved = 0
            for item in targets {
                guard let index = self.shelf.items.firstIndex(where: { $0.id == item.id }) else { continue }
                let dest = Storage.uniqueURL(in: dir, name: item.url.lastPathComponent)
                guard (try? FileManager.default.moveItem(at: item.url, to: dest)) != nil else { continue }
                let replacement = ShelfItem(url: dest, owned: false)
                replacement.thumbnail = item.thumbnail
                replacement.thumbnailIsIcon = item.thumbnailIsIcon
                self.shelf.items[index] = replacement
                moved += 1
            }
            self.shelf.selection = []
            self.showToast(moved == targets.count ? "Moved" : "Moved \(moved) of \(targets.count)",
                           symbol: "folder.fill")
        }
    }

    func showToast(_ text: String, symbol: String = "checkmark.circle.fill") {
        let toast = Toast(text: text, symbol: symbol)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { shelf.toast = toast }
        onMain(after: 1.8) { [weak self] in
            guard let self, self.shelf.toast == toast else { return }
            withAnimation(.easeOut(duration: 0.25)) { self.shelf.toast = nil }
        }
    }

    // MARK: - Menus

    /// Chevron menu (and right click on the stack): acts on selection or the whole shelf.
    func actionsMenu(for ids: [UUID]? = nil) -> NSMenu {
        let targets = targetIDs(ids)
        let urls = urls(for: targets)
        let has = !urls.isEmpty
        let menu = NSMenu()
        menu.autoenablesItems = false

        menu.addItem(ClosureMenuItem("Open", symbol: "arrow.up.forward.app", enabled: has) { FileActions.open(urls) })
        menu.addItem(ClosureMenuItem("Quick Look", symbol: "eye", key: " ", modifiers: [], enabled: has) { [weak self] in
            self?.quickLook(targets)
        })
        menu.addItem(ClosureMenuItem("Show in Finder", symbol: "folder", enabled: has) { FileActions.reveal(urls) })
        menu.addItem(.separator())

        if has {
            let picker = NSSharingServicePicker(items: urls)
            sharePicker = picker
            menu.addItem(picker.standardShareMenuItem)
        }
        menu.addItem(ClosureMenuItem("AirDrop", symbol: "dot.radiowaves.left.and.right", enabled: has) { FileActions.airDrop(urls) })
        menu.addItem(ClosureMenuItem("Copy", symbol: "doc.on.doc", key: "c", enabled: has) { [weak self] in
            self?.copyToPasteboard(targets)
        })
        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem("Compress to ZIP", symbol: "doc.zipper", enabled: has) { [weak self] in
            self?.compress(targets)
        })
        menu.addItem(ClosureMenuItem("Save a Copy to Downloads", symbol: "arrow.down.circle", enabled: has) { [weak self] in
            self?.saveToDownloads(targets)
        })
        menu.addItem(ClosureMenuItem("Move to Folder…", symbol: "folder.badge.plus", enabled: has) { [weak self] in
            self?.moveToFolder(targets)
        })
        menu.addItem(.separator())

        if !shelf.items.isEmpty {
            let title = shelf.isExpanded ? "Collapse" : "Show All"
            let symbol = shelf.isExpanded ? "rectangle.compress.vertical" : "square.grid.2x2"
            menu.addItem(ClosureMenuItem(title, symbol: symbol) { [weak self] in self?.toggleExpanded() })
        }
        menu.addItem(ClosureMenuItem("Close Shelf", symbol: "xmark", key: "w") { [weak self] in self?.close() })
        return menu
    }

    /// Right click on a tile.
    func itemMenu(for id: UUID) -> NSMenu {
        let targets = dragIDs(from: id)
        let urls = urls(for: targets)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ClosureMenuItem("Open", symbol: "arrow.up.forward.app") { FileActions.open(urls) })
        menu.addItem(ClosureMenuItem("Quick Look", symbol: "eye", key: " ", modifiers: []) { [weak self] in
            self?.quickLook(targets)
        })
        menu.addItem(ClosureMenuItem("Show in Finder", symbol: "folder") { FileActions.reveal(urls) })
        menu.addItem(.separator())
        let picker = NSSharingServicePicker(items: urls)
        sharePicker = picker
        menu.addItem(picker.standardShareMenuItem)
        menu.addItem(ClosureMenuItem("Copy", symbol: "doc.on.doc", key: "c") { [weak self] in
            self?.copyToPasteboard(targets)
        })
        menu.addItem(ClosureMenuItem("Compress to ZIP", symbol: "doc.zipper") { [weak self] in self?.compress(targets) })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Remove from Shelf", symbol: "minus.circle", key: "\u{8}", modifiers: []) { [weak self] in
            self?.remove(Set(targets))
        })
        return menu
    }
}

// MARK: - Quick Look data source

extension ShelfController: QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { previewURLs.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { previewURLs[index] as NSURL }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: (any QLPreviewItem)!) -> NSRect {
        MainActor.assumeIsolated {
            guard let view = dropView, let window = view.window else { return .zero }
            let card = view.cardRect
            let thumb = NSRect(x: card.midX - 44, y: card.midY - 44, width: 88, height: 88)
            return window.convertToScreen(view.convert(thumb, to: nil))
        }
    }
}
