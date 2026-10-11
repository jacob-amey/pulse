import SwiftUI
import AppKit
import PulseCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: PulseStore?
    private var terminationSignal: DispatchSourceSignal?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        // AppKit's terminateLater loop must not hold the main dispatch queue while
        // the MainActor shutdown task waits to run. Enter termination from the run loop.
        source.setEventHandler { RunLoop.main.perform { NSApp.terminate(nil) } }
        source.resume()
        terminationSignal = source
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store else { return .terminateNow }
        Task { @MainActor in
            await store.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            for window in sender.windows where window.title.hasPrefix("Pulse") {
                window.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }
}
@main struct PulseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = PulseStore()
    var body: some Scene {
        // Menu-only or locked-session launches also need graceful shutdown.
        // Bind lifecycle as scenes are created, before any window appears.
        let _ = attachLifecycle()
        Window("Pulse", id: "dashboard") {
            Dashboard(store: store).frame(minWidth: 880, minHeight: 640)
        }
        .defaultSize(width: 1180, height: 830)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Pulse") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "Pulse", .applicationVersion: "1.0.0", .version: "4",
                        .credits: NSAttributedString(
                            string:
                                "Read-only monitoring for your Mac\nIndependent, local telemetry\nThird-party notices are included with Pulse."
                        ),
                    ])
                }
            }
            CommandGroup(replacing: .appTermination) {
                Button("Quit Pulse") { store.quit() }.keyboardShortcut("q")
            }
            CommandGroup(after: .newItem) {
                OpenDashboardButton().keyboardShortcut("0", modifiers: .command)
            }
            CommandMenu("Monitoring") {
                Button(store.paused ? "Resume Monitoring" : "Pause Monitoring") {
                    store.paused.toggle()
                }.keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Export History as CSV…") {
                    store.saveExport(metrics: store.metrics, json: false)
                }
                Button("Export History as JSON…") {
                    store.saveExport(metrics: store.metrics, json: true)
                }
                Button("Export Diagnostics…") {
                    store.saveExport(metrics: [], json: true, diagnostic: true)
                }
            }
        }
        Settings { SettingsView(store: store) }
        MenuBarExtra {
            Text("Pulse 1.0.0").font(.headline)
            Text(
                "CPU \(store.formatted("cpu.utilization")) · RAM \(store.formatted("memory.percent"))"
            )
            OpenDashboardButton()
            SettingsLink { Text("Settings…") }
            Divider()
            Button(store.paused ? "Resume Monitoring" : "Pause Monitoring") {
                store.paused.toggle()
            }
            Button("Quit Pulse") { store.quit() }
        } label: {
            Image(nsImage: store.menuImage).accessibilityLabel(
                store.menuImage.accessibilityDescription ?? "Pulse")
        }
    }
    private func attachLifecycle() { delegate.store = store }
}
struct OpenDashboardButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Open Pulse") {
            openWindow(id: "dashboard")
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
