import AppKit
import Foundation
import GameKeyGuardCore
import os

@MainActor
public final class WorkspaceObserver {
    public var onForegroundChanged: ((ProcessDescriptor, Bool, Bool) -> Void)?
    public var onWillSleepOrLock: (() -> Void)?
    public var onDidWake: ((ProcessDescriptor?) -> Void)?

    public var lastExternalApp: ProcessDescriptor? {
        externalAppTracker.lastExternalApp
    }

    private let ownPID: Int32
    private let ownBundleID: String?
    private var externalAppTracker: ExternalAppTracker
    private var isSettingsWindowFocused = false
    private let observerBag = ObserverBag()

    public init(ownPID: Int32, ownBundleID: String?) {
        self.ownPID = ownPID
        self.ownBundleID = ownBundleID
        self.externalAppTracker = ExternalAppTracker(ownPID: ownPID, ownBundleID: ownBundleID)
    }

    public func start() {
        guard observerBag.isEmpty else {
            return
        }

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let distributedCenter = DistributedNotificationCenter.default()

        let workspaceTokens: [NSObjectProtocol] = [
            workspaceCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication else {
                    return
                }
                MainActor.assumeIsolated {
                    self?.handleActivatedApplication(app)
                }
            },
            workspaceCenter.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.onWillSleepOrLock?()
                }
            },
            workspaceCenter.addObserver(
                forName: NSWorkspace.screensDidSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.onWillSleepOrLock?()
                }
            },
            workspaceCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleWakeOrUnlock()
                }
            },
            workspaceCenter.addObserver(
                forName: NSWorkspace.screensDidWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleWakeOrUnlock()
                }
            },
        ]

        let distributedTokens: [NSObjectProtocol] = [
            distributedCenter.addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.onWillSleepOrLock?()
                }
            },
            distributedCenter.addObserver(
                forName: Notification.Name("com.apple.screenIsUnlocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleWakeOrUnlock()
                }
            },
        ]

        observerBag.store(workspaceTokens: workspaceTokens, distributedTokens: distributedTokens)

        if let frontmost = NSWorkspace.shared.frontmostApplication {
            handleActivatedApplication(frontmost)
        }
    }

    public func stop() {
        observerBag.removeAll()
    }

    public func notifySettingsWindowFocused(_ focused: Bool) {
        guard focused != isSettingsWindowFocused else {
            return
        }
        isSettingsWindowFocused = focused
        let selfDescriptor = makeSelfDescriptor()
        onForegroundChanged?(selfDescriptor, true, focused)
    }

    // MARK: - Helpers

    private func handleActivatedApplication(_ app: NSRunningApplication) {
        let descriptor = buildDescriptor(for: app)
        let result = externalAppTracker.recordActivation(descriptor)
        if result.isSelf {
            onForegroundChanged?(descriptor, true, isSettingsWindowFocused)
        } else {
            isSettingsWindowFocused = false
            onForegroundChanged?(descriptor, false, false)
        }
    }

    private func handleWakeOrUnlock() {
        guard let frontmost = NSWorkspace.shared.frontmostApplication else {
            onDidWake?(nil)
            return
        }

        let descriptor = buildDescriptor(for: frontmost)
        let result = externalAppTracker.recordActivation(descriptor)
        if result.isSelf {
            onDidWake?(nil)
        } else {
            isSettingsWindowFocused = false
            onDidWake?(descriptor)
        }
    }

    private func isSelfApplication(_ app: NSRunningApplication) -> Bool {
        if app.processIdentifier == ownPID {
            return true
        }
        if let ownBundleID, !ownBundleID.isEmpty, let bundleID = app.bundleIdentifier {
            return bundleID.caseInsensitiveCompare(ownBundleID) == .orderedSame
        }
        return false
    }

    private func buildDescriptor(for app: NSRunningApplication) -> ProcessDescriptor {
        let pid = app.processIdentifier
        let bundleIdentifier = app.bundleIdentifier
        let localizedName = app.localizedName ?? bundleIdentifier ?? "Unknown"
        let executablePath = app.executableURL?.path
        let bundlePath = app.bundleURL?.path
        let categoryType = app.bundleURL.flatMap {
            Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        }

        if isSelfApplication(app) {
            return ProcessDescriptor(
                pid: pid,
                bundleIdentifier: bundleIdentifier,
                localizedName: localizedName,
                executablePath: executablePath,
                bundlePath: bundlePath,
                categoryType: categoryType
            )
        }

        let probe = ProcessDescriptor(
            pid: pid,
            bundleIdentifier: bundleIdentifier,
            localizedName: localizedName,
            executablePath: executablePath,
            bundlePath: bundlePath,
            categoryType: categoryType
        )
        let includeWindowTitle = shouldReadWindowTitle(for: probe)

        return ProcessInspector.inspect(
            pid: pid,
            bundleIdentifier: bundleIdentifier,
            localizedName: localizedName,
            executablePath: executablePath,
            bundlePath: bundlePath,
            categoryType: categoryType,
            includeWindowTitle: includeWindowTitle
        )
    }

    private func shouldReadWindowTitle(for descriptor: ProcessDescriptor) -> Bool {
        if GameProcessClassifier.isGenericHostProcess(descriptor) {
            return true
        }
        if let execLower = descriptor.executablePath?.lowercased() {
            if execLower.contains("/minecraft/runtime/")
                || execLower.contains("/.minecraft/runtime/")
                || execLower.contains("/java-runtime-") {
                return true
            }
        }
        return false
    }

    private func makeSelfDescriptor() -> ProcessDescriptor {
        if let selfApp = NSRunningApplication(processIdentifier: ownPID) {
            return buildDescriptor(for: selfApp)
        }
        let fallbackName = (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? "GameKeyGuard"
        return ProcessDescriptor(
            pid: ownPID,
            bundleIdentifier: ownBundleID,
            localizedName: fallbackName
        )
    }
}

private final class ObserverBag: @unchecked Sendable {
    private struct Storage: @unchecked Sendable {
        var workspaceTokens: [NSObjectProtocol] = []
        var distributedTokens: [NSObjectProtocol] = []
    }

    private let lock = OSAllocatedUnfairLock(initialState: Storage())

    var isEmpty: Bool {
        lock.withLock {
            $0.workspaceTokens.isEmpty && $0.distributedTokens.isEmpty
        }
    }

    func store(workspaceTokens: [NSObjectProtocol], distributedTokens: [NSObjectProtocol]) {
        lock.withLockUnchecked {
            $0.workspaceTokens = workspaceTokens
            $0.distributedTokens = distributedTokens
        }
    }

    func removeAll() {
        let removed = lock.withLockUnchecked { storage -> Storage in
            let copy = storage
            storage.workspaceTokens.removeAll()
            storage.distributedTokens.removeAll()
            return copy
        }

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for token in removed.workspaceTokens {
            workspaceCenter.removeObserver(token)
        }

        let distributedCenter = DistributedNotificationCenter.default()
        for token in removed.distributedTokens {
            distributedCenter.removeObserver(token)
        }
    }

    deinit {
        removeAll()
    }
}
