import AppKit

@main
enum StashMain {
    static func main() {
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.setActivationPolicy(.accessory)
            withExtendedLifetime(delegate) { app.run() }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = DragShakeMonitor()
    private var statusBar: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Storage.purge()
        statusBar = StatusBarController()

        monitor.onShake = { point in ShelfManager.shared.summonShelf(at: point) }
        monitor.onDragEnded = { ShelfManager.shared.dragSessionEnded() }
        monitor.start()

        HotKeyCenter.shared.onPress = { ShelfManager.shared.newShelfAtCursor() }
        HotKeyCenter.shared.apply()

        DemoMode.runIfRequested()

        if !UserDefaults.standard.bool(forKey: "didShowWelcome") {
            UserDefaults.standard.set(true, forKey: "didShowWelcome")
            SettingsWindowController.shared.show()
        }
    }

    /// `open -a Stash file…`, Finder “Open With”, or dropping on the app icon.
    func application(_ application: NSApplication, open urls: [URL]) {
        ShelfManager.shared.newShelf(with: urls)
    }

    /// Double-clicking the app while it runs opens Settings (there is no Dock icon).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return false
    }
}
