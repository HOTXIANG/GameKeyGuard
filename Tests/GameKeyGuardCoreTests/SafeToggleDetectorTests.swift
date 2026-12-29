import XCTest
@testable import GameKeyGuardCore

final class SafeToggleDetectorTests: XCTestCase {
    func testRightCommandQuickTapTriggersToggle() {
        var detector = SafeToggleDetector()
        let toggle = SafeToggleKey.defaultRightCommand

        let down = InputEventKind.flagsChanged(
            keyCode: 54,
            rawFlags: 0x100000 | 0x0010,
            modifiers: [.command]
        )
        let up = InputEventKind.flagsChanged(
            keyCode: 54,
            rawFlags: 0,
            modifiers: []
        )

        XCTAssertFalse(detector.process(down, nowMs: 0, toggleKey: toggle))
        XCTAssertTrue(detector.process(up, nowMs: 180, toggleKey: toggle))
        // Repeated release without a new press must not re-trigger.
        XCTAssertFalse(detector.process(up, nowMs: 200, toggleKey: toggle))
    }

    func testRightCommandTapBoundaryAt400ms() {
        var detector = SafeToggleDetector()
        let toggle = SafeToggleKey.modifierTap(keyCode: 54, maxDurationMs: 400)
        let down = InputEventKind.flagsChanged(
            keyCode: 54,
            rawFlags: 0x100000 | 0x0010,
            modifiers: [.command]
        )
        let up = InputEventKind.flagsChanged(
            keyCode: 54,
            rawFlags: 0,
            modifiers: []
        )

        XCTAssertFalse(detector.process(down, nowMs: 1000, toggleKey: toggle))
        XCTAssertTrue(detector.process(up, nowMs: 1400, toggleKey: toggle))

        XCTAssertFalse(detector.process(down, nowMs: 2000, toggleKey: toggle))
        XCTAssertFalse(detector.process(up, nowMs: 2401, toggleKey: toggle))
    }

    func testRightCommandWithInterleavedKeyDownDoesNotToggle() {
        var detector = SafeToggleDetector()
        let toggle = SafeToggleKey.defaultRightCommand

        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 54, rawFlags: 0x100000 | 0x0010, modifiers: [.command]),
            nowMs: 0,
            toggleKey: toggle
        ))
        XCTAssertFalse(detector.process(
            .keyDown(keyCode: 8, modifiers: [.command], isRepeat: false),
            nowMs: 80,
            toggleKey: toggle
        ))
        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 54, rawFlags: 0, modifiers: []),
            nowMs: 150,
            toggleKey: toggle
        ))
    }

    func testRightCommandWithInterleavedOtherModifierDoesNotToggle() {
        var detector = SafeToggleDetector()
        let toggle = SafeToggleKey.defaultRightCommand

        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 54, rawFlags: 0x100000 | 0x0010, modifiers: [.command]),
            nowMs: 0,
            toggleKey: toggle
        ))
        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 56, rawFlags: 0x100000 | 0x0010 | 0x20000 | 0x0002, modifiers: [.command, .shift]),
            nowMs: 50,
            toggleKey: toggle
        ))
        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 56, rawFlags: 0x100000 | 0x0010, modifiers: [.command]),
            nowMs: 90,
            toggleKey: toggle
        ))
        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 54, rawFlags: 0, modifiers: []),
            nowMs: 140,
            toggleKey: toggle
        ))
    }

    func testRightCommandWithInterleavedMouseClickDoesNotToggle() {
        var detector = SafeToggleDetector()
        let toggle = SafeToggleKey.defaultRightCommand

        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 54, rawFlags: 0x100000 | 0x0010, modifiers: [.command]),
            nowMs: 0,
            toggleKey: toggle
        ))
        XCTAssertFalse(detector.process(.mouseButtonDown, nowMs: 60, toggleKey: toggle))
        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 54, rawFlags: 0, modifiers: []),
            nowMs: 140,
            toggleKey: toggle
        ))
    }

    func testLeftCommandDoesNotTriggerRightCommandToggle() {
        var detector = SafeToggleDetector()
        let toggle = SafeToggleKey.defaultRightCommand

        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 55, rawFlags: 0x100000 | 0x0008, modifiers: [.command]),
            nowMs: 0,
            toggleKey: toggle
        ))
        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 55, rawFlags: 0, modifiers: []),
            nowMs: 120,
            toggleKey: toggle
        ))
    }

    func testRightCommandTapFailsWhenLeftCommandAlsoHeld() {
        var detector = SafeToggleDetector()
        let toggle = SafeToggleKey.defaultRightCommand

        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 55, rawFlags: 0x100000 | 0x0008, modifiers: [.command]),
            nowMs: 0,
            toggleKey: toggle
        ))
        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 54, rawFlags: 0x100000 | 0x0008 | 0x0010, modifiers: [.command]),
            nowMs: 50,
            toggleKey: toggle
        ))
        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 54, rawFlags: 0x100000 | 0x0008, modifiers: [.command]),
            nowMs: 120,
            toggleKey: toggle
        ))
    }

    func testModifierMaskMappingCoversAllLeftRightModifiers() {
        XCTAssertEqual(SafeToggleDetector.modifierMask(forModifierKeyCode: 54), .command)
        XCTAssertEqual(SafeToggleDetector.modifierMask(forModifierKeyCode: 55), .command)
        XCTAssertEqual(SafeToggleDetector.modifierMask(forModifierKeyCode: 61), .option)
        XCTAssertEqual(SafeToggleDetector.modifierMask(forModifierKeyCode: 58), .option)
        XCTAssertEqual(SafeToggleDetector.modifierMask(forModifierKeyCode: 60), .shift)
        XCTAssertEqual(SafeToggleDetector.modifierMask(forModifierKeyCode: 56), .shift)
        XCTAssertEqual(SafeToggleDetector.modifierMask(forModifierKeyCode: 62), .control)
        XCTAssertEqual(SafeToggleDetector.modifierMask(forModifierKeyCode: 59), .control)
        XCTAssertNil(SafeToggleDetector.modifierMask(forModifierKeyCode: 49))
    }

    func testKeyComboToggleMatchesAndIgnoresRepeat() {
        var detector = SafeToggleDetector()
        let toggle = SafeToggleKey.keyCombo(keyCode: 100, modifiers: [])

        XCTAssertTrue(detector.process(
            .keyDown(keyCode: 100, modifiers: [], isRepeat: false),
            nowMs: 10,
            toggleKey: toggle
        ))
        XCTAssertFalse(detector.process(
            .keyDown(keyCode: 100, modifiers: [], isRepeat: true),
            nowMs: 60,
            toggleKey: toggle
        ))
        XCTAssertFalse(detector.process(
            .keyDown(keyCode: 100, modifiers: [.option], isRepeat: false),
            nowMs: 100,
            toggleKey: toggle
        ))
    }

    func testConflictCheckerDetectsComboConflictAndDuplicate() {
        let toggleCombo = SafeToggleKey.keyCombo(keyCode: 42, modifiers: [.option])
        XCTAssertTrue(ShortcutConflictChecker.conflictsWithToggleKey(
            keyCode: 42,
            modifiers: [.option],
            toggleKey: toggleCombo
        ))
        XCTAssertFalse(ShortcutConflictChecker.conflictsWithToggleKey(
            keyCode: 42,
            modifiers: [.command],
            toggleKey: toggleCombo
        ))

        let modTapToggle = SafeToggleKey.defaultRightCommand
        XCTAssertTrue(ShortcutConflictChecker.conflictsWithToggleKey(
            keyCode: 54,
            modifiers: [],
            toggleKey: modTapToggle
        ))
        XCTAssertFalse(ShortcutConflictChecker.conflictsWithToggleKey(
            keyCode: 49,
            modifiers: [.command],
            toggleKey: modTapToggle
        ))

        let conflictingEnabled = CustomShortcutRule(
            name: "Option+Backslash",
            keyCode: 42,
            modifiers: [.option],
            mode: .swallow,
            enabled: true
        )
        let conflictingDisabled = CustomShortcutRule(
            name: "Disabled Conflict",
            keyCode: 42,
            modifiers: [.option],
            mode: .passThroughKey,
            enabled: false
        )
        let unrelated = CustomShortcutRule(
            name: "Option+Space",
            keyCode: 49,
            modifiers: [.option],
            mode: .passThroughKey,
            enabled: true
        )
        let rules = [conflictingEnabled, conflictingDisabled, unrelated]

        XCTAssertEqual(
            ShortcutConflictChecker.findConflictingRules(for: toggleCombo, in: rules),
            [conflictingEnabled.id]
        )

        XCTAssertEqual(
            ShortcutConflictChecker.findDuplicateRule(
                keyCode: 42,
                modifiers: [.option],
                in: rules,
                excludingID: nil
            ),
            conflictingEnabled.id
        )
        XCTAssertEqual(
            ShortcutConflictChecker.findDuplicateRule(
                keyCode: 42,
                modifiers: [.option],
                in: rules,
                excludingID: conflictingEnabled.id
            ),
            conflictingDisabled.id
        )
        XCTAssertNil(
            ShortcutConflictChecker.findDuplicateRule(
                keyCode: 49,
                modifiers: [.option],
                in: rules,
                excludingID: unrelated.id
            )
        )
    }

    func testResetCancelsPendingModifierTap() {
        var detector = SafeToggleDetector()
        let toggle = SafeToggleKey.defaultRightCommand

        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 54, rawFlags: 0x100000 | 0x0010, modifiers: [.command]),
            nowMs: 0,
            toggleKey: toggle
        ))
        detector.reset()
        XCTAssertFalse(detector.process(
            .flagsChanged(keyCode: 54, rawFlags: 0, modifiers: []),
            nowMs: 100,
            toggleKey: toggle
        ))
    }
}
