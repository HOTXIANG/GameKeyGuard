import AppKit
import GameKeyGuardCore
import SwiftUI

private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep accessory (menu-bar-only) policy even when launched unbundled during development.
        NSApp.setActivationPolicy(.accessory)
    }
}

@main
struct GameKeyGuardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var controller = AppController()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(controller: controller)
        } label: {
            Image(nsImage: MenuBarIconRenderer.menuBarImage(for: controller.appState))
                .accessibilityLabel("GameKeyGuard")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(controller: controller)
        }
    }
}
