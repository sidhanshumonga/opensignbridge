import AppKit
import OSBCore
import SwiftUI

extension Notification.Name {
    static let osbShowMainWindow = Notification.Name("org.opensignbridge.showMainWindow")
}

/// Opening the app again (Finder, Spotlight, `open`) shows the main window. The menu-bar icon can be
/// hidden behind the notch or a crowded menu bar, so the window must always be reachable this way.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NotificationCenter.default.post(name: .osbShowMainWindow, object: nil)
        return true
    }
}

@main
struct OpenSignBridgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    /// Replay and self-test runs are driven by scripts; they shouldn't pop windows.
    static let isHeadless = ["--check-skydive-draft", "--replay", "--ax-selftest", "--probe-invoke", "--deliver"].contains { CommandLine.arguments.contains($0) }

    var body: some Scene {
        Window("OpenSignBridge", id: "main") {
            MenuView()
                .environmentObject(model)
                .onAppear { NSApp.activate() }
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(Self.isHeadless ? .suppressed : .presented)

        MenuBarExtra {
            MenuView().environmentObject(model)
        } label: {
            MenuBarLabel(isActive: model.isActive)
        }
        .menuBarExtraStyle(.window)

        Window("OpenSignBridge Vocabulary", id: "vocabulary") {
            VocabularyView().environmentObject(model)
        }
        .defaultSize(width: 900, height: 620)
    }
}

/// The status-item label lives as long as the app, so it owns the "show main window" handler.
private struct MenuBarLabel: View {
    let isActive: Bool
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: isActive ? "hand.raised.fill" : "hand.raised")
            .onReceive(NotificationCenter.default.publisher(for: .osbShowMainWindow)) { _ in
                openWindow(id: "main")
                NSApp.activate()
            }
    }
}
