import AppKit
import SwiftUI

/// Dev aids:
///   `Stash --demo file…`      every shelf state side by side, for visual review
///   `Stash --showcase file…`  a clean composition on a full-screen backdrop, for README shots
@MainActor
enum DemoMode {
    private static var backdrop: NSWindow?

    static func runIfRequested() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--showcase") {
            showcase(args[(i + 1)...].map { URL(fileURLWithPath: $0) })
            return
        }
        guard let i = args.firstIndex(of: "--demo") else { return }
        let urls = args[(i + 1)...].map { URL(fileURLWithPath: $0) }
        guard let screen = NSScreen.main?.visibleFrame else { return }
        let y = screen.midY
        let x0 = screen.minX + 200

        let manager = ShelfManager.shared
        let single = manager.makeShelf(at: NSPoint(x: x0, y: y))
        single.add(urls.prefix(1).map(Ingest.stabilize))

        let stack = manager.makeShelf(at: NSPoint(x: x0 + 280, y: y))
        stack.add(urls.map(Ingest.stabilize))

        let hover = manager.makeShelf(at: NSPoint(x: x0 + 560, y: y))
        hover.add(urls.map(Ingest.stabilize))

        let empty = manager.makeShelf(at: NSPoint(x: x0 + 840, y: y))
        let targeted = manager.makeShelf(at: NSPoint(x: x0 + 840, y: y - 300))

        let expanded = manager.makeShelf(at: NSPoint(x: x0 + 1180, y: y + 60))
        expanded.add(urls.map(Ingest.stabilize))

        onMain(after: 0.8) {
            withAnimation { hover.shelf.hoveringStack = true }
            targeted.setTargeted(true)
            expanded.setExpanded(true)
            _ = empty
            stack.showToast("Copied 3", symbol: "doc.on.doc.fill")
        }
    }

    private static func showcase(_ urls: [URL]) {
        guard let screen = NSScreen.main, urls.count >= 3 else { return }
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Wallpaper())
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        backdrop = window

        // Keep the composition away from the real cursor so nothing renders hovered.
        let mouseY = NSEvent.mouseLocation.y
        let c = NSPoint(x: screen.frame.midX,
                        y: mouseY > screen.frame.midY ? screen.frame.midY - 220 : screen.frame.midY + 260)
        let manager = ShelfManager.shared
        let items = urls.map(Ingest.stabilize)

        manager.makeShelf(at: NSPoint(x: c.x - 560, y: c.y)).add([items[0]])
        let stack = manager.makeShelf(at: NSPoint(x: c.x - 290, y: c.y))
        stack.add(Array(items.prefix(3)))
        let targeted = manager.makeShelf(at: NSPoint(x: c.x - 20, y: c.y))
        let expanded = manager.makeShelf(at: NSPoint(x: c.x + 330, y: c.y))
        expanded.add(items)

        onMain(after: 0.9) {
            withAnimation { stack.shelf.hoveringStack = true }
            targeted.setTargeted(true)
            expanded.setExpanded(true)
        }
    }

    private struct Wallpaper: View {
        var body: some View {
            ZStack {
                LinearGradient(colors: [Color(red: 0.06, green: 0.13, blue: 0.26),
                                        Color(red: 0.16, green: 0.38, blue: 0.58),
                                        Color(red: 0.93, green: 0.58, blue: 0.38)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(Color(red: 1.0, green: 0.78, blue: 0.52).opacity(0.5))
                    .frame(width: 760).blur(radius: 150).offset(x: 460, y: 280)
                Circle().fill(Color(red: 0.30, green: 0.72, blue: 0.86).opacity(0.42))
                    .frame(width: 640).blur(radius: 160).offset(x: -520, y: -240)
            }
            .ignoresSafeArea()
        }
    }
}
