import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView())
            host.sizingOptions = [.preferredContentSize]
            let w = NSWindow(contentViewController: host)
            w.title = "Stash"
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

struct SettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Hero()
            }

            Section("Shake") {
                Toggle("Open a shelf when you shake a dragged file", isOn: $settings.shakeEnabled)
                Picker("Shake strength", selection: $settings.sensitivity) {
                    ForEach(ShakeSensitivity.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(!settings.shakeEnabled)
            }

            Section("Shelf") {
                Toggle("Remove files from the shelf after dragging them out", isOn: $settings.removeAfterDragOut)
                Toggle("Close the shelf if nothing was dropped on it", isOn: $settings.closeUnusedShelves)
            }

            Section("Hotkey") {
                Toggle("New shelf under the cursor", isOn: $settings.hotKeyEnabled)
                LabeledContent("Shortcut") {
                    HotKeyRecorder(combo: $settings.hotKey)
                }
                .disabled(!settings.hotKeyEnabled)
            }

            Section {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { on in
                        do {
                            try LaunchAtLogin.set(on)
                            loginError = nil
                        } catch {
                            loginError = "Couldn't change it: \(error.localizedDescription). Move Stash to Applications and try again."
                        }
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }
                ))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Tip: you can also drop files on the menu bar icon. Space — Quick Look, ⌘C / ⌘V — copy and paste.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct Hero: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 3) {
                Text("Stash").font(.system(size: 20, weight: .bold, design: .rounded))
                Text("Drag a file and give the mouse a shake — a shelf pops up. Drop it there, then drag it wherever you need it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            ShakeIllustration()
        }
        .padding(.vertical, 4)
    }
}

/// Tiny looping demo of the gesture.
private struct ShakeIllustration: View {
    var body: some View {
        PhaseAnimator([0.0, -12, 12, -12, 12, 0, 0]) { x in
            ZStack {
                Image(systemName: "doc.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.accentColor.gradient)
                Image(systemName: "cursorarrow")
                    .font(.system(size: 14, weight: .semibold))
                    .offset(x: 9, y: 11)
            }
            .offset(x: x)
        } animation: { _ in
            .spring(response: 0.16, dampingFraction: 0.7)
        }
        .frame(width: 54, height: 44)
    }
}

struct HotKeyRecorder: View {
    @Binding var combo: KeyCombo
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(recording ? "Press shortcut…" : combo.display)
                .font(.system(.body, design: .rounded).weight(.medium))
                .frame(minWidth: 130)
        }
        .buttonStyle(.bordered)
        .tint(recording ? .accentColor : nil)
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        HotKeyCenter.shared.unregister()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stop()
                return nil
            }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !mods.subtracting(.shift).isEmpty else {
                NSSound.beep()
                return nil
            }
            combo = KeyCombo(keyCode: UInt32(event.keyCode), modifiers: mods)
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        HotKeyCenter.shared.apply()
    }
}
