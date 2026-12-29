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
            Image(systemName: menuBarIconName)
                .accessibilityLabel("GameKeyGuard")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(controller: controller)
        }
    }

    private var menuBarIconName: String {
        switch controller.appState {
        case .gamingActive:
            return "shield.fill"
        case .typingInGame:
            return "keyboard"
        case .idle, .paused:
            return "shield"
        }
    }
}
