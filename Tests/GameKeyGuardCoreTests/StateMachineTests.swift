import XCTest
@testable import GameKeyGuardCore

final class StateMachineTests: XCTestCase {
    private let gameA = ProcessDescriptor(
        pid: 1001,
        bundleIdentifier: "com.example.gamea",
        localizedName: "Game A",
        executablePath: "/Applications/GameA.app/Contents/MacOS/GameA",
        bundlePath: "/Applications/GameA.app",
        categoryType: "public.app-category.games"
    )

    private let gameB = ProcessDescriptor(
        pid: 1002,
        bundleIdentifier: "com.example.gameb",
        localizedName: "Game B",
        executablePath: "/Applications/GameB.app/Contents/MacOS/GameB",
        bundlePath: "/Applications/GameB.app",
        categoryType: "public.app-category.action-games"
    )

    private let nonGame = ProcessDescriptor(
        pid: 2001,
        bundleIdentifier: "com.apple.Safari",
        localizedName: "Safari",
        executablePath: "/Applications/Safari.app/Contents/MacOS/Safari",
        bundlePath: "/Applications/Safari.app",
        categoryType: "public.app-category.productivity"
    )

    private let selfApp = ProcessDescriptor(
        pid: 9001,
        bundleIdentifier: "com.hotxiang.GameKeyGuard",
        localizedName: "GameKeyGuard",
        executablePath: "/Applications/GameKeyGuard.app/Contents/MacOS/GameKeyGuard",
        bundlePath: "/Applications/GameKeyGuard.app"
    )

    private let abc = "com.apple.keylayout.ABC"
    private let pinyin = "com.apple.inputmethod.SCIM.ITABC"
    private let shuangpin = "com.apple.inputmethod.SCIM.Shuangpin"

    private func makeContext(
        config: AppConfig = .default,
        isTrusted: Bool = true,
        currentID: String? = "com.apple.inputmethod.SCIM.ITABC",
        currentIsASCII: Bool = false,
        englishID: String? = "com.apple.keylayout.ABC",
        englishName: String? = "ABC",
        typingID: String? = "com.apple.inputmethod.SCIM.ITABC",
        typingName: String? = "拼音",
        nowMs: Int64 = 1_000
    ) -> StateContext {
        StateContext(
            config: config,
            isAccessibilityTrusted: isTrusted,
            currentInputSourceID: currentID,
            currentInputSourceIsASCIICapable: currentIsASCII,
            englishInputSourceID: englishID,
            englishDisplayName: englishName,
            typingInputSourceID: typingID,
            typingDisplayName: typingName,
            nowMs: nowMs
        )
    }

    func testIdleToGamingActiveSuspendsSwitchesAndShowsHUD() {
        var fsm = StateMachine()
        let ctx = makeContext()

        let effects = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: ctx)

        XCTAssertEqual(fsm.state, .gamingActive)
        XCTAssertEqual(fsm.activeGame, gameA)
        XCTAssertEqual(fsm.preGameInputSourceID, pinyin)
        XCTAssertTrue(effects.contains(.suspendSystemProtections(presets: ctx.config.presets, customRules: ctx.config.customRules, savedInputSourceID: pinyin)))
        XCTAssertTrue(effects.contains(.switchInputSource(abc)))
        XCTAssertTrue(effects.contains(.setDriftGuardEnabled(true)))
        XCTAssertTrue(effects.contains(.setEventTapMode(.gamingFull)))
        XCTAssertTrue(effects.contains { effect in
            if case let .showHUD(msg) = effect { return !msg.isTypingMode }
            return false
        })

        // showHUD = false suppresses HUD
        var quietFSM = StateMachine()
        let quietCtx = makeContext(config: AppConfig(showHUD: false))
        let quietEffects = quietFSM.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: quietCtx)
        XCTAssertFalse(quietEffects.contains { effect in
            if case .showHUD = effect { return true }
            return false
        })
    }

    func testGamingActiveToIdleRestoresSystemAndPreGameInputSource() {
        var fsm = StateMachine()
        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext())

        let effects = fsm.handle(.foregroundAppChanged(nonGame, isSelf: false, isSelfSettingsWindow: false), context: makeContext(currentID: abc, currentIsASCII: true))

        XCTAssertEqual(fsm.state, .idle)
        XCTAssertNil(fsm.activeGame)
        XCTAssertNil(fsm.preGameInputSourceID)
        XCTAssertTrue(effects.contains(.setEventTapMode(.disabled)))
        XCTAssertTrue(effects.contains(.setDriftGuardEnabled(false)))
        XCTAssertTrue(effects.contains(.restoreTrackedSystemProtections(restoreInputSourceID: pinyin)))
    }

    func testLeavingTypingInGameAndReturningToGameAlwaysEntersGamingActive() {
        var fsm = StateMachine()
        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext())
        let enterTyping = fsm.handle(.safeTogglePressed, context: makeContext(currentID: abc, currentIsASCII: true))
        XCTAssertEqual(fsm.state, .typingInGame)
        XCTAssertTrue(enterTyping.contains(.setDriftGuardEnabled(false)))
        XCTAssertTrue(enterTyping.contains(.restoreTrackedSystemProtections(restoreInputSourceID: nil)))
        XCTAssertTrue(enterTyping.contains(.switchInputSource(pinyin)))
        XCTAssertTrue(enterTyping.contains(.setEventTapMode(.typingToggleOnly)))
        XCTAssertTrue(enterTyping.contains { effect in
            if case let .showHUD(msg) = effect { return msg.isTypingMode }
            return false
        })

        let exitEffects = fsm.handle(.foregroundAppChanged(nonGame, isSelf: false, isSelfSettingsWindow: false), context: makeContext(currentID: pinyin, currentIsASCII: false))
        XCTAssertEqual(fsm.state, .idle)
        XCTAssertTrue(exitEffects.contains(.restoreTrackedSystemProtections(restoreInputSourceID: pinyin)))

        let reenterEffects = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext(currentID: pinyin, currentIsASCII: false))
        XCTAssertEqual(fsm.state, .gamingActive)
        XCTAssertTrue(reenterEffects.contains(.setEventTapMode(.gamingFull)))
    }

    func testMenuBarSelfActivationPreservesActiveGameWhileSettingsWindowEntersIdle() {
        var fsm = StateMachine()
        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext())

        let menuBarEffects = fsm.handle(.foregroundAppChanged(selfApp, isSelf: true, isSelfSettingsWindow: false), context: makeContext(currentID: abc, currentIsASCII: true))
        XCTAssertEqual(fsm.state, .gamingActive)
        XCTAssertEqual(fsm.activeGame, gameA)
        XCTAssertEqual(fsm.preGameInputSourceID, pinyin)
        XCTAssertTrue(menuBarEffects.isEmpty)

        let settingsEffects = fsm.handle(.foregroundAppChanged(selfApp, isSelf: true, isSelfSettingsWindow: true), context: makeContext(currentID: abc, currentIsASCII: true))
        XCTAssertEqual(fsm.state, .idle)
        XCTAssertNil(fsm.activeGame)
        XCTAssertTrue(settingsEffects.contains(.setEventTapMode(.disabled)))
        XCTAssertTrue(settingsEffects.contains(.restoreTrackedSystemProtections(restoreInputSourceID: pinyin)))
    }

    func testStartingGameOnEnglishABCUsesPreferredTypingInputSourceAndRestoresABCOnExit() {
        var fsm = StateMachine()
        let config = AppConfig(preferredTypingInputSourceID: pinyin)
        let enterCtx = makeContext(config: config, currentID: abc, currentIsASCII: true, typingID: pinyin, typingName: "拼音")

        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: enterCtx)
        XCTAssertEqual(fsm.state, .gamingActive)
        XCTAssertEqual(fsm.preGameInputSourceID, abc)

        let toggleEffects = fsm.handle(.safeTogglePressed, context: enterCtx)
        XCTAssertEqual(fsm.state, .typingInGame)
        XCTAssertTrue(toggleEffects.contains(.switchInputSource(pinyin)))
        XCTAssertEqual(fsm.preGameInputSourceID, abc)

        let exitEffects = fsm.handle(.foregroundAppChanged(nonGame, isSelf: false, isSelfSettingsWindow: false), context: makeContext(config: config, currentID: pinyin, currentIsASCII: false))
        XCTAssertEqual(fsm.state, .idle)
        XCTAssertTrue(exitEffects.contains(.restoreTrackedSystemProtections(restoreInputSourceID: abc)))
    }

    func testToggleBackToGamingRemembersSessionTypingInputSource() {
        var fsm = StateMachine()
        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext(currentID: pinyin, currentIsASCII: false))
        _ = fsm.handle(.safeTogglePressed, context: makeContext(currentID: abc, currentIsASCII: true))
        XCTAssertEqual(fsm.state, .typingInGame)

        // User switched to Shuangpin while typing in game
        let returnEffects = fsm.handle(.safeTogglePressed, context: makeContext(currentID: shuangpin, currentIsASCII: false))
        XCTAssertEqual(fsm.state, .gamingActive)
        XCTAssertEqual(fsm.sessionTypingInputSourceID, shuangpin)
        XCTAssertTrue(returnEffects.contains(.setEventTapMode(.gamingFull)))
        XCTAssertTrue(returnEffects.contains(.switchInputSource(abc)))
        XCTAssertTrue(returnEffects.contains(.setDriftGuardEnabled(true)))

        // Next toggle into typingInGame switches to remembered Shuangpin even if context typingID is default pinyin
        let secondTyping = fsm.handle(.safeTogglePressed, context: makeContext(currentID: abc, currentIsASCII: true, typingID: pinyin))
        XCTAssertEqual(fsm.state, .typingInGame)
        XCTAssertTrue(secondTyping.contains(.switchInputSource(shuangpin)))
    }

    func testGameToGameSwitchPreservesOriginalPreGameInputSourceAndReentersGamingActive() {
        var fsm = StateMachine()
        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext(currentID: pinyin, currentIsASCII: false))
        XCTAssertEqual(fsm.preGameInputSourceID, pinyin)

        _ = fsm.handle(.safeTogglePressed, context: makeContext(currentID: abc, currentIsASCII: true))
        XCTAssertEqual(fsm.state, .typingInGame)

        // Switch directly from Game A (in typingInGame) to Game B while current input source is ASCII
        let switchEffects = fsm.handle(.foregroundAppChanged(gameB, isSelf: false, isSelfSettingsWindow: false), context: makeContext(currentID: abc, currentIsASCII: true))
        XCTAssertEqual(fsm.state, .gamingActive)
        XCTAssertEqual(fsm.activeGame, gameB)
        XCTAssertEqual(fsm.preGameInputSourceID, pinyin)
        XCTAssertTrue(switchEffects.contains(.suspendSystemProtections(presets: AppConfig.default.presets, customRules: [], savedInputSourceID: pinyin)))
        XCTAssertTrue(switchEffects.contains(.switchInputSource(abc)))
        XCTAssertTrue(switchEffects.contains(.setDriftGuardEnabled(true)))
        XCTAssertTrue(switchEffects.contains(.setEventTapMode(.gamingFull)))

        // Leaving Game B still restores original pinyin
        let exitEffects = fsm.handle(.foregroundAppChanged(nonGame, isSelf: false, isSelfSettingsWindow: false), context: makeContext(currentID: abc, currentIsASCII: true))
        XCTAssertTrue(exitEffects.contains(.restoreTrackedSystemProtections(restoreInputSourceID: pinyin)))
    }

    func testDriftGuardRespectsAutoSwitchAndProtectTogglesAndThrottles300ms() {
        // 1. Both enabled -> reverts drift with 300ms cooldown
        var fsm = StateMachine()
        let onCtx = makeContext(nowMs: 1_000)
        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: onCtx)

        // Same as English -> ignored
        XCTAssertTrue(fsm.handle(.inputSourceChangedExternally(abc, isASCIICapable: true), context: makeContext(nowMs: 1_050)).isEmpty)

        // First drift -> reverts
        let revert1 = fsm.handle(.inputSourceChangedExternally(pinyin, isASCIICapable: false), context: makeContext(nowMs: 1_100))
        XCTAssertTrue(revert1.contains(.switchInputSource(abc)))

        // Within 300ms (1399 - 1100 = 299) -> throttled
        XCTAssertTrue(fsm.handle(.inputSourceChangedExternally(pinyin, isASCIICapable: false), context: makeContext(nowMs: 1_399)).isEmpty)

        // At 300ms (1400 - 1100 = 300) -> reverts again
        let revert2 = fsm.handle(.inputSourceChangedExternally(pinyin, isASCIICapable: false), context: makeContext(nowMs: 1_400))
        XCTAssertTrue(revert2.contains(.switchInputSource(abc)))

        // 2. autoSwitchInputSource = false -> no switch, no drift guard, ignores drift
        var noAutoFSM = StateMachine()
        let noAutoConfig = AppConfig(autoSwitchInputSource: false)
        let enterNoAuto = noAutoFSM.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext(config: noAutoConfig))
        XCTAssertFalse(enterNoAuto.contains { effect in
            if case .switchInputSource = effect { return true }
            return false
        })
        XCTAssertTrue(enterNoAuto.contains(.setDriftGuardEnabled(false)))
        XCTAssertTrue(noAutoFSM.handle(.inputSourceChangedExternally(pinyin, isASCIICapable: false), context: makeContext(config: noAutoConfig, nowMs: 2_000)).isEmpty)

        // 3. protectInputSourceSwitch = false -> drift guard off, ignores drift
        var noProtectFSM = StateMachine()
        let noProtectConfig = AppConfig(presets: PresetRules(protectInputSourceSwitch: false))
        let enterNoProtect = noProtectFSM.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext(config: noProtectConfig))
        XCTAssertTrue(enterNoProtect.contains(.setDriftGuardEnabled(false)))
        XCTAssertTrue(noProtectFSM.handle(.inputSourceChangedExternally(pinyin, isASCIICapable: false), context: makeContext(config: noProtectConfig, nowMs: 2_000)).isEmpty)
    }

    func testSleepLockRestoresImmediatelyAndWakeReevaluatesForeground() {
        var fsm = StateMachine()
        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext())

        let sleepEffects = fsm.handle(.systemWillSleepOrLock, context: makeContext(currentID: abc, currentIsASCII: true))
        XCTAssertEqual(fsm.state, .idle)
        XCTAssertTrue(sleepEffects.contains(.setEventTapMode(.disabled)))
        XCTAssertTrue(sleepEffects.contains(.setDriftGuardEnabled(false)))
        XCTAssertTrue(sleepEffects.contains(.restoreTrackedSystemProtections(restoreInputSourceID: pinyin)))

        let wakeGame = fsm.handle(.systemDidWake(currentForeground: gameA), context: makeContext(currentID: pinyin, currentIsASCII: false))
        XCTAssertEqual(fsm.state, .gamingActive)
        XCTAssertTrue(wakeGame.contains(.setEventTapMode(.gamingFull)))
    }

    func testMasterOffAndUntrustedAccessibilityPauseAndRestore() {
        var fsm = StateMachine()
        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext())

        let masterOff = fsm.handle(.masterSwitchChanged(false), context: makeContext(currentID: abc, currentIsASCII: true))
        XCTAssertEqual(fsm.state, .paused)
        XCTAssertTrue(masterOff.contains(.setEventTapMode(.disabled)))
        XCTAssertTrue(masterOff.contains(.restoreTrackedSystemProtections(restoreInputSourceID: pinyin)))

        let masterOn = fsm.handle(.masterSwitchChanged(true), context: makeContext(config: AppConfig(masterEnabled: true), isTrusted: true))
        XCTAssertEqual(fsm.state, .idle)
        XCTAssertFalse(masterOn.isEmpty)

        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext())
        XCTAssertEqual(fsm.state, .gamingActive)

        let untrusted = fsm.handle(.accessibilityTrustChanged(false), context: makeContext(isTrusted: false))
        XCTAssertEqual(fsm.state, .paused)
        XCTAssertTrue(untrusted.contains(.setEventTapMode(.disabled)))
        XCTAssertTrue(untrusted.contains(.restoreTrackedSystemProtections(restoreInputSourceID: pinyin)))

        _ = fsm.handle(.accessibilityTrustChanged(true), context: makeContext(isTrusted: true))
        XCTAssertEqual(fsm.state, .idle)
    }

    func testManualRestoreTrackedRestoresAndExitsToIdle() {
        var fsm = StateMachine()
        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext())

        let effects = fsm.handle(.manualRestoreTracked, context: makeContext(currentID: abc, currentIsASCII: true))
        XCTAssertEqual(fsm.state, .idle)
        XCTAssertNil(fsm.activeGame)
        XCTAssertNil(fsm.preGameInputSourceID)
        XCTAssertTrue(effects.contains(.setEventTapMode(.disabled)))
        XCTAssertTrue(effects.contains(.setDriftGuardEnabled(false)))
        XCTAssertTrue(effects.contains(.restoreTrackedSystemProtections(restoreInputSourceID: pinyin)))
    }

    func testAppWillTerminateRestoresSynchronously() {
        var fsm = StateMachine()
        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext())

        let effects = fsm.handle(.appWillTerminate, context: makeContext(currentID: abc, currentIsASCII: true))
        XCTAssertEqual(fsm.state, .idle)
        XCTAssertNil(fsm.activeGame)
        XCTAssertNil(fsm.preGameInputSourceID)
        XCTAssertTrue(effects.contains(.setEventTapMode(.disabled)))
        XCTAssertTrue(effects.contains(.setDriftGuardEnabled(false)))
        XCTAssertTrue(effects.contains(.restoreTrackedSystemProtections(restoreInputSourceID: pinyin)))
    }

    func testConfigUpdatedExitsWhenActiveGameDenylistedAndRefreshesDriftGuard() {
        var fsm = StateMachine()
        _ = fsm.handle(.foregroundAppChanged(gameA, isSelf: false, isSelfSettingsWindow: false), context: makeContext())

        let noAutoConfig = AppConfig(autoSwitchInputSource: false)
        let driftOff = fsm.handle(.configUpdated(noAutoConfig), context: makeContext(config: .default))
        XCTAssertEqual(fsm.state, .gamingActive)
        XCTAssertTrue(driftOff.contains(.setDriftGuardEnabled(false)))

        let denied = AppConfig(denylist: [GameMatchRule(displayName: "Game A", matcher: .bundleIdentifier("com.example.gamea"))])
        let denyEffects = fsm.handle(.configUpdated(denied), context: makeContext(config: noAutoConfig))
        XCTAssertEqual(fsm.state, .idle)
        XCTAssertTrue(denyEffects.contains(.restoreTrackedSystemProtections(restoreInputSourceID: pinyin)))
    }
}
