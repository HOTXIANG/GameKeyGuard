import XCTest
@testable import GameKeyGuardCore

private final class MockSymbolicHotKeyBackend: SymbolicHotKeyBackend {
    var isAvailable: Bool
    var enabledStates: [Int: Bool]
    var values: [Int: (keyCode: UInt16, modifiers: UInt32)]
    var setEnabledCalls: [(id: Int, enabled: Bool)] = []
    var failingSetIDs: Set<Int> = []

    init(
        isAvailable: Bool = true,
        enabledStates: [Int: Bool] = [:],
        values: [Int: (keyCode: UInt16, modifiers: UInt32)] = [:]
    ) {
        self.isAvailable = isAvailable
        self.enabledStates = enabledStates
        self.values = values
    }

    func isEnabled(_ id: Int) -> Bool {
        guard isAvailable else { return false }
        return enabledStates[id] ?? false
    }

    func setEnabled(_ id: Int, _ enabled: Bool) -> Bool {
        setEnabledCalls.append((id: id, enabled: enabled))
        guard isAvailable, !failingSetIDs.contains(id) else { return false }
        enabledStates[id] = enabled
        return true
    }

    func getValue(_ id: Int) -> (keyCode: UInt16, modifiers: UInt32)? {
        guard isAvailable else { return nil }
        return values[id]
    }
}

private final class MockTISRomanSwitchBackend: TISRomanSwitchBackend {
    var state: Int
    var writeCalls: [Int] = []
    var writeSucceeds: Bool

    init(state: Int = 0, writeSucceeds: Bool = true) {
        self.state = state
        self.writeSucceeds = writeSucceeds
    }

    func readState() -> Int {
        state
    }

    func writeState(_ value: Int) -> Bool {
        writeCalls.append(value)
        guard writeSucceeds else { return false }
        state = value
        return true
    }
}

private final class MockInputSourceBackend: InputSourceBackend {
    var sources: [InputSourceInfo]
    var currentID: String?
    var selectCalls: [String] = []
    var selectResults: [Bool] = []
    var stickOnCallNumber: Int = 1

    init(sources: [InputSourceInfo], currentID: String?) {
        self.sources = sources
        self.currentID = currentID
    }

    func availableKeyboardInputSources() -> [InputSourceInfo] {
        sources
    }

    func currentInputSourceID() -> String? {
        currentID
    }

    func selectInputSource(id: String) -> Bool {
        selectCalls.append(id)
        let callIndex = selectCalls.count - 1
        let result = callIndex < selectResults.count ? selectResults[callIndex] : true
        if result && selectCalls.count >= stickOnCallNumber {
            currentID = id
        }
        return result
    }
}

final class RecoveryAndSymbolicHotKeyTests: XCTestCase {
    private let abc = InputSourceInfo(
        id: "com.apple.keylayout.ABC",
        localizedName: "ABC",
        isASCIICapable: true,
        isSelectCapable: true
    )
    private let us = InputSourceInfo(
        id: "com.apple.keylayout.US",
        localizedName: "U.S.",
        isASCIICapable: true,
        isSelectCapable: true
    )
    private let pinyin = InputSourceInfo(
        id: "com.apple.inputmethod.SCIM.ITABC",
        localizedName: "Pinyin - Simplified",
        isASCIICapable: false,
        isSelectCapable: true
    )
    private let wubi = InputSourceInfo(
        id: "com.apple.inputmethod.SCIM.WBX",
        localizedName: "Wubi - Simplified",
        isASCIICapable: false,
        isSelectCapable: true
    )

    func testSymbolicHotKeySuspendOnlyDisablesOriginallyEnabledIDsAndRestoresOnlyTracked() {
        let backend = MockSymbolicHotKeyBackend(
            enabledStates: [60: true, 61: false, 64: true, 65: false]
        )
        let controller = SymbolicHotKeyController(backend: backend)

        XCTAssertEqual(controller.filterCurrentlyEnabled(ids: [60, 61, 64, 65]), [60, 64])

        let suspended = controller.suspend(ids: [60, 61, 64, 65])
        XCTAssertEqual(suspended, [60, 64])
        XCTAssertEqual(controller.currentlyDisabledIDs, [60, 64])
        XCTAssertEqual(backend.enabledStates[60], false)
        XCTAssertEqual(backend.enabledStates[61], false)
        XCTAssertEqual(backend.enabledStates[64], false)
        XCTAssertEqual(backend.enabledStates[65], false)
        XCTAssertEqual(backend.setEnabledCalls.map(\.id), [60, 64])

        controller.restore(ids: suspended)
        XCTAssertTrue(controller.currentlyDisabledIDs.isEmpty)
        XCTAssertEqual(backend.enabledStates[60], true)
        XCTAssertEqual(backend.enabledStates[61], false)
        XCTAssertEqual(backend.enabledStates[64], true)
        XCTAssertEqual(backend.enabledStates[65], false)
    }

    func testSymbolicHotKeyRepeatedSuspendPreservesPriorTrackedIDs() {
        let backend = MockSymbolicHotKeyBackend(
            enabledStates: [60: true, 61: true, 64: true, 65: false]
        )
        let controller = SymbolicHotKeyController(backend: backend)

        let first = controller.suspend(ids: [60, 61])
        XCTAssertEqual(first, [60, 61])
        XCTAssertEqual(backend.enabledStates[60], false)
        XCTAssertEqual(backend.enabledStates[61], false)

        // Repeated suspend on game-to-game transition or config update must keep 60/61 tracked
        // even though they are now already disabled in the OS.
        let second = controller.suspend(ids: [60, 61, 64, 65])
        XCTAssertEqual(second, [60, 61, 64])
        XCTAssertEqual(controller.currentlyDisabledIDs, [60, 61, 64])

        controller.restore(ids: controller.currentlyDisabledIDs)
        XCTAssertEqual(backend.enabledStates[60], true)
        XCTAssertEqual(backend.enabledStates[61], true)
        XCTAssertEqual(backend.enabledStates[64], true)
        XCTAssertEqual(backend.enabledStates[65], false)
        XCTAssertTrue(controller.currentlyDisabledIDs.isEmpty)
    }

    func testSymbolicHotKeyDegradedModeWhenBackendUnavailable() {
        let backend = MockSymbolicHotKeyBackend(
            isAvailable: false,
            enabledStates: [60: true, 61: true]
        )
        let controller = SymbolicHotKeyController(backend: backend)

        XCTAssertTrue(controller.isDegraded)
        XCTAssertEqual(controller.filterCurrentlyEnabled(ids: [60, 61]), [])
        XCTAssertEqual(controller.suspend(ids: [60, 61]), [])
        XCTAssertTrue(controller.currentlyDisabledIDs.isEmpty)
        controller.restore(ids: [60, 61])
        controller.forceEnableCommonHotKeys()
        XCTAssertTrue(backend.setEnabledCalls.isEmpty)
    }

    func testCustomPassThroughKeyMatchesDynamicSymbolicHotKeyValue() {
        let backend = MockSymbolicHotKeyBackend(
            values: [
                28: (keyCode: 20, modifiers: 0x120000), // Cmd+Shift+3 (screenshot)
                32: (keyCode: 126, modifiers: 0x840000), // Ctrl+Up with function-key flag 0x800000
                184: (keyCode: 23, modifiers: 0x120000) // Cmd+Shift+5
            ]
        )
        let controller = SymbolicHotKeyController(backend: backend)

        let presets = PresetRules(
            fixCtrlLeftClick: true,
            protectInputSourceSwitch: true,
            protectMissionControlAndSpaces: false,
            protectSpotlight: false,
            blockCmdQ: true,
            blockCmdH: true,
            blockCmdW: true,
            blockCmdM: true,
            blockCmdTab: false
        )
        let customRules = [
            CustomShortcutRule(
                name: "Screenshot",
                keyCode: 20,
                modifiers: [.command, .shift],
                mode: .passThroughKey,
                enabled: true
            ),
            CustomShortcutRule(
                name: "MissionControlUp",
                keyCode: 126,
                modifiers: [.control],
                mode: .passThroughKey,
                enabled: true
            ),
            CustomShortcutRule(
                name: "DisabledRule",
                keyCode: 23,
                modifiers: [.command, .shift],
                mode: .passThroughKey,
                enabled: false
            ),
            CustomShortcutRule(
                name: "SwallowRule",
                keyCode: 23,
                modifiers: [.command, .shift],
                mode: .swallow,
                enabled: true
            )
        ]

        let targetIDs = controller.computeTargetIDs(presets: presets, customRules: customRules)
        XCTAssertEqual(targetIDs, [28, 32, 60, 61])
    }

    func testForceEnableCommonHotKeysEnablesAllPresetIDs() {
        let backend = MockSymbolicHotKeyBackend(
            enabledStates: Dictionary(
                uniqueKeysWithValues: SymbolicHotKeyController.allCommonPresetIDs.map { ($0, false) }
            )
        )
        let controller = SymbolicHotKeyController(backend: backend)
        _ = controller.suspend(ids: [])
        backend.enabledStates[60] = true
        _ = controller.suspend(ids: [60])

        controller.forceEnableCommonHotKeys()

        for id in SymbolicHotKeyController.allCommonPresetIDs {
            XCTAssertEqual(backend.enabledStates[id], true, "Expected preset ID \(id) to be enabled")
        }
        XCTAssertTrue(controller.currentlyDisabledIDs.isEmpty)
        XCTAssertEqual(
            SymbolicHotKeyController.allCommonPresetIDs,
            [32, 33, 34, 36, 60, 61, 64, 65, 79, 81, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127]
        )
    }

    func testTISRomanSwitchOnlyMutatesWhenOriginallyOne() {
        let zeroBackend = MockTISRomanSwitchBackend(state: 0)
        let zeroController = TISRomanSwitchController(backend: zeroBackend)
        XCTAssertEqual(zeroController.readState(), 0)
        XCTAssertNil(zeroController.suspendIfEnabled())
        XCTAssertTrue(zeroBackend.writeCalls.isEmpty)
        zeroController.restoreIfNeeded(savedState: nil)
        zeroController.restoreIfNeeded(savedState: 0)
        XCTAssertTrue(zeroBackend.writeCalls.isEmpty)

        let oneBackend = MockTISRomanSwitchBackend(state: 1)
        let oneController = TISRomanSwitchController(backend: oneBackend)
        XCTAssertEqual(oneController.readState(), 1)
        let saved = oneController.suspendIfEnabled()
        XCTAssertEqual(saved, 1)
        XCTAssertEqual(oneBackend.state, 0)
        XCTAssertEqual(oneBackend.writeCalls, [0])

        oneController.restoreIfNeeded(savedState: saved)
        XCTAssertEqual(oneBackend.state, 1)
        XCTAssertEqual(oneBackend.writeCalls, [0, 1])
    }

    func testInputSourceResolutionPrioritizesPreferredThenABCThenFirstASCII() {
        let backendWithABC = MockInputSourceBackend(sources: [us, abc, pinyin], currentID: pinyin.id)
        let controllerWithABC = InputSourceController(backend: backendWithABC)

        XCTAssertEqual(
            controllerWithABC.resolveEnglishInputSourceID(preferred: us.id),
            us.id
        )
        XCTAssertEqual(
            controllerWithABC.resolveEnglishInputSourceID(preferred: "com.missing.layout"),
            abc.id
        )
        XCTAssertEqual(
            controllerWithABC.resolveEnglishInputSourceID(preferred: nil),
            abc.id
        )

        let backendNoABC = MockInputSourceBackend(sources: [pinyin, us], currentID: pinyin.id)
        let controllerNoABC = InputSourceController(backend: backendNoABC)
        XCTAssertEqual(controllerNoABC.resolveEnglishInputSourceID(preferred: nil), us.id)
        XCTAssertTrue(controllerNoABC.isASCIICapable(id: us.id))
        XCTAssertFalse(controllerNoABC.isASCIICapable(id: pinyin.id))
        XCTAssertEqual(controllerNoABC.displayName(for: us.id), "U.S.")
        XCTAssertEqual(controllerNoABC.displayName(for: "missing"), "missing")
    }

    func testInputSourceTypingResolutionUsesPreGameNonASCIIThenSessionThenPreferred() {
        let backend = MockInputSourceBackend(sources: [abc, pinyin, wubi], currentID: abc.id)
        let controller = InputSourceController(backend: backend)

        XCTAssertEqual(
            controller.resolveTypingInputSourceID(
                preGameID: wubi.id,
                sessionID: pinyin.id,
                preferred: abc.id
            ),
            wubi.id
        )
        XCTAssertEqual(
            controller.resolveTypingInputSourceID(
                preGameID: abc.id,
                sessionID: wubi.id,
                preferred: pinyin.id
            ),
            wubi.id
        )
        XCTAssertEqual(
            controller.resolveTypingInputSourceID(
                preGameID: abc.id,
                sessionID: abc.id,
                preferred: wubi.id
            ),
            wubi.id
        )
        XCTAssertEqual(
            controller.resolveTypingInputSourceID(
                preGameID: abc.id,
                sessionID: nil,
                preferred: nil
            ),
            pinyin.id
        )
    }

    func testCJKVSelectRetriesOnceWhenFirstCallDidNotStick() {
        let backend = MockInputSourceBackend(sources: [abc, pinyin], currentID: abc.id)
        backend.stickOnCallNumber = 2
        let controller = InputSourceController(backend: backend)

        var scheduledWork: [(@Sendable () -> Void)] = []
        let ok = controller.selectInputSource(
            id: pinyin.id,
            retryCJKV: true,
            afterDelay: { work in scheduledWork.append(work) }
        )

        XCTAssertTrue(ok)
        XCTAssertEqual(backend.selectCalls, [pinyin.id])
        XCTAssertEqual(backend.currentID, abc.id)
        XCTAssertEqual(scheduledWork.count, 1)

        scheduledWork[0]()
        XCTAssertEqual(backend.selectCalls, [pinyin.id, pinyin.id])
        XCTAssertEqual(backend.currentID, pinyin.id)
        XCTAssertTrue(controller.isSelfSwitching)
    }

    func testSelfSwitchSuppressionConsumesNotificationOnce() {
        let backend = MockInputSourceBackend(sources: [abc, pinyin], currentID: pinyin.id)
        let controller = InputSourceController(backend: backend)

        XCTAssertFalse(controller.isSelfSwitching)
        XCTAssertFalse(controller.consumeSelfSwitchSuppression())

        XCTAssertTrue(controller.selectInputSource(id: abc.id, retryCJKV: false, afterDelay: nil))
        XCTAssertTrue(controller.isSelfSwitching)
        XCTAssertTrue(controller.consumeSelfSwitchSuppression())
        XCTAssertFalse(controller.isSelfSwitching)
        XCTAssertFalse(controller.consumeSelfSwitchSuppression())

        // Already on target source: should not leave a stale suppression flag behind.
        XCTAssertTrue(controller.selectInputSource(id: abc.id, retryCJKV: false, afterDelay: nil))
        XCTAssertFalse(controller.isSelfSwitching)
        XCTAssertFalse(controller.consumeSelfSwitchSuppression())
    }

    func testRecoveryExecutorRestoresAllFieldsAndDeletesSnapshot() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gkg-recovery-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let snapshotURL = tempDir.appendingPathComponent("recovery-snapshot.json")
        let store = RecoverySnapshotStore(fileURL: snapshotURL)

        let hotKeyBackend = MockSymbolicHotKeyBackend(
            enabledStates: [60: false, 61: false, 64: false, 65: false]
        )
        let romanBackend = MockTISRomanSwitchBackend(state: 0)
        let inputBackend = MockInputSourceBackend(sources: [abc, pinyin], currentID: abc.id)
        let executor = RecoveryExecutor(
            hotKeyController: SymbolicHotKeyController(backend: hotKeyBackend),
            romanSwitchController: TISRomanSwitchController(backend: romanBackend),
            inputSourceController: InputSourceController(backend: inputBackend)
        )

        XCTAssertNil(executor.recoverIfSnapshotExists(store: store))

        let snapshot = RecoverySnapshot(
            disabledHotKeyIDs: [61, 60, 60],
            savedTISRomanSwitchState: 1,
            savedInputSourceID: pinyin.id
        )
        try store.saveAtomically(snapshot)

        let report = executor.recoverIfSnapshotExists(store: store)
        XCTAssertEqual(
            report,
            RecoveryReport(
                restoredHotKeyIDs: [60, 61],
                restoredTISRomanSwitchState: 1,
                restoredInputSourceID: pinyin.id
            )
        )
        XCTAssertEqual(hotKeyBackend.enabledStates[60], true)
        XCTAssertEqual(hotKeyBackend.enabledStates[61], true)
        XCTAssertEqual(hotKeyBackend.enabledStates[64], false)
        XCTAssertEqual(romanBackend.state, 1)
        XCTAssertEqual(inputBackend.currentID, pinyin.id)
        XCTAssertNil(store.load())
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshotURL.path))
    }
}
