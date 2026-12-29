import XCTest
@testable import GameKeyGuardCore

final class EventDecisionEngineTests: XCTestCase {
    private func makeSnapshot(
        appState: AppState = .gamingActive,
        presets: PresetRules = PresetRules(),
        customRules: [CustomShortcutRule] = [],
        safeToggleKey: SafeToggleKey = .defaultRightCommand,
        isDegraded: Bool = false
    ) -> EventDecisionSnapshot {
        EventDecisionSnapshot(
            appState: appState,
            presets: presets,
            customRules: customRules,
            safeToggleKey: safeToggleKey,
            isSymbolicHotKeysDegraded: isDegraded
        )
    }

    func testIdleAndPausedAlwaysPassThrough() {
        var engine = EventDecisionEngine()
        let ctrlClick = RawInputEvent(
            kind: .mouseButtonDown,
            rawFlags: KeyConstants.maskControl | KeyConstants.deviceLeftControl,
            timestampMs: 0
        )
        let cmdQ = RawInputEvent(
            kind: .keyDown(keyCode: KeyConstants.kVK_Q, modifiers: [.command], isRepeat: false),
            rawFlags: 0x100000,
            timestampMs: 10
        )

        for state in [AppState.idle, AppState.paused] {
            let snapshot = makeSnapshot(appState: state)
            XCTAssertEqual(engine.decide(ctrlClick, snapshot: snapshot).action, .passThrough)
            XCTAssertEqual(engine.decide(cmdQ, snapshot: snapshot).action, .passThrough)
        }
    }

    func testCtrlLeftClickStripsBothGenericAndDeviceControlBitsKeepingShiftAndCmd() {
        var engine = EventDecisionEngine()
        let snapshot = makeSnapshot()
        let shiftFlag: UInt64 = 0x20000
        let cmdFlag: UInt64 = 0x100000
        let rawFlags = KeyConstants.maskControl
            | KeyConstants.deviceLeftControl
            | KeyConstants.deviceRightControl
            | shiftFlag
            | cmdFlag
        let expectedFlags = shiftFlag | cmdFlag

        for kind in [InputEventKind.mouseButtonDown, .mouseButtonUp, .mouseDragged] {
            let decision = engine.decide(
                RawInputEvent(kind: kind, rawFlags: rawFlags, timestampMs: 100),
                snapshot: snapshot
            )
            XCTAssertEqual(decision.action, .modifyFlags(expectedFlags))
            XCTAssertNotNil(decision.matchedRuleName)
        }

        // Plain left click without Control bits passes through untouched.
        let plain = engine.decide(
            RawInputEvent(kind: .mouseButtonDown, rawFlags: shiftFlag, timestampMs: 120),
            snapshot: snapshot
        )
        XCTAssertEqual(plain.action, .passThrough)
        XCTAssertNil(plain.matchedRuleName)
    }

    func testCtrlLeftClickRespectsPresetToggle() {
        var engine = EventDecisionEngine()
        var presets = PresetRules()
        presets.fixCtrlLeftClick = false
        let snapshot = makeSnapshot(presets: presets)

        let decision = engine.decide(
            RawInputEvent(
                kind: .mouseButtonDown,
                rawFlags: KeyConstants.maskControl | KeyConstants.deviceLeftControl,
                timestampMs: 0
            ),
            snapshot: snapshot
        )
        XCTAssertEqual(decision.action, .passThrough)
    }

    func testWindowProtectionSwallowsKeyDownRepeatAndPairedKeyUp() {
        var engine = EventDecisionEngine()
        let snapshot = makeSnapshot()

        for keyCode in [KeyConstants.kVK_Q, KeyConstants.kVK_H, KeyConstants.kVK_W, KeyConstants.kVK_M] {
            let down = engine.decide(
                RawInputEvent(kind: .keyDown(keyCode: keyCode, modifiers: [.command], isRepeat: false), rawFlags: 0x100000, timestampMs: 10),
                snapshot: snapshot
            )
            XCTAssertEqual(down.action, .swallow)
            XCTAssertNotNil(down.matchedRuleName)

            let repeatDown = engine.decide(
                RawInputEvent(kind: .keyDown(keyCode: keyCode, modifiers: [], isRepeat: true), rawFlags: 0, timestampMs: 60),
                snapshot: snapshot
            )
            XCTAssertEqual(repeatDown.action, .swallow)

            let pairedUp = engine.decide(
                RawInputEvent(kind: .keyUp(keyCode: keyCode, modifiers: []), rawFlags: 0, timestampMs: 100),
                snapshot: snapshot
            )
            XCTAssertEqual(pairedUp.action, .swallow)

            // Subsequent unmatched keyUp passes through.
            let nextUp = engine.decide(
                RawInputEvent(kind: .keyUp(keyCode: keyCode, modifiers: []), rawFlags: 0, timestampMs: 140),
                snapshot: snapshot
            )
            XCTAssertEqual(nextUp.action, .passThrough)
        }
    }

    func testCmdTabDefaultOffPassesThroughAndSwallowsWhenEnabled() {
        var engine = EventDecisionEngine()
        let cmdTabDown = RawInputEvent(
            kind: .keyDown(keyCode: KeyConstants.kVK_Tab, modifiers: [.command], isRepeat: false),
            rawFlags: 0x100000,
            timestampMs: 10
        )

        XCTAssertEqual(engine.decide(cmdTabDown, snapshot: makeSnapshot()).action, .passThrough)

        var presets = PresetRules()
        presets.blockCmdTab = true
        let enabledSnapshot = makeSnapshot(presets: presets)
        XCTAssertEqual(engine.decide(cmdTabDown, snapshot: enabledSnapshot).action, .swallow)
        XCTAssertEqual(
            engine.decide(
                RawInputEvent(kind: .keyUp(keyCode: KeyConstants.kVK_Tab, modifiers: [.command]), rawFlags: 0x100000, timestampMs: 50),
                snapshot: enabledSnapshot
            ).action,
            .swallow
        )
    }

    func testCapsLockIsNeverSwallowedInGamingActive() {
        var engine = EventDecisionEngine()
        let customCapsRule = CustomShortcutRule(
            name: "Try Swallow Caps",
            keyCode: KeyConstants.kVK_CapsLock,
            modifiers: [],
            mode: .swallow,
            enabled: true
        )
        let snapshot = makeSnapshot(customRules: [customCapsRule])

        XCTAssertEqual(
            engine.decide(
                RawInputEvent(kind: .flagsChanged(keyCode: KeyConstants.kVK_CapsLock, rawFlags: 0x10000, modifiers: []), rawFlags: 0x10000, timestampMs: 0),
                snapshot: snapshot
            ).action,
            .passThrough
        )
        XCTAssertEqual(
            engine.decide(
                RawInputEvent(kind: .keyDown(keyCode: KeyConstants.kVK_CapsLock, modifiers: [], isRepeat: false), rawFlags: 0x10000, timestampMs: 10),
                snapshot: snapshot
            ).action,
            .passThrough
        )
        XCTAssertEqual(
            engine.decide(
                RawInputEvent(kind: .keyUp(keyCode: KeyConstants.kVK_CapsLock, modifiers: []), rawFlags: 0, timestampMs: 20),
                snapshot: snapshot
            ).action,
            .passThrough
        )
    }

    func testDegradedModeStripsControlFromCtrlSpace() {
        var engine = EventDecisionEngine()
        let rawCtrlSpace = KeyConstants.maskControl | KeyConstants.deviceLeftControl | KeyConstants.deviceRightControl
        let ctrlSpace = RawInputEvent(
            kind: .keyDown(keyCode: KeyConstants.kVK_Space, modifiers: [.control], isRepeat: false),
            rawFlags: rawCtrlSpace,
            timestampMs: 0
        )

        // Non-degraded mode passes through because Symbolic HotKeys handle ID 60.
        XCTAssertEqual(engine.decide(ctrlSpace, snapshot: makeSnapshot(isDegraded: false)).action, .passThrough)

        // Degraded mode strips all Control bits while passing Space through.
        let degradedDecision = engine.decide(ctrlSpace, snapshot: makeSnapshot(isDegraded: true))
        XCTAssertEqual(degradedDecision.action, .modifyFlags(0))
        XCTAssertNotNil(degradedDecision.matchedRuleName)

        // Also preserves non-control flags like numeric/non-coalesced bits.
        let extraFlag: UInt64 = 0x10000 // alphaShift
        let withExtra = RawInputEvent(
            kind: .keyDown(keyCode: KeyConstants.kVK_Space, modifiers: [.control], isRepeat: false),
            rawFlags: rawCtrlSpace | extraFlag,
            timestampMs: 10
        )
        XCTAssertEqual(engine.decide(withExtra, snapshot: makeSnapshot(isDegraded: true)).action, .modifyFlags(extraFlag))
    }

    func testCustomPassThroughKeyStripsRuleModifiers() {
        var engine = EventDecisionEngine()
        let customRule = CustomShortcutRule(
            name: "Option+Space",
            keyCode: KeyConstants.kVK_Space,
            modifiers: [.option],
            mode: .passThroughKey,
            enabled: true
        )
        let snapshot = makeSnapshot(customRules: [customRule])
        let optionFlags: UInt64 = 0x80000 | 0x0020 | 0x0040
        let alphaShift: UInt64 = 0x10000

        let decision = engine.decide(
            RawInputEvent(
                kind: .keyDown(keyCode: KeyConstants.kVK_Space, modifiers: [.option], isRepeat: false),
                rawFlags: optionFlags | alphaShift,
                timestampMs: 10
            ),
            snapshot: snapshot
        )
        XCTAssertEqual(decision.action, .modifyFlags(alphaShift))
        XCTAssertEqual(decision.matchedRuleName, "Option+Space")

        // Disabled rule must not apply.
        var disabledRule = customRule
        disabledRule.enabled = false
        XCTAssertEqual(
            engine.decide(
                RawInputEvent(
                    kind: .keyDown(keyCode: KeyConstants.kVK_Space, modifiers: [.option], isRepeat: false),
                    rawFlags: optionFlags,
                    timestampMs: 20
                ),
                snapshot: makeSnapshot(customRules: [disabledRule])
            ).action,
            .passThrough
        )
    }

    func testCustomSwallowRuleSwallowsPairedEvents() {
        var engine = EventDecisionEngine()
        let rule = CustomShortcutRule(
            name: "Ctrl+F1",
            keyCode: 122,
            modifiers: [.control],
            mode: .swallow,
            enabled: true
        )
        let snapshot = makeSnapshot(customRules: [rule])

        let down = engine.decide(
            RawInputEvent(kind: .keyDown(keyCode: 122, modifiers: [.control], isRepeat: false), rawFlags: KeyConstants.maskControl, timestampMs: 0),
            snapshot: snapshot
        )
        XCTAssertEqual(down.action, .swallow)
        XCTAssertEqual(down.matchedRuleName, "Ctrl+F1")

        let up = engine.decide(
            RawInputEvent(kind: .keyUp(keyCode: 122, modifiers: [.control]), rawFlags: KeyConstants.maskControl, timestampMs: 80),
            snapshot: snapshot
        )
        XCTAssertEqual(up.action, .swallow)
        XCTAssertEqual(up.matchedRuleName, "Ctrl+F1")
    }

    func testTypingInGamePassesThroughKeysAndClicksButStillDetectsToggle() {
        var engine = EventDecisionEngine()
        let modSnapshot = makeSnapshot(appState: .typingInGame, safeToggleKey: .defaultRightCommand)

        XCTAssertEqual(
            engine.decide(
                RawInputEvent(
                    kind: .mouseButtonDown,
                    rawFlags: KeyConstants.maskControl | KeyConstants.deviceLeftControl,
                    timestampMs: 0
                ),
                snapshot: modSnapshot
            ).action,
            .passThrough
        )
        XCTAssertEqual(
            engine.decide(
                RawInputEvent(kind: .keyDown(keyCode: KeyConstants.kVK_Q, modifiers: [.command], isRepeat: false), rawFlags: 0x100000, timestampMs: 10),
                snapshot: modSnapshot
            ).action,
            .passThrough
        )

        // Modifier tap passes through on toggle trigger so modifier release isn't stuck.
        XCTAssertEqual(
            engine.decide(
                RawInputEvent(kind: .flagsChanged(keyCode: KeyConstants.kVK_RightCommand, rawFlags: 0x100000 | 0x0010, modifiers: [.command]), rawFlags: 0x100000 | 0x0010, timestampMs: 100),
                snapshot: modSnapshot
            ).action,
            .passThrough
        )
        XCTAssertEqual(
            engine.decide(
                RawInputEvent(kind: .flagsChanged(keyCode: KeyConstants.kVK_RightCommand, rawFlags: 0, modifiers: []), rawFlags: 0, timestampMs: 220),
                snapshot: modSnapshot
            ).action,
            .triggerToggleMode(passThroughEvent: true)
        )

        // Key combo toggle swallows the combo event itself so it doesn't leak to the game.
        let comboSnapshot = makeSnapshot(
            appState: .gamingActive,
            safeToggleKey: .keyCombo(keyCode: 100, modifiers: [])
        )
        XCTAssertEqual(
            engine.decide(
                RawInputEvent(kind: .keyDown(keyCode: 100, modifiers: [], isRepeat: false), rawFlags: 0, timestampMs: 300),
                snapshot: comboSnapshot
            ).action,
            .triggerToggleMode(passThroughEvent: false)
        )
    }

    func testOrphanKeyUpAndModeExitResetNeverSwallowUnmatchedKeyUp() {
        var engine = EventDecisionEngine()
        let snapshot = makeSnapshot(appState: .gamingActive)

        // Orphan keyUp with no prior swallowed keyDown must pass through.
        XCTAssertEqual(
            engine.decide(
                RawInputEvent(kind: .keyUp(keyCode: KeyConstants.kVK_Q, modifiers: [.command]), rawFlags: 0x100000, timestampMs: 0),
                snapshot: snapshot
            ).action,
            .passThrough
        )

        // Swallow Cmd+Q keyDown, then resetTransientState() (simulating mode exit).
        XCTAssertEqual(
            engine.decide(
                RawInputEvent(kind: .keyDown(keyCode: KeyConstants.kVK_Q, modifiers: [.command], isRepeat: false), rawFlags: 0x100000, timestampMs: 10),
                snapshot: snapshot
            ).action,
            .swallow
        )
        engine.resetTransientState()

        // Subsequent keyUp must pass through even back in gamingActive.
        XCTAssertEqual(
            engine.decide(
                RawInputEvent(kind: .keyUp(keyCode: KeyConstants.kVK_Q, modifiers: [.command]), rawFlags: 0x100000, timestampMs: 20),
                snapshot: snapshot
            ).action,
            .passThrough
        )
    }
}
