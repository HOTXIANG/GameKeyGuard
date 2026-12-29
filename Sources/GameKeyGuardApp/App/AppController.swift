import AppKit
import Carbon.HIToolbox
import Darwin
import Foundation
import GameKeyGuardCore
import Observation
import ServiceManagement

@MainActor
@Observable
final class AppController {
    private static let ruleLogThrottleMs: Int64 = 1_000

    private let configStore: ConfigStore
    private let snapshotStore: RecoverySnapshotStore
    private let hotKeyController: SymbolicHotKeyController
    private let romanSwitchController: TISRomanSwitchController
    private let inputSourceController: InputSourceController
    private let recoveryExecutor: RecoveryExecutor
    private let watchdogLauncher: WatchdogLauncher
    private let workspaceObserver: WorkspaceObserver
    private let eventTapManager: CGEventTapManager
    private let hudController: HUDPanelController

    private var stateMachine: StateMachine
    private var logBuffer = DiagnosticLogBuffer(capacity: 200)
    private var sigtermSource: DispatchSourceSignal?
    private var sigintSource: DispatchSourceSignal?
    private var willTerminateObserver: NSObjectProtocol?
    private var inputSourceChangedObserver: NSObjectProtocol?
    private var accessibilityPollTask: Task<Void, Never>?

    private var isShuttingDown = false
    private var isSettingsWindowFocused = false
    private var isDriftGuardEnabled = false
    private var savedTISRomanSwitchState: Int?
    private var activeSnapshotInputSourceID: String?
    private var lastRuleLogMs: [String: Int64] = [:]

    private(set) var config: AppConfig
    private(set) var appState: AppState
    private(set) var isAccessibilityTrusted: Bool
    private(set) var lastExternalApp: ProcessDescriptor?
    private(set) var lastExternalClassification: ClassificationResult?
    private(set) var activeGame: ProcessDescriptor?
    private(set) var disabledHotKeyIDs: [Int] = []
    private(set) var currentTISRomanSwitchState: Int = 0
    private(set) var isSymbolicHotKeysDegraded: Bool = false
    private(set) var availableInputSources: [InputSourceInfo] = []
    private(set) var currentInputSourceID: String?
    private(set) var diagnosticEntries: [DiagnosticEntry] = []
    private(set) var recoveredOnStartupMessage: String?
    private(set) var launchAtLoginError: String?
    private(set) var lastTapCreationFailed = false

    var isWatchdogRunning: Bool {
        watchdogLauncher.isRunning
    }

    var isTISRomanSwitchSuspendedByApp: Bool {
        savedTISRomanSwitchState == 1
    }

    var preGameInputSourceID: String? {
        stateMachine.preGameInputSourceID
    }

    var sessionTypingInputSourceID: String? {
        stateMachine.sessionTypingInputSourceID
    }

    var isRunningFromAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    var activeEnglishDisplayName: String {
        if let id = inputSourceController.resolveEnglishInputSourceID(preferred: config.englishInputSourceID) {
            return inputSourceController.displayName(for: id)
        }
        return "英文"
    }

    var activeTypingDisplayName: String {
        let resolved = inputSourceController.resolveTypingInputSourceID(
            preGameID: stateMachine.preGameInputSourceID,
            sessionID: stateMachine.sessionTypingInputSourceID,
            preferred: config.preferredTypingInputSourceID
        )
        let effectiveID = stateMachine.sessionTypingInputSourceID ?? resolved
        if let effectiveID {
            return inputSourceController.displayName(for: effectiveID)
        }
        return "拼音"
    }

    init() {
        let configStore = ConfigStore(fileURL: ConfigStore.defaultURL)
        let snapshotStore = RecoverySnapshotStore(fileURL: RecoverySnapshotStore.defaultURL)
        let hotKeyController = SymbolicHotKeyController()
        let romanSwitchController = TISRomanSwitchController()
        let inputSourceController = InputSourceController()
        let recoveryExecutor = RecoveryExecutor(
            hotKeyController: hotKeyController,
            romanSwitchController: romanSwitchController,
            inputSourceController: inputSourceController
        )
        let watchdogLauncher = WatchdogLauncher(snapshotURL: snapshotStore.fileURL)
        let workspaceObserver = WorkspaceObserver(
            ownPID: ProcessInfo.processInfo.processIdentifier,
            ownBundleID: Bundle.main.bundleIdentifier
        )
        let eventTapManager = CGEventTapManager()
        let hudController = HUDPanelController()

        // Step 1: Load AppConfig
        let loadedConfig = configStore.load()
        let trusted = AccessibilityPermission.isTrusted(prompt: false)
        let initialState: AppState = (loadedConfig.masterEnabled && trusted) ? .idle : .paused

        self.configStore = configStore
        self.snapshotStore = snapshotStore
        self.hotKeyController = hotKeyController
        self.romanSwitchController = romanSwitchController
        self.inputSourceController = inputSourceController
        self.recoveryExecutor = recoveryExecutor
        self.watchdogLauncher = watchdogLauncher
        self.workspaceObserver = workspaceObserver
        self.eventTapManager = eventTapManager
        self.hudController = hudController
        self.config = loadedConfig
        self.isAccessibilityTrusted = trusted
        self.stateMachine = StateMachine(initialState: initialState)
        self.appState = initialState
        self.isSymbolicHotKeysDegraded = hotKeyController.isDegraded
        self.currentTISRomanSwitchState = romanSwitchController.readState()
        self.availableInputSources = inputSourceController.availableKeyboardInputSources()
        self.currentInputSourceID = inputSourceController.currentInputSourceID()

        if isRunningFromAppBundle {
            self.config.launchAtLogin = SMAppService.mainApp.status == .enabled
        }

        appendLog(category: "lifecycle", message: "GameKeyGuard starting (trusted=\(trusted), degraded=\(hotKeyController.isDegraded))")

        // Step 2: Recover from leftover crash snapshot if present
        if let report = recoveryExecutor.recoverIfSnapshotExists(store: snapshotStore) {
            let summary = "检测到上次异常退出残留快照，已自动恢复（热键 \(report.restoredHotKeyIDs.count) 项，中/英切源=\(report.restoredTISRomanSwitchState ?? 0)，输入法=\(report.restoredInputSourceID ?? "无")）"
            self.recoveredOnStartupMessage = summary
            appendLog(category: "recovery", message: summary)
        }

        // Step 3: Start companion watchdog
        watchdogLauncher.start()
        if watchdogLauncher.isRunning {
            appendLog(category: "watchdog", message: "Companion gamekeyguard-watchdog started")
        }

        // Step 4: Install SIGTERM / SIGINT DispatchSourceSignal + willTerminateNotification handlers
        installTerminationHandlers()

        // Step 5: Subscribe to kTISNotifySelectedKeyboardInputSourceChanged
        subscribeInputSourceNotifications()

        // Step 6: Wire WorkspaceObserver, CGEventTapManager, HUDPanelController
        wireRuntimeBridges()
        syncEventTapSnapshot()
        if isAccessibilityTrusted {
            startEventTapIfNeeded()
        }
        workspaceObserver.start()
        startAccessibilityPolling()
    }

    // MARK: - UI Actions

    func toggleMaster() {
        setMasterEnabled(!config.masterEnabled)
    }

    func setMasterEnabled(_ enabled: Bool) {
        guard config.masterEnabled != enabled else {
            return
        }
        config.masterEnabled = enabled
        persistConfig()

        let priorState = appState
        dispatchStateEvent(.masterSwitchChanged(enabled))
        // Verifier note #12: after paused -> idle, re-evaluate foreground so active games enter gamingActive.
        if enabled && priorState == .paused && appState == .idle {
            reevaluateCurrentForegroundIfAppropriate()
        }
    }

    func updateConfig(_ mutate: (inout AppConfig) -> Void) {
        var updated = config
        mutate(&updated)
        guard updated != config else {
            return
        }
        let priorState = appState
        config = updated
        persistConfig()
        dispatchStateEvent(.configUpdated(updated))
        reconcileActiveSymbolicHotKeysIfGaming()
        syncEventTapSnapshot()
        refreshClassification()

        if priorState == .paused && appState == .idle {
            reevaluateCurrentForegroundIfAppropriate()
        } else if appState == .idle {
            reevaluateCurrentForegroundIfAppropriate()
        }
    }

    func updateLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            config.launchAtLogin = enabled
            persistConfig()
            appendLog(category: "settings", message: "Launch at login set to \(enabled)")
        } catch {
            launchAtLoginError = isRunningFromAppBundle
                ? "设置开机自启失败：\(error.localizedDescription)"
                : "当前为未打包开发运行，请在打包后的 GameKeyGuard.app 中启用开机自启。"
            appendLog(category: "settings", message: "SMAppService error: \(error.localizedDescription)")
        }
    }

    func refreshAccessibilityTrust(prompt: Bool) {
        let trusted = AccessibilityPermission.isTrusted(prompt: prompt)
        let changed = trusted != isAccessibilityTrusted
        isAccessibilityTrusted = trusted

        if trusted {
            startEventTapIfNeeded()
        } else {
            eventTapManager.stop()
        }

        if changed {
            let priorState = appState
            appendLog(category: "permission", message: "Accessibility trust changed: \(trusted)")
            dispatchStateEvent(.accessibilityTrustChanged(trusted))
            // Verifier note #12: after paused -> idle, re-evaluate foreground so active games enter gamingActive.
            if trusted && priorState == .paused && appState == .idle {
                reevaluateCurrentForegroundIfAppropriate()
            }
        }
    }

    func openAccessibilitySettings() {
        AccessibilityPermission.openSystemSettings()
    }

    func refreshInputSources() {
        availableInputSources = inputSourceController.availableKeyboardInputSources()
        currentInputSourceID = inputSourceController.currentInputSourceID()
        currentTISRomanSwitchState = romanSwitchController.readState()
    }

    func addLastExternalAppToAllowlist() {
        guard let app = lastExternalApp else {
            return
        }
        let suggested = GameProcessClassifier.buildSuggestedRule(for: app)
        updateConfig { updated in
            updated.denylist.removeAll { $0.matcher == suggested.matcher }
            if !updated.allowlist.contains(where: { $0.matcher == suggested.matcher }) {
                updated.allowlist.append(suggested)
            }
        }
        appendLog(category: "rules", message: "Added to allowlist: \(suggested.displayName)")
    }

    func addLastExternalAppToDenylist() {
        guard let app = lastExternalApp else {
            return
        }
        let suggested = GameProcessClassifier.buildSuggestedRule(for: app)
        updateConfig { updated in
            updated.allowlist.removeAll { $0.matcher == suggested.matcher }
            if !updated.denylist.contains(where: { $0.matcher == suggested.matcher }) {
                updated.denylist.append(suggested)
            }
        }
        appendLog(category: "rules", message: "Added to denylist: \(suggested.displayName)")
    }

    enum RuleListKind {
        case allowlist
        case denylist
    }

    func removeRule(id: UUID, from list: RuleListKind) {
        updateConfig { updated in
            switch list {
            case .allowlist:
                updated.allowlist.removeAll { $0.id == id }
            case .denylist:
                updated.denylist.removeAll { $0.id == id }
            }
        }
        appendLog(category: "rules", message: "Removed game match rule from \(list == .allowlist ? "allowlist" : "denylist")")
    }

    func updateSafeToggleKey(_ newKey: SafeToggleKey, disablingConflictingRuleIDs: [UUID] = []) {
        let disabledSet = Set(disablingConflictingRuleIDs)
        updateConfig { updated in
            if !disabledSet.isEmpty {
                for index in updated.customRules.indices where disabledSet.contains(updated.customRules[index].id) {
                    updated.customRules[index].enabled = false
                }
            }
            updated.safeToggleKey = newKey
        }
        appendLog(category: "settings", message: "Updated safe toggle key to \(ShortcutKeyFormatter.displayString(for: newKey))")
    }

    func addOrUpdateCustomRule(_ rule: CustomShortcutRule) {
        updateConfig { updated in
            if let existingIndex = updated.customRules.firstIndex(where: { $0.id == rule.id }) {
                updated.customRules[existingIndex] = rule
            } else {
                updated.customRules.append(rule)
            }
        }
        appendLog(category: "rules", message: "Saved custom shortcut rule: \(rule.name)")
    }

    func deleteCustomRule(id: UUID) {
        updateConfig { updated in
            updated.customRules.removeAll { $0.id == id }
        }
        appendLog(category: "rules", message: "Deleted custom shortcut rule")
    }

    func restoreTrackedNow() {
        dispatchStateEvent(.manualRestoreTracked)
        refreshLiveSystemStatus()
    }

    func forceReenableCommonShortcuts() {
        hotKeyController.forceEnableCommonHotKeys()
        if let existing = snapshotStore.load() {
            let remainingIDs = existing.disabledHotKeyIDs.filter {
                !SymbolicHotKeyController.allCommonPresetIDs.contains($0)
            }
            if remainingIDs.isEmpty && existing.savedTISRomanSwitchState != 1 && existing.savedInputSourceID == nil {
                try? snapshotStore.deleteIfExists()
                activeSnapshotInputSourceID = nil
            } else {
                var updatedSnapshot = existing
                updatedSnapshot.disabledHotKeyIDs = remainingIDs
                updatedSnapshot.updatedAt = Date()
                try? snapshotStore.saveAtomically(updatedSnapshot)
            }
        }
        appendLog(category: "recovery", message: "Force-enabled all common preset Symbolic HotKeys")
        refreshLiveSystemStatus()
    }

    func clearDiagnosticLogs() {
        logBuffer.clear()
        diagnosticEntries = []
    }

    func formattedDiagnosticLogs() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return diagnosticEntries.map { entry in
            "[\(formatter.string(from: entry.timestamp))] [\(entry.category)] \(entry.message)"
        }.joined(separator: "\n")
    }

    func notifySettingsWindowFocused(_ focused: Bool) {
        isSettingsWindowFocused = focused
        workspaceObserver.notifySettingsWindowFocused(focused)
    }

    func quitApp() {
        restoreAllSynchronouslyAndStopWatchdog()
        NSApp.terminate(nil)
    }

    func restoreAllSynchronouslyAndStopWatchdog() {
        guard !isShuttingDown else {
            return
        }
        isShuttingDown = true

        accessibilityPollTask?.cancel()
        accessibilityPollTask = nil
        hudController.hideImmediately()
        eventTapManager.stop()
        workspaceObserver.stop()

        if let inputSourceChangedObserver {
            DistributedNotificationCenter.default().removeObserver(inputSourceChangedObserver)
            self.inputSourceChangedObserver = nil
        }

        let effects = stateMachine.handle(.appWillTerminate, context: makeStateContext())
        executeSideEffects(effects, allowAsyncRetry: false)
        // Safety net if a leftover snapshot existed even outside an active transition.
        if snapshotStore.load() != nil {
            _ = recoveryExecutor.recoverIfSnapshotExists(store: snapshotStore)
        }

        refreshLiveSystemStatus()
        watchdogLauncher.shutdown()

        if let willTerminateObserver {
            NotificationCenter.default.removeObserver(willTerminateObserver)
            self.willTerminateObserver = nil
        }
        sigtermSource?.cancel()
        sigtermSource = nil
        sigintSource?.cancel()
        sigintSource = nil
    }

    // MARK: - Setup & Bridges

    private func installTerminationHandlers() {
        willTerminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.restoreAllSynchronouslyAndStopWatchdog()
            }
        }

        signal(SIGTERM, SIG_IGN)
        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.handleTerminationSignal("SIGTERM")
            }
        }
        termSource.resume()
        self.sigtermSource = termSource

        signal(SIGINT, SIG_IGN)
        let intSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        intSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.handleTerminationSignal("SIGINT")
            }
        }
        intSource.resume()
        self.sigintSource = intSource
    }

    private func handleTerminationSignal(_ name: String) {
        appendLog(category: "lifecycle", message: "Received \(name); restoring synchronously")
        restoreAllSynchronouslyAndStopWatchdog()
        Darwin.exit(0)
    }

    private func subscribeInputSourceNotifications() {
        let notificationName = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
        inputSourceChangedObserver = DistributedNotificationCenter.default().addObserver(
            forName: notificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleInputSourceChangedNotification()
            }
        }
    }

    private func handleInputSourceChangedNotification() {
        currentInputSourceID = inputSourceController.currentInputSourceID()
        if inputSourceController.consumeSelfSwitchSuppression() {
            return
        }
        guard isDriftGuardEnabled, let newSourceID = currentInputSourceID else {
            return
        }
        let isASCII = inputSourceController.isASCIICapable(id: newSourceID)
        dispatchStateEvent(.inputSourceChangedExternally(newSourceID, isASCIICapable: isASCII))
    }

    private func wireRuntimeBridges() {
        workspaceObserver.onForegroundChanged = { [weak self] process, isSelf, isSelfSettings in
            guard let self else {
                return
            }
            if !isSelf {
                self.lastExternalApp = process
                self.refreshClassification()
            }
            self.dispatchStateEvent(
                .foregroundAppChanged(process, isSelf: isSelf, isSelfSettingsWindow: isSelfSettings)
            )
        }

        workspaceObserver.onWillSleepOrLock = { [weak self] in
            self?.dispatchStateEvent(.systemWillSleepOrLock)
        }

        workspaceObserver.onDidWake = { [weak self] currentForeground in
            guard let self else {
                return
            }
            if let currentForeground {
                self.lastExternalApp = currentForeground
                self.refreshClassification()
            }
            self.dispatchStateEvent(.systemDidWake(currentForeground: currentForeground))
        }

        eventTapManager.onToggleMode = { [weak self] in
            Task { @MainActor [weak self] in
                self?.dispatchStateEvent(.safeTogglePressed)
            }
        }

        eventTapManager.onRuleTriggered = { [weak self] ruleName in
            Task { @MainActor [weak self] in
                self?.handleRuleTriggered(ruleName)
            }
        }

        eventTapManager.onTapCreationFailed = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else {
                    return
                }
                self.lastTapCreationFailed = true
                self.appendLog(category: "eventTap", message: "CGEventTap creation failed; check Accessibility permission")
                self.refreshAccessibilityTrust(prompt: false)
            }
        }
    }

    private func startEventTapIfNeeded() {
        if eventTapManager.start() {
            lastTapCreationFailed = false
        }
    }

    private func startAccessibilityPolling() {
        accessibilityPollTask?.cancel()
        accessibilityPollTask = Task { [weak self] in
            while !Task.isCancelled {
                let intervalMs: Int = (self?.isAccessibilityTrusted == true) ? 2_500 : 1_000
                try? await Task.sleep(for: .milliseconds(intervalMs))
                guard !Task.isCancelled, let self, !self.isShuttingDown else {
                    return
                }
                self.refreshAccessibilityTrust(prompt: false)
            }
        }
    }

    // MARK: - State Machine Execution

    private func dispatchStateEvent(_ event: StateEvent) {
        guard !isShuttingDown else {
            return
        }
        let effects = stateMachine.handle(event, context: makeStateContext())
        appState = stateMachine.state
        activeGame = stateMachine.activeGame
        executeSideEffects(effects, allowAsyncRetry: true)
        syncEventTapSnapshot()
        refreshLiveSystemStatus()
    }

    private func makeStateContext() -> StateContext {
        let currentID = inputSourceController.currentInputSourceID()
        let currentIsASCII = currentID.map { inputSourceController.isASCIICapable(id: $0) } ?? false
        let englishID = inputSourceController.resolveEnglishInputSourceID(
            preferred: config.englishInputSourceID
        )
        let englishName = englishID.map { inputSourceController.displayName(for: $0) }

        let resolvedTypingID = inputSourceController.resolveTypingInputSourceID(
            preGameID: stateMachine.preGameInputSourceID,
            sessionID: stateMachine.sessionTypingInputSourceID,
            preferred: config.preferredTypingInputSourceID
        )
        // Verifier note #12: match sessionTypingInputSourceID ?? resolvedTypingID.
        let effectiveTypingID = stateMachine.sessionTypingInputSourceID ?? resolvedTypingID
        let typingName = effectiveTypingID.map { inputSourceController.displayName(for: $0) }

        return StateContext(
            config: config,
            isAccessibilityTrusted: isAccessibilityTrusted,
            currentInputSourceID: currentID,
            currentInputSourceIsASCIICapable: currentIsASCII,
            englishInputSourceID: englishID,
            englishDisplayName: englishName,
            typingInputSourceID: resolvedTypingID,
            typingDisplayName: typingName,
            nowMs: Self.monotonicNowMs()
        )
    }

    private func executeSideEffects(_ effects: [StateSideEffect], allowAsyncRetry: Bool) {
        for effect in effects {
            switch effect {
            case let .suspendSystemProtections(presets, customRules, savedInputSourceID):
                suspendSystemProtections(
                    presets: presets,
                    customRules: customRules,
                    savedInputSourceID: savedInputSourceID
                )

            case let .restoreTrackedSystemProtections(restoreInputSourceID):
                restoreTrackedSystemProtections(
                    restoreInputSourceID: restoreInputSourceID,
                    allowAsyncRetry: allowAsyncRetry
                )

            case let .switchInputSource(targetID):
                selectInputSource(id: targetID, allowAsyncRetry: allowAsyncRetry)

            case let .setDriftGuardEnabled(enabled):
                isDriftGuardEnabled = enabled

            case let .setEventTapMode(mode):
                // Verifier note #17: always update snapshot BEFORE calling setMode.
                syncEventTapSnapshot()
                eventTapManager.setMode(mode)

            case let .showHUD(message):
                hudController.show(message)

            case let .logDiagnostic(category, message):
                appendLog(category: category, message: message)
            }
        }
    }

    private func suspendSystemProtections(
        presets: PresetRules,
        customRules: [CustomShortcutRule],
        savedInputSourceID: String?
    ) {
        let targetIDs = hotKeyController.computeTargetIDs(presets: presets, customRules: customRules)
        let newlyEnabledIDs = hotKeyController.filterCurrentlyEnabled(ids: targetIDs)
        let liveRomanState = romanSwitchController.readState()
        let shouldSuspendRoman = presets.protectInputSourceSwitch && liveRomanState == 1

        // Review Focus #5: merge with any existing snapshot IDs so rapid transitions never lose IDs.
        let existingSnapshot = snapshotStore.load()
        let mergedHotKeyIDs = Array(
            Set(existingSnapshot?.disabledHotKeyIDs ?? [])
                .union(hotKeyController.currentlyDisabledIDs)
                .union(newlyEnabledIDs)
        ).sorted()
        let mergedRomanState: Int? = (
            savedTISRomanSwitchState == 1
                || existingSnapshot?.savedTISRomanSwitchState == 1
                || shouldSuspendRoman
        ) ? 1 : nil
        let mergedInputSourceID = savedInputSourceID
            ?? existingSnapshot?.savedInputSourceID
            ?? activeSnapshotInputSourceID

        // Write recovery-snapshot.json atomically FIRST before mutating any OS setting.
        if !mergedHotKeyIDs.isEmpty || mergedRomanState == 1 || mergedInputSourceID != nil {
            let snapshot = RecoverySnapshot(
                disabledHotKeyIDs: mergedHotKeyIDs,
                savedTISRomanSwitchState: mergedRomanState,
                savedInputSourceID: mergedInputSourceID,
                updatedAt: Date()
            )
            do {
                try snapshotStore.saveAtomically(snapshot)
                activeSnapshotInputSourceID = mergedInputSourceID
            } catch {
                appendLog(
                    category: "recovery",
                    message: "Failed to write recovery-snapshot.json; skipping OS suspend: \(error.localizedDescription)"
                )
                return
            }
        }

        if !newlyEnabledIDs.isEmpty {
            _ = hotKeyController.suspend(ids: newlyEnabledIDs)
        }
        if shouldSuspendRoman, let saved = romanSwitchController.suspendIfEnabled() {
            savedTISRomanSwitchState = saved
        }

        refreshLiveSystemStatus()
    }

    private func restoreTrackedSystemProtections(
        restoreInputSourceID: String?,
        allowAsyncRetry: Bool
    ) {
        let existingSnapshot = snapshotStore.load()
        let idsToRestore = Array(
            Set(hotKeyController.currentlyDisabledIDs)
                .union(existingSnapshot?.disabledHotKeyIDs ?? [])
        ).sorted()

        if !idsToRestore.isEmpty {
            hotKeyController.restore(ids: idsToRestore)
        }

        let romanToRestore = savedTISRomanSwitchState ?? existingSnapshot?.savedTISRomanSwitchState
        if romanToRestore == 1 {
            romanSwitchController.restoreIfNeeded(savedState: 1)
            savedTISRomanSwitchState = nil
        }

        if let restoreInputSourceID {
            let isSelectable = inputSourceController.availableKeyboardInputSources()
                .contains(where: { $0.id == restoreInputSourceID && $0.isSelectCapable })
            if isSelectable {
                selectInputSource(id: restoreInputSourceID, allowAsyncRetry: allowAsyncRetry)
            }
        }

        try? snapshotStore.deleteIfExists()
        activeSnapshotInputSourceID = nil
        refreshLiveSystemStatus()
    }

    private func reconcileActiveSymbolicHotKeysIfGaming() {
        guard appState == .gamingActive else {
            return
        }
        let targetIDs = hotKeyController.computeTargetIDs(
            presets: config.presets,
            customRules: config.customRules
        )
        let targetSet = Set(targetIDs)
        let currentSet = Set(hotKeyController.currentlyDisabledIDs)

        let toRestore = Array(currentSet.subtracting(targetSet)).sorted()
        if !toRestore.isEmpty {
            hotKeyController.restore(ids: toRestore)
        }

        let liveRomanState = romanSwitchController.readState()
        if !config.presets.protectInputSourceSwitch && savedTISRomanSwitchState == 1 {
            romanSwitchController.restoreIfNeeded(savedState: 1)
            savedTISRomanSwitchState = nil
        }

        let toSuspend = hotKeyController.filterCurrentlyEnabled(ids: Array(targetSet.subtracting(currentSet)).sorted())
        let shouldSuspendRoman = config.presets.protectInputSourceSwitch
            && savedTISRomanSwitchState == nil
            && liveRomanState == 1

        let mergedHotKeyIDs = Array(
            Set(hotKeyController.currentlyDisabledIDs).union(toSuspend)
        ).sorted()
        let mergedRomanState: Int? = (savedTISRomanSwitchState == 1 || shouldSuspendRoman) ? 1 : nil
        let mergedInputSourceID = config.autoSwitchInputSource
            ? (stateMachine.preGameInputSourceID ?? activeSnapshotInputSourceID)
            : nil

        if !mergedHotKeyIDs.isEmpty || mergedRomanState == 1 || mergedInputSourceID != nil {
            let snapshot = RecoverySnapshot(
                disabledHotKeyIDs: mergedHotKeyIDs,
                savedTISRomanSwitchState: mergedRomanState,
                savedInputSourceID: mergedInputSourceID,
                updatedAt: Date()
            )
            do {
                try snapshotStore.saveAtomically(snapshot)
                activeSnapshotInputSourceID = mergedInputSourceID
            } catch {
                appendLog(
                    category: "recovery",
                    message: "Failed to update recovery-snapshot.json during live rule reconcile: \(error.localizedDescription)"
                )
                return
            }
        } else {
            try? snapshotStore.deleteIfExists()
            activeSnapshotInputSourceID = nil
        }

        if !toSuspend.isEmpty {
            _ = hotKeyController.suspend(ids: toSuspend)
        }
        if shouldSuspendRoman, let saved = romanSwitchController.suspendIfEnabled() {
            savedTISRomanSwitchState = saved
        }
        refreshLiveSystemStatus()
    }

    private func selectInputSource(id: String, allowAsyncRetry: Bool) {
        if allowAsyncRetry {
            // Verifier note #14: dispatch retry closure on @MainActor.
            _ = inputSourceController.selectInputSource(
                id: id,
                retryCJKV: true,
                afterDelay: { action in
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(150))
                        action()
                    }
                }
            )
        } else {
            _ = inputSourceController.selectInputSource(id: id, retryCJKV: false, afterDelay: nil)
        }
        currentInputSourceID = inputSourceController.currentInputSourceID()
    }

    private func reevaluateCurrentForegroundIfAppropriate() {
        guard appState == .idle,
              config.masterEnabled,
              isAccessibilityTrusted,
              !isSettingsWindowFocused,
              let frontmost = NSWorkspace.shared.frontmostApplication,
              frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return
        }

        let descriptor: ProcessDescriptor
        if let last = workspaceObserver.lastExternalApp, last.pid == frontmost.processIdentifier {
            descriptor = last
        } else {
            let bundleIdentifier = frontmost.bundleIdentifier
            let localizedName = frontmost.localizedName ?? bundleIdentifier ?? "Unknown"
            let executablePath = frontmost.executableURL?.path
            let bundlePath = frontmost.bundleURL?.path
            let categoryType = frontmost.bundleURL.flatMap {
                Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
            }
            let probe = ProcessDescriptor(
                pid: frontmost.processIdentifier,
                bundleIdentifier: bundleIdentifier,
                localizedName: localizedName,
                executablePath: executablePath,
                bundlePath: bundlePath,
                categoryType: categoryType
            )
            descriptor = ProcessInspector.inspect(
                pid: frontmost.processIdentifier,
                bundleIdentifier: bundleIdentifier,
                localizedName: localizedName,
                executablePath: executablePath,
                bundlePath: bundlePath,
                categoryType: categoryType,
                includeWindowTitle: GameProcessClassifier.isGenericHostProcess(probe)
            )
            lastExternalApp = descriptor
            refreshClassification()
        }

        dispatchStateEvent(.foregroundAppChanged(descriptor, isSelf: false, isSelfSettingsWindow: false))
    }

    private func syncEventTapSnapshot() {
        let snapshot = EventDecisionSnapshot(
            appState: appState,
            presets: config.presets,
            customRules: config.customRules,
            safeToggleKey: config.safeToggleKey,
            isSymbolicHotKeysDegraded: hotKeyController.isDegraded
        )
        eventTapManager.updateSnapshot(snapshot)
    }

    private func refreshLiveSystemStatus() {
        disabledHotKeyIDs = hotKeyController.currentlyDisabledIDs
        isSymbolicHotKeysDegraded = hotKeyController.isDegraded
        currentTISRomanSwitchState = romanSwitchController.readState()
        currentInputSourceID = inputSourceController.currentInputSourceID()
    }

    private func refreshClassification() {
        if let lastExternalApp {
            lastExternalClassification = GameProcessClassifier.classify(lastExternalApp, config: config)
        } else {
            lastExternalClassification = nil
        }
    }

    private func handleRuleTriggered(_ ruleName: String) {
        // Verifier note #17: throttle high-frequency drag/click log entries per rule name.
        let nowMs = Self.monotonicNowMs()
        if let previousMs = lastRuleLogMs[ruleName], nowMs - previousMs < Self.ruleLogThrottleMs {
            return
        }
        lastRuleLogMs[ruleName] = nowMs
        appendLog(category: "eventTap", message: "Rule applied: \(ruleName)")
    }

    private func persistConfig() {
        do {
            try configStore.save(config)
        } catch {
            appendLog(category: "config", message: "Failed to save config.json: \(error.localizedDescription)")
        }
    }

    private func appendLog(category: String, message: String) {
        logBuffer.append(category: category, message: message)
        diagnosticEntries = logBuffer.entries()
    }

    private static func monotonicNowMs() -> Int64 {
        Int64(truncatingIfNeeded: DispatchTime.now().uptimeNanoseconds / 1_000_000)
    }
}
