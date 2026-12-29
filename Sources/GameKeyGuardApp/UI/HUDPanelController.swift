import AppKit
import GameKeyGuardCore
import SwiftUI

@MainActor
final class HUDPanelController {
    private static let fadeInDuration: TimeInterval = 0.15
    private static let holdDurationMs: Int = 1_200
    private static let fadeOutDuration: TimeInterval = 0.25

    private var panel: NonActivatingHUDPanel?
    private var dismissTask: Task<Void, Never>?
    private var displayGeneration: UInt64 = 0

    func show(_ message: HUDMessage) {
        displayGeneration &+= 1
        let currentGeneration = displayGeneration
        dismissTask?.cancel()
        dismissTask = nil

        let panel = ensurePanel()
        let hostingView = NSHostingView(rootView: HUDContentView(message: message))
        let fittingSize = hostingView.fittingSize
        let size = NSSize(
            width: max(200, ceil(fittingSize.width)),
            height: max(48, ceil(fittingSize.height))
        )
        hostingView.frame = NSRect(origin: .zero, size: size)
        panel.contentView = hostingView

        positionTopCenter(panel: panel, size: size)

        if !panel.isVisible {
            panel.alphaValue = 0
        }
        // Never call makeKeyAndOrderFront — must not steal keyboard focus or exit fullscreen.
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeInDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }

        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Self.holdDurationMs))
            guard !Task.isCancelled else {
                return
            }
            self?.fadeOut(generation: currentGeneration)
        }
    }

    func hideImmediately() {
        displayGeneration &+= 1
        dismissTask?.cancel()
        dismissTask = nil
        panel?.orderOut(nil)
        panel?.alphaValue = 0
    }

    private func fadeOut(generation: UInt64) {
        guard generation == displayGeneration, let panel else {
            return
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.fadeOutDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.displayGeneration == generation else {
                    return
                }
                self.panel?.orderOut(nil)
            }
        })
    }

    private func ensurePanel() -> NonActivatingHUDPanel {
        if let panel {
            return panel
        }

        let created = NonActivatingHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 52),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.ignoresMouseEvents = true
        created.hasShadow = false
        created.level = .statusBar
        created.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle,
        ]
        created.isReleasedWhenClosed = false
        created.hidesOnDeactivate = false
        created.becomesKeyOnlyIfNeeded = false
        created.alphaValue = 0
        self.panel = created
        return created
    }

    private func positionTopCenter(panel: NSPanel, size: NSSize) {
        let screen = activeScreen()
        guard let screen else {
            panel.setContentSize(size)
            return
        }

        let visibleFrame = screen.visibleFrame
        let fullFrame = screen.frame
        let originX = floor(fullFrame.midX - size.width / 2)
        // Stay below menu bar whether it is currently visible or auto-hidden in fullscreen.
        let topAnchor = min(visibleFrame.maxY, fullFrame.maxY - 36)
        let originY = floor(topAnchor - size.height - 16)

        panel.setFrame(NSRect(x: originX, y: originY, width: size.width, height: size.height), display: true)
    }

    private func activeScreen() -> NSScreen? {
        if let main = NSScreen.main {
            return main
        }
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.screens.first
    }
}

private final class NonActivatingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct HUDContentView: View {
    let message: HUDMessage

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: message.isTypingMode ? "keyboard" : "shield.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(message.isTypingMode ? Color.orange : Color.green)

            VStack(alignment: .leading, spacing: 1) {
                Text(message.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !message.subtitle.isEmpty {
                    Text(message.subtitle)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.82))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                )
        )
        .fixedSize()
    }
}
