import AppKit
import SwiftUI

@main
struct BurrowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let app = AppModel.shared

    var body: some Scene {
        WindowGroup("Burrow") {
            ContentView()
                .environment(app)
                .environment(Settings.shared)
                .frame(minWidth: 980, minHeight: 640)
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Mole") {
                ForEach(Array(Pane.allCases.enumerated()), id: \.element) { index, pane in
                    if index < 9 {
                        Button(pane.title) { app.selection = pane }
                            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    } else {
                        Button(pane.title) { app.selection = pane }
                    }
                }
                Divider()
                Button("Re-detect Mole") { app.refreshBinary() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra("Burrow", systemImage: "gauge.with.dots.needle.33percent") {
            MenuBarStatus()
                .environment(app)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Running from `swift run` has no bundle; make sure we still get a Dock icon and focus.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if UserDefaults.standard.bool(forKey: "selftest") {
            SelfTest.run()
        } else if let dir = UserDefaults.standard.string(forKey: "snapshotDir") {
            Snapshotter.run(into: dir)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
