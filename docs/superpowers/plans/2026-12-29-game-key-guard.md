# GameKeyGuard Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build `GameKeyGuard`, a standalone non-sandboxed macOS 14+ menu bar app (plus companion `gamekeyguard-watchdog` helper) that automatically detects foreground games (including Minecraft Java), prevents interfering macOS shortcuts and mouse translations without dropping underlying game inputs, manages English/Pinyin input source switching via a safe toggle key, and guarantees safe restoration even on `SIGKILL`.

**Architecture:** Three SwiftPM targets — `GameKeyGuardCore` (pure testable state machine, event decision engine, game process classifier, config/snapshot stores, `ProcessInspector`/`ExternalAppTracker`, and macOS CGS/TIS/CFPreferences controllers), `GameKeyGuard` (SwiftUI `MenuBarExtra(.window)` + 4-tab Settings + non-activating fullscreen-safe HUD + dedicated background-RunLoop `CGEventTapManager` + `WorkspaceObserver`), and `gamekeyguard-watchdog` (zero-CPU pipe-monitored companion executable bundled in `Contents/MacOS/` that runs `RecoveryExecutor` immediately on parent crash or `SIGKILL`).

**Tech Stack:** Swift 6 / SwiftPM (`swift-tools-version: 6.0`, macOS 14.0+ deployment target), SwiftUI + AppKit (`NSPanel`, `NSWorkspace`), CoreGraphics (`CGEventTap`, dynamically resolved `CGS*SymbolicHotKey*`), Carbon HIToolbox (`TIS*` Input Source APIs), ApplicationServices (`AXIsProcessTrustedWithOptions`, `AXUIElement`), Darwin (`sysctl` `KERN_PROCARGS2`), `ServiceManagement` (`SMAppService`), XCTest.

**Spec:** `docs/superpowers/specs/2026-12-29-game-key-guard-design.md`

---

## Global Constraints

- Target OS: macOS 14.0+ (Sonoma 及以上), Apple Silicon / Universal, non-sandboxed standalone `.app` (`LSUIElement = true`, `CFBundleIdentifier = com.hotxiang.GameKeyGuard`), zero external driver dependencies, zero network requests.
- Permissions: Accessibility (`AXIsProcessTrustedWithOptions`) ONLY — never request Screen Recording (`CGWindowListCopyWindowInfo` window names must NOT be used; use `KERN_PROCARGS2` + `AXUIElement` with short timeout).
- `CGEventTap` callback must be `O(1)` lock-bounded/fast: zero synchronous AppKit, Carbon TIS, or disk IO inside the callback; must handle `tapDisabledByTimeout` & `tapDisabledByUserInput`; must disable tap (`CGEvent.tapEnable(..., false)`) while in `idle` or `paused`.
- `Ctrl + Left Click` (`leftMouseDown`, `leftMouseUp`, `leftMouseDragged`) must clear BOTH `.maskControl` (`0x40000`) AND device-dependent Control masks (`0x0001` / `0x2000`), preserving other modifiers and never synthesizing keyboard Control key-up.
- `Caps Lock` (`kVK_CapsLock = 57`) must NEVER be swallowed in `CGEventTap`; only if `TISRomanSwitchState == 1` in `kCFPreferencesGlobalDomain` is it snapshotted and temporarily set to `0` (and restored to `1` on exit/recovery) without restarting `TextInputMenuAgent`.
- Symbolic HotKeys (`CGSSetSymbolicHotKeyEnabled` / `CGSIsSymbolicHotKeyEnabled` / `CGSGetSymbolicHotKeyValue`) must be dynamically loaded via `dlopen`/`dlsym`, degrade gracefully to `CGEventTap`-only if unavailable, only disable IDs that were originally enabled (`true`), and write `recovery-snapshot.json` atomically BEFORE mutating any system setting.
- Crash/`kill -9` safety: `gamekeyguard-watchdog` must be bundled at `GameKeyGuard.app/Contents/MacOS/gamekeyguard-watchdog`, block on an inherited pipe read-end until EOF, and immediately restore `disabledHotKeyIDs`, `savedTISRomanSwitchState`, and `savedInputSourceID` from `recovery-snapshot.json` if still present.
- Privacy: in-memory diagnostic ring buffer capped at 200 entries; NEVER log raw keystroke characters or clipboard contents.
- Data storage: `~/Library/Application Support/GameKeyGuard/config.json` and `~/Library/Application Support/GameKeyGuard/recovery-snapshot.json`.

## Review Focus

1. **Menu bar popover transient focus vs Settings window focus while gaming**: Clicking the `GameKeyGuard` menu bar icon must keep `lastExternalApp` pointing at the game (never `GameKeyGuard`), while opening `GameKeyGuard`'s Settings window must transition cleanly to `idle` (disabling `CGEventTap` and restoring Symbolic HotKeys) so shortcut recording is never blocked by our own tap. *(Pinned in Task 5 & Task 8)*
2. **Launching a game while already on English (`ABC`) and toggling to Typing Mode**: Because `preGameInputSourceID` is already ASCII (`ABC`), pressing `SafeToggleKey` to enter `typingInGame` must switch to `preferredTypingInputSourceID` (e.g., `com.apple.inputmethod.SCIM.ITABC`), whereas leaving the game to a non-game app must still restore the original `ABC`. *(Pinned in Task 5)*
3. **Orphan `keyUp` / key-repeat / mid-hold transition race**: If a swallowed key (e.g., `Cmd+Q`) is held when exiting `gamingActive`, or a `keyUp` arrives for a key whose `keyDown` happened before `gamingActive`, `EventDecisionEngine` must clear `swallowedKeyCodes` on mode exit and never swallow an unmatched `keyUp`. *(Pinned in Task 3)*
4. **Input-source drift notification feedback loop**: Self-triggered `TISSelectInputSource` calls emit `kTISNotifySelectedKeyboardInputSourceChanged`; the drift guard must ignore self-initiated switches and throttle rapid external drift notifications so it never loops endlessly. *(Pinned in Task 5 & Task 6)*
5. **Rapid game-to-game switching & rapid `SafeToggleKey` toggling**: Switching from Game A directly to Game B (or rapidly toggling `gamingActive <-> typingInGame`) must never overwrite the original `preGameInputSourceID` or drop originally-enabled `disabledHotKeyIDs` from `recovery-snapshot.json`. *(Pinned in Task 5 & Task 6)*

## File Structure

- `Package.swift` — SwiftPM manifest declaring `GameKeyGuardCore`, `GameKeyGuard`, `gamekeyguard-watchdog`, and `GameKeyGuardCoreTests` (macOS 14+, Swift 6).
- `.gitignore` — Excludes `.build/`, `build/`, `.swiftpm/`, `DerivedData/`, `.DS_Store`.
- `scripts/bundle-app.sh` — Builds release binaries, assembles `build/GameKeyGuard.app` with `Info.plist` and sibling watchdog binary, signs cleanly, and verifies bundle integrity.
- `README.md` — Build, signing/TCC Accessibility grant note, usage, and architecture summary.
- `Sources/GameKeyGuardCore/Models/AppConfig.swift` — Domain types (`AppState`, `ModifierFlags`, `SafeToggleKey`, `CustomRuleMode`, `CustomShortcutRule`, `PresetRules`, `HeuristicSettings`, `GameMatcher`, `GameMatchRule`, `AppConfig`).
- `Sources/GameKeyGuardCore/Models/RecoverySnapshot.swift` — `RecoverySnapshot` and atomic `RecoverySnapshotStore`.
- `Sources/GameKeyGuardCore/Persistence/ConfigStore.swift` — Atomic JSON persistence for `AppConfig` with schema versioning and safe `.default` fallback.
- `Sources/GameKeyGuardCore/Engine/DiagnosticLogBuffer.swift` — Fixed-capacity (200) in-memory redacted diagnostic ring buffer.
- `Sources/GameKeyGuardCore/Engine/SafeToggleDetector.swift` — `InputEventKind` and single-modifier tap (`≤ 400ms`, zero interleaved key/mouse) / key-combo toggle detector.
- `Sources/GameKeyGuardCore/Engine/ShortcutConflictChecker.swift` — Toggle-key conflict and duplicate-rule validation helpers.
- `Sources/GameKeyGuardCore/Engine/EventDecisionEngine.swift` — Pure `CGEventTap` decision engine (`stripControlOnLeftClick`, `swallow` with paired `keyUp`, `stripModifiers`, `Caps Lock` pass-through).
- `Sources/GameKeyGuardCore/Engine/GameProcessClassifier.swift` — `ProcessDescriptor`, `ClassificationResult`, priority rules (`Denylist > Allowlist > Heuristics`), launcher exclusions, Minecraft/Java tokens, smart rule builder.
- `Sources/GameKeyGuardCore/Engine/StateMachine.swift` — Pure 4-state machine producing explicit `StateSideEffect` values for every lifecycle/user/system event.
- `Sources/GameKeyGuardCore/System/SystemProtocols.swift` — Injectable backend protocols and DTOs for Symbolic HotKeys, `TISRomanSwitchState`, and TIS input sources.
- `Sources/GameKeyGuardCore/System/SymbolicHotKeyController.swift` — Dynamic `dlopen`/`dlsym` `CGS*SymbolicHotKey*` backend, preset ID groups, tracked suspend/restore, custom `passThroughKey` lookup, degraded-mode reporting, and disaster-recovery force-enable.
- `Sources/GameKeyGuardCore/System/TISRomanSwitchController.swift` — `CFPreferences` backend for `TISRomanSwitchState` snapshot/suspend/restore (never restarts `TextInputMenuAgent`).
- `Sources/GameKeyGuardCore/System/InputSourceController.swift` — Carbon TIS backend, default English/typing resolution, CJKV single retry, and self-switch suppression flag.
- `Sources/GameKeyGuardCore/System/RecoveryExecutor.swift` — Snapshot-driven full restoration helper shared by main app startup recovery, manual recovery, and `gamekeyguard-watchdog`.
- `Sources/GameKeyGuardCore/System/ProcessInspector.swift` — Darwin `KERN_PROCARGS2` argument reader, `AXUIElement` short-timeout window-title reader (no Screen Recording), and `ExternalAppTracker` self-PID filter.
- `Sources/GameKeyGuardWatchdog/main.swift` — Zero-CPU anonymous-pipe EOF watcher that executes recovery from `recovery-snapshot.json` when the main app dies or receives `SIGKILL`.
- `Sources/GameKeyGuardApp/App/GameKeyGuardApp.swift` — `@main` SwiftUI app hosting `MenuBarExtra(.window)` and `Settings` window scene.
- `Sources/GameKeyGuardApp/App/AppController.swift` — `@MainActor @Observable` coordinator owning startup recovery, watchdog lifecycle, signal handlers, `StateMachine`, system controllers, event tap, HUD, and UI bindings.
- `Sources/GameKeyGuardApp/System/AccessibilityPermission.swift` — `AXIsProcessTrustedWithOptions` check/prompt and System Settings deep-link helper.
- `Sources/GameKeyGuardApp/System/WorkspaceObserver.swift` — `NSWorkspace` activation/sleep/screen-sleep/wake observer and Settings-window focus tracker.
- `Sources/GameKeyGuardApp/System/CGEventTapManager.swift` — Dedicated background `Thread` + `CFRunLoop` hosting `CGEventTap` with `OSAllocatedUnfairLock` snapshot state and timeout auto-reenable.
- `Sources/GameKeyGuardApp/System/WatchdogLauncher.swift` — Launches sibling `gamekeyguard-watchdog` with an anonymous `Pipe` and retains the write handle until shutdown.
- `Sources/GameKeyGuardApp/UI/MenuBarPopoverView.swift` — Status pill, `lastExternalApp` one-click allow/deny, active protection summary, master switch, Settings `⌘,`, tracked restore, Quit `⌘Q`.
- `Sources/GameKeyGuardApp/UI/HUDPanelController.swift` — Non-activating, click-through, fullscreen-auxiliary `NSPanel` with `1.2s` fade-in/out.
- `Sources/GameKeyGuardApp/UI/ShortcutRecorderView.swift` — Local `NSEvent` recorder supporting single-modifier tap and modifier+key combos with conflict warnings.
- `Sources/GameKeyGuardApp/UI/SettingsView.swift` — 4-tab native macOS settings window (`通用`, `快捷键防护`, `游戏识别`, `状态与诊断`).
- `Tests/GameKeyGuardCoreTests/` — `ConfigAndSnapshotTests.swift`, `SafeToggleDetectorTests.swift`, `EventDecisionEngineTests.swift`, `GameProcessClassifierTests.swift`, `StateMachineTests.swift`, `RecoveryAndSymbolicHotKeyTests.swift`, `WatchdogIntegrationTests.swift`, `ProcessInspectorTests.swift`.

---

### Task 1: SwiftPM Package Scaffold, Domain Models, `ConfigStore`, `RecoverySnapshotStore`, and `DiagnosticLogBuffer`

**Files:**
- Create: `.gitignore`
- Create: `Package.swift`
- Create: `Sources/GameKeyGuardCore/Models/AppConfig.swift`
- Create: `Sources/GameKeyGuardCore/Models/RecoverySnapshot.swift`
- Create: `Sources/GameKeyGuardCore/Persistence/ConfigStore.swift`
- Create: `Sources/GameKeyGuardCore/Engine/DiagnosticLogBuffer.swift`
- Create: `Tests/GameKeyGuardCoreTests/ConfigAndSnapshotTests.swift`

**Interfaces:**
- Consumes: Foundation only.
- Produces:
  - `AppState: String, Codable, Sendable, Equatable` (`paused`, `idle`, `gamingActive`, `typingInGame`)
  - `ModifierFlags: OptionSet, Codable, Sendable, Hashable` (`rawValue: UInt8`; `.command`, `.control`, `.option`, `.shift`; `init(cgEventFlags: UInt64)`, `var cgEventFlags: UInt64`, `var displaySymbols: String`)
  - `SafeToggleKey: Codable, Sendable, Equatable` (`.modifierTap(keyCode: UInt16, maxDurationMs: Int = 400)`, `.keyCombo(keyCode: UInt16, modifiers: ModifierFlags)`, `static let defaultRightCommand`)
  - `CustomRuleMode: String, Codable, Sendable, Equatable` (`.swallow`, `.passThroughKey`)
  - `CustomShortcutRule: Identifiable, Codable, Sendable, Equatable` (`id: UUID`, `name: String`, `keyCode: UInt16`, `modifiers: ModifierFlags`, `mode: CustomRuleMode`, `enabled: Bool`)
  - `PresetRules: Codable, Sendable, Equatable` (`fixCtrlLeftClick = true`, `protectInputSourceSwitch = true`, `protectMissionControlAndSpaces = true`, `protectSpotlight = true`, `blockCmdQ = true`, `blockCmdH = true`, `blockCmdW = true`, `blockCmdM = true`, `blockCmdTab = false`)
  - `HeuristicSettings: Codable, Sendable, Equatable` (`matchAppStoreGameCategory = true`, `matchKnownGamePaths = true`, `matchMinecraftJava = true`, `matchKnownGameBundleIDs = true`)
  - `GameMatcher: Codable, Sendable, Equatable` (`.bundleIdentifier(String)`, `.executablePath(String)`, `.executableAndTokens(executablePath: String, argumentKeywords: [String], windowTitleKeywords: [String])`)
  - `GameMatchRule: Identifiable, Codable, Sendable, Equatable` (`id: UUID`, `displayName: String`, `matcher: GameMatcher`)
  - `AppConfig: Codable, Sendable, Equatable` (`schemaVersion = 1`, `masterEnabled = true`, `launchAtLogin = false`, `showHUD = true`, `autoSwitchInputSource = true`, `englishInputSourceID: String? = nil`, `preferredTypingInputSourceID: String? = nil`, `safeToggleKey: SafeToggleKey = .defaultRightCommand`, `presets = PresetRules()`, `customRules: [CustomShortcutRule] = []`, `heuristics = HeuristicSettings()`, `allowlist: [GameMatchRule] = []`, `denylist: [GameMatchRule] = []`, `static let `default` = AppConfig()`)
  - `RecoverySnapshot: Codable, Sendable, Equatable` (`schemaVersion = 1`, `disabledHotKeyIDs: [Int]`, `savedTISRomanSwitchState: Int?`, `savedInputSourceID: String?`, `updatedAt: Date`)
  - `RecoverySnapshotStore: Sendable` (`static var defaultURL: URL`, `init(fileURL: URL)`, `func saveAtomically(_ snapshot: RecoverySnapshot) throws`, `func load() -> RecoverySnapshot?`, `func deleteIfExists() throws`)
  - `ConfigStore: Sendable` (`static var defaultURL: URL`, `init(fileURL: URL)`, `func load() -> AppConfig`, `func save(_ config: AppConfig) throws`)
  - `DiagnosticEntry: Identifiable, Sendable, Equatable` (`id: UUID`, `timestamp: Date`, `category: String`, `message: String`)
  - `DiagnosticLogBuffer: Sendable` (`init(capacity: Int = 200)`, `mutating func append(category: String, message: String)`, `func entries() -> [DiagnosticEntry]`, `mutating func clear()`)

- [ ] **Step 1: Create `.gitignore` and `Package.swift`**
  - `.gitignore` excludes `.build/`, `build/`, `.swiftpm/`, `DerivedData/`, `.DS_Store`.
  - `Package.swift` uses `swift-tools-version: 6.0`, `platforms: [.macOS(.v14)]`, products: library `GameKeyGuardCore`, executables `GameKeyGuard` and `gamekeyguard-watchdog`; targets: `GameKeyGuardCore`, `GameKeyGuard` (path `Sources/GameKeyGuardApp`, depends on `GameKeyGuardCore`), `gamekeyguard-watchdog` (path `Sources/GameKeyGuardWatchdog`, depends on `GameKeyGuardCore`), `GameKeyGuardCoreTests` (depends on `GameKeyGuardCore`).
  - Leave minimal placeholder `main.swift` stubs in `Sources/GameKeyGuardApp/App/GameKeyGuardApp.swift` and `Sources/GameKeyGuardWatchdog/main.swift` (just `print("placeholder")` — replaced in Tasks 7 and 9) so `swift build` compiles all 3 targets.

- [ ] **Step 2: Write the failing test in `Tests/GameKeyGuardCoreTests/ConfigAndSnapshotTests.swift`**
  ```swift
  final class ConfigAndSnapshotTests: XCTestCase {
      func testAppConfigDefaultsMatchSpec() {
          let config = AppConfig.default
          XCTAssertEqual(config.schemaVersion, 1)
          XCTAssertTrue(config.masterEnabled)
          XCTAssertFalse(config.launchAtLogin)
          XCTAssertTrue(config.showHUD)
          XCTAssertTrue(config.autoSwitchInputSource)
          XCTAssertEqual(config.safeToggleKey, .modifierTap(keyCode: 54, maxDurationMs: 400))
          XCTAssertTrue(config.presets.fixCtrlLeftClick)
          XCTAssertTrue(config.presets.protectInputSourceSwitch)
          XCTAssertTrue(config.presets.protectMissionControlAndSpaces)
          XCTAssertTrue(config.presets.protectSpotlight)
          XCTAssertTrue(config.presets.blockCmdQ)
          XCTAssertTrue(config.presets.blockCmdH)
          XCTAssertTrue(config.presets.blockCmdW)
          XCTAssertTrue(config.presets.blockCmdM)
          XCTAssertFalse(config.presets.blockCmdTab)
      }

      func testConfigStoreRoundTripAndCorruptFallback() throws {
          // save custom config -> load equals saved; overwrite with "{bad" -> load returns .default
      }

      func testRecoverySnapshotStoreAtomicLifecycle() throws {
          // missing -> nil; saveAtomically([60,61], savedTISRomanSwitchState: 1, savedInputSourceID: "com.apple.inputmethod.SCIM.ITABC") -> load matches; deleteIfExists -> nil; second deleteIfExists does not throw
      }

      func testModifierFlagsCGEventConversion() {
          // UInt64(0x100000 | 0x40000) <-> [.command, .control]
      }

      func testDiagnosticLogBufferCapsAt200Entries() {
          var buffer = DiagnosticLogBuffer(capacity: 200)
          for i in 0..<250 { buffer.append(category: "test", message: "m\(i)") }
          let entries = buffer.entries()
          XCTAssertEqual(entries.count, 200)
          XCTAssertEqual(entries.first?.message, "m50")
          XCTAssertEqual(entries.last?.message, "m249")
          buffer.clear()
          XCTAssertTrue(buffer.entries().isEmpty)
      }
  }
  ```

- [ ] **Step 3: Run test to verify it fails**
  - Run: `swift test --filter ConfigAndSnapshotTests`
  - Expected: FAIL with undefined types (`AppConfig`, `ConfigStore`, `RecoverySnapshotStore`, `DiagnosticLogBuffer`).

- [ ] **Step 4: Implement models, stores, and ring buffer**
  - Create `AppConfig.swift`, `RecoverySnapshot.swift`, `ConfigStore.swift`, and `DiagnosticLogBuffer.swift` matching the Interfaces block exactly.
  - Default paths resolve under `FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]/GameKeyGuard/{config.json,recovery-snapshot.json}`.
  - Atomic writes create parent directories first and use `Data.write(to:options:.atomic)`.

- [ ] **Step 5: Run tests and build**
  - Run: `swift test --filter ConfigAndSnapshotTests && swift build`
  - Expected: PASS, all 3 targets build cleanly.

- [ ] **Step 6: Commit**
  ```bash
  git add .gitignore Package.swift Sources/ Tests/GameKeyGuardCoreTests/ConfigAndSnapshotTests.swift
  git commit -m "feat: add SwiftPM scaffold, core models, config/snapshot stores, and diagnostic buffer"
  ```

---

### Task 2: Safe Toggle Key Detector & Shortcut Conflict Checker

**Files:**
- Create: `Sources/GameKeyGuardCore/Engine/SafeToggleDetector.swift`
- Create: `Sources/GameKeyGuardCore/Engine/ShortcutConflictChecker.swift`
- Create: `Tests/GameKeyGuardCoreTests/SafeToggleDetectorTests.swift`

**Interfaces:**
- Consumes: `ModifierFlags`, `SafeToggleKey`, `CustomShortcutRule` (Task 1).
- Produces:
  - `InputEventKind: Sendable, Equatable`: `.keyDown(keyCode: UInt16, modifiers: ModifierFlags, isRepeat: Bool)`, `.keyUp(keyCode: UInt16, modifiers: ModifierFlags)`, `.flagsChanged(keyCode: UInt16, rawFlags: UInt64, modifiers: ModifierFlags)`, `.mouseButtonDown`, `.mouseButtonUp`, `.mouseDragged`
  - `SafeToggleDetector: Sendable`: `init()`, `mutating func process(_ event: InputEventKind, nowMs: Int64, toggleKey: SafeToggleKey) -> Bool`, `mutating func reset()`
  - `ShortcutConflictChecker`:
    - `static func conflictsWithToggleKey(keyCode: UInt16, modifiers: ModifierFlags, toggleKey: SafeToggleKey) -> Bool`
    - `static func findConflictingRules(for toggleKey: SafeToggleKey, in rules: [CustomShortcutRule]) -> [UUID]`
    - `static func findDuplicateRule(keyCode: UInt16, modifiers: ModifierFlags, in rules: [CustomShortcutRule], excludingID: UUID?) -> UUID?`
  - Key-code mapping helpers in `SafeToggleDetector.swift`: `static func modifierMask(forModifierKeyCode keyCode: UInt16) -> ModifierFlags?` covering `54`/`55` (Cmd R/L), `61`/`58` (Opt R/L), `60`/`56` (Shift R/L), `62`/`59` (Ctrl R/L).

- [ ] **Step 1: Write failing tests in `Tests/GameKeyGuardCoreTests/SafeToggleDetectorTests.swift`**
  - `testRightCommandQuickTapTriggersToggle`: `flagsChanged(54, down)` at `t=0`, `flagsChanged(54, up)` at `t=180` -> `true` on release.
  - `testRightCommandTapBoundaryAt400ms`: `t=400` triggers `true`; `t=401` returns `false`.
  - `testRightCommandWithInterleavedKeyDownDoesNotToggle`: `flagsChanged(54, down)`, `keyDown(keyCode: 8, modifiers: [.command], isRepeat: false)` (`Cmd+C`), `flagsChanged(54, up)` -> `false`.
  - `testRightCommandWithInterleavedMouseClickDoesNotToggle`: `flagsChanged(54, down)`, `.mouseButtonDown`, `flagsChanged(54, up)` -> `false`.
  - `testLeftCommandDoesNotTriggerRightCommandToggle`: `flagsChanged(55, down/up)` -> `false`.
  - `testKeyComboToggleMatchesAndIgnoresRepeat`: `toggleKey = .keyCombo(keyCode: 100, modifiers: [])` (`F8`) -> `keyDown(isRepeat: false)` returns `true`, `keyDown(isRepeat: true)` returns `false`.
  - `testConflictCheckerDetectsComboConflictAndDuplicate`: verifies `conflictsWithToggleKey`, `findConflictingRules`, `findDuplicateRule` (respecting `excludingID`).

- [ ] **Step 2: Run test to verify it fails**
  - Run: `swift test --filter SafeToggleDetectorTests`
  - Expected: FAIL with undefined types.

- [ ] **Step 3: Implement `SafeToggleDetector.swift` and `ShortcutConflictChecker.swift`**
  - For `.modifierTap(keyCode, maxDurationMs)`: detect press vs release using the modifier flag bit mapped from `keyCode` (`rawFlags` / `modifiers`); cancel pending tap on any `.keyDown`, any other modifier press, or `.mouseButtonDown`; trigger on release iff still pending and `nowMs - downMs <= Int64(maxDurationMs)`.
  - Device-specific modifier press detection uses `flagsChanged` bit state (not `NSEvent`) so the engine remains 100% pure and testable.

- [ ] **Step 4: Run test to verify it passes**
  - Run: `swift test --filter SafeToggleDetectorTests`
  - Expected: PASS.

- [ ] **Step 5: Commit**
  ```bash
  git add Sources/GameKeyGuardCore/Engine/SafeToggleDetector.swift Sources/GameKeyGuardCore/Engine/ShortcutConflictChecker.swift Tests/GameKeyGuardCoreTests/SafeToggleDetectorTests.swift
  git commit -m "feat: add safe toggle key detector and shortcut conflict checker"
  ```

---

### Task 3: Pure Event Decision Engine (`CGEventTap` Logic)

**Files:**
- Create: `Sources/GameKeyGuardCore/Engine/EventDecisionEngine.swift`
- Create: `Tests/GameKeyGuardCoreTests/EventDecisionEngineTests.swift`

**Interfaces:**
- Consumes: `AppState`, `ModifierFlags`, `PresetRules`, `CustomShortcutRule`, `SafeToggleKey` (Task 1); `InputEventKind`, `SafeToggleDetector` (Task 2).
- Produces:
  - `EventDecisionSnapshot: Sendable, Equatable` (`appState: AppState`, `presets: PresetRules`, `customRules: [CustomShortcutRule]`, `safeToggleKey: SafeToggleKey`, `isSymbolicHotKeysDegraded: Bool`)
  - `RawInputEvent: Sendable, Equatable` (`kind: InputEventKind`, `rawFlags: UInt64`, `timestampMs: Int64`)
  - `EventAction: Sendable, Equatable` (`.passThrough`, `.modifyFlags(UInt64)`, `.swallow`, `.triggerToggleMode(passThroughEvent: Bool)`)
  - `EventDecisionEngine: Sendable`: `init()`, `mutating func decide(_ event: RawInputEvent, snapshot: EventDecisionSnapshot) -> (action: EventAction, matchedRuleName: String?)`, `mutating func resetTransientState()`
  - Exact constants exposed as `enum KeyConstants`: `maskControl: UInt64 = 0x40000`, `deviceLeftControl: UInt64 = 0x0001`, `deviceRightControl: UInt64 = 0x2000`, `kVK_CapsLock: UInt16 = 57`, `kVK_Space: UInt16 = 49`, `kVK_Tab: UInt16 = 48`, `kVK_Q: UInt16 = 12`, `kVK_H: UInt16 = 4`, `kVK_W: UInt16 = 13`, `kVK_M: UInt16 = 46`, `kVK_RightCommand: UInt16 = 54`.

- [ ] **Step 1: Write failing tests in `Tests/GameKeyGuardCoreTests/EventDecisionEngineTests.swift`**
  - `testIdleAndPausedAlwaysPassThrough`
  - `testCtrlLeftClickStripsBothGenericAndDeviceControlBitsKeepingShiftAndCmd`: tests `.mouseButtonDown`, `.mouseButtonUp`, `.mouseDragged` with `rawFlags = 0x40000 | 0x0001 | 0x2000 | 0x20000` (Shift) -> `.modifyFlags(0x20000)`.
  - `testWindowProtectionSwallowsKeyDownRepeatAndPairedKeyUp`: tests `Cmd+Q/H/W/M` swallow `keyDown`, `keyDown(isRepeat: true)`, and matching `keyUp`, then subsequent `keyUp` passes through.
  - `testCmdTabDefaultOffPassesThroughAndSwallowsWhenEnabled`
  - `testCapsLockIsNeverSwallowedInGamingActive`: tests `.flagsChanged(keyCode: 57, ...)` returns `.passThrough`.
  - `testDegradedModeStripsControlFromCtrlSpace`: with `isSymbolicHotKeysDegraded: true` and `protectInputSourceSwitch: true`, `Ctrl+Space` returns `.modifyFlags` with all Control bits stripped while leaving Space intact.
  - `testCustomPassThroughKeyStripsRuleModifiers`: custom rule `Option+Space` with `.passThroughKey` returns `.modifyFlags` clearing Option bits (`0x80000` and device Option bits `0x0020`/`0x0040`), keeping Space.
  - `testCustomSwallowRuleSwallowsPairedEvents`
  - `testTypingInGamePassesThroughKeysAndClicksButStillDetectsToggle`
  - `testOrphanKeyUpAndModeExitResetNeverSwallowUnmatchedKeyUp` *(Review Focus #3)*: unmatched `keyUp` for `kVK_Q` returns `.passThrough`; holding `Cmd+Q` -> `resetTransientState()` -> `keyUp(kVK_Q)` returns `.passThrough`.

- [ ] **Step 2: Run test to verify it fails**
  - Run: `swift test --filter EventDecisionEngineTests`
  - Expected: FAIL with undefined types.

- [ ] **Step 3: Implement `EventDecisionEngine.swift`**
  - Check `SafeToggleDetector` first in `gamingActive` and `typingInGame` (for `.keyCombo`, return `.triggerToggleMode(passThroughEvent: false)` so toggle combo itself doesn't leak to the game; for `.modifierTap`, return `.triggerToggleMode(passThroughEvent: true)` so the modifier release is never stuck).
  - In `idle` / `paused`, return `.passThrough` immediately and clear `swallowedKeyCodes` / reset toggle detector if non-empty.
  - In `typingInGame`, pass through all non-toggle events.
  - Clear modifier masks including device-dependent bits for `.command` (`0x100000 | 0x0008 | 0x0010`), `.control` (`0x40000 | 0x0001 | 0x2000`), `.option` (`0x80000 | 0x0020 | 0x0040`), `.shift` (`0x20000 | 0x0002 | 0x0004`).

- [ ] **Step 4: Run test to verify it passes**
  - Run: `swift test --filter EventDecisionEngineTests`
  - Expected: PASS.

- [ ] **Step 5: Commit**
  ```bash
  git add Sources/GameKeyGuardCore/Engine/EventDecisionEngine.swift Tests/GameKeyGuardCoreTests/EventDecisionEngineTests.swift
  git commit -m "feat: add pure CGEventTap decision engine"
  ```

---

### Task 4: Game Process Classifier & Smart Rule Builder

**Files:**
- Create: `Sources/GameKeyGuardCore/Engine/GameProcessClassifier.swift`
- Create: `Tests/GameKeyGuardCoreTests/GameProcessClassifierTests.swift`

**Interfaces:**
- Consumes: `AppConfig`, `HeuristicSettings`, `GameMatchRule`, `GameMatcher` (Task 1).
- Produces:
  - `ProcessDescriptor: Sendable, Equatable` (`pid: Int32`, `bundleIdentifier: String?`, `localizedName: String`, `executablePath: String?`, `bundlePath: String?`, `categoryType: String?`, `arguments: [String]`, `windowTitle: String?`)
  - `MatchReason: Sendable, Equatable` (`.denylisted(String)`, `.allowlisted(String)`, `.gameCategory`, `.knownGamePath`, `.minecraftJava`, `.knownBundleID`, `.excludedLauncher`, `.notMatched`)
  - `ClassificationResult: Sendable, Equatable` (`isGame: Bool`, `reason: MatchReason`)
  - `GameProcessClassifier`:
    - `static func classify(_ process: ProcessDescriptor, config: AppConfig, homeDirectory: String = NSHomeDirectory()) -> ClassificationResult`
    - `static func buildSuggestedRule(for process: ProcessDescriptor) -> GameMatchRule`
    - `static func isGenericHostProcess(_ process: ProcessDescriptor) -> Bool` (`java`, `wine`, `wine64`, `wine64-preloader`, `python`, `python3`, `mono`, `electron`)

- [ ] **Step 1: Write failing tests in `Tests/GameKeyGuardCoreTests/GameProcessClassifierTests.swift`**
  - `testDenylistOverridesAllowlistAndHeuristics`
  - `testAllowlistOverridesExcludedLauncherAndNotMatched`
  - `testMatchesAppStoreGameCategoryAndSubcategories` (`public.app-category.games`, `public.app-category.action-games`)
  - `testMatchesKnownGameLibraryPathsAndExcludesLaunchers` (Steam `steamapps/common/...` -> `true`; `Steam.app`, `Epic Games Launcher.app`, `Prism Launcher.app`, `HMCL`, `PCL` -> `false` `.excludedLauncher`; Epic & CrossOver paths -> `true`)
  - `testMinecraftJavaMatchedByArgsAndWindowTitleFallback` (`net.minecraft`, `org.lwjgl`, `net.fabricmc`, `cpw.mods.bootstraplauncher`; empty args + `windowTitle: "Minecraft 1.21.4"` -> `true` `.minecraftJava`; Gradle/IntelliJ `java` -> `false`)
  - `testKnownBundleIDTableMatchesWhenCategoryMissing`
  - `testHeuristicTogglesDisableCorrespondingRules`
  - `testBuildSuggestedRuleUsesBundleIDForAppAndTokensForGenericHost` (`java` generates `.executableAndTokens` with executable path + matched keyword/windowTitle token, never bare executablePath alone).

- [ ] **Step 2: Run test to verify it fails**
  - Run: `swift test --filter GameProcessClassifierTests`
  - Expected: FAIL with undefined types.

- [ ] **Step 3: Implement `GameProcessClassifier.swift`**
  - Strictly evaluate `Denylist > Allowlist > ExcludedLaunchers > Heuristics` (Wait: allowlist explicitly overrides excluded launchers so a user *can* manually force a launcher if desired; denylist always wins).
  - Expand `~` in known path prefixes using `NSHomeDirectory()` (or accept optional `homeDirectory: String = NSHomeDirectory()` default parameter for deterministic tests).

- [ ] **Step 4: Run test to verify it passes**
  - Run: `swift test --filter GameProcessClassifierTests`
  - Expected: PASS.

- [ ] **Step 5: Commit**
  ```bash
  git add Sources/GameKeyGuardCore/Engine/GameProcessClassifier.swift Tests/GameKeyGuardCoreTests/GameProcessClassifierTests.swift
  git commit -m "feat: add game process classifier and smart rule builder"
  ```

---

### Task 5: Core 4-State Machine (`StateMachine`)

**Files:**
- Create: `Sources/GameKeyGuardCore/Engine/StateMachine.swift`
- Create: `Tests/GameKeyGuardCoreTests/StateMachineTests.swift`

**Interfaces:**
- Consumes: `AppState`, `AppConfig`, `PresetRules`, `CustomShortcutRule`, `RecoverySnapshot` (Task 1); `ProcessDescriptor`, `GameProcessClassifier` (Task 4).
- Produces:
  - `EventTapMode: Sendable, Equatable` (`.disabled`, `.gamingFull`, `.typingToggleOnly`)
  - `HUDMessage: Sendable, Equatable` (`title: String`, `subtitle: String`, `isTypingMode: Bool`)
  - `StateContext: Sendable, Equatable` (`config: AppConfig`, `isAccessibilityTrusted: Bool`, `currentInputSourceID: String?`, `currentInputSourceIsASCIICapable: Bool`, `englishInputSourceID: String?`, `englishDisplayName: String?`, `typingInputSourceID: String?`, `typingDisplayName: String?`, `nowMs: Int64`)
  - `StateEvent: Sendable, Equatable`:
    - `.foregroundAppChanged(ProcessDescriptor, isSelf: Bool, isSelfSettingsWindow: Bool)`
    - `.safeTogglePressed`
    - `.inputSourceChangedExternally(String, isASCIICapable: Bool)`
    - `.systemWillSleepOrLock`
    - `.systemDidWake(currentForeground: ProcessDescriptor?)`
    - `.masterSwitchChanged(Bool)`
    - `.accessibilityTrustChanged(Bool)`
    - `.configUpdated(AppConfig)`
    - `.manualRestoreTracked`
    - `.appWillTerminate`
  - `StateSideEffect: Sendable, Equatable`:
    - `.suspendSystemProtections(presets: PresetRules, customRules: [CustomShortcutRule], savedInputSourceID: String?)`
    - `.restoreTrackedSystemProtections(restoreInputSourceID: String?)`
    - `.switchInputSource(String)`
    - `.setDriftGuardEnabled(Bool)`
    - `.setEventTapMode(EventTapMode)`
    - `.showHUD(HUDMessage)`
    - `.logDiagnostic(category: String, message: String)`
  - `StateMachine: Sendable`:
    - `private(set) var state: AppState`
    - `private(set) var activeGame: ProcessDescriptor?`
    - `private(set) var preGameInputSourceID: String?`
    - `private(set) var sessionTypingInputSourceID: String?`
    - `init(initialState: AppState = .idle)`
    - `mutating func handle(_ event: StateEvent, context: StateContext) -> [StateSideEffect]`

  *(Note on snapshot write/delete ordering: `suspendSystemProtections` and `restoreTrackedSystemProtections` are handled atomically by `AppController` in Task 9 so the controller queries the live originally-enabled Symbolic HotKey IDs and `TISRomanSwitchState` and writes `recovery-snapshot.json` BEFORE mutating any OS setting, and deletes it AFTER restoring.)*

- [ ] **Step 1: Write failing tests in `Tests/GameKeyGuardCoreTests/StateMachineTests.swift`**
  - `testIdleToGamingActiveSuspendsSwitchesAndShowsHUD`
  - `testGamingActiveToIdleRestoresSystemAndPreGameInputSource`
  - `testLeavingTypingInGameAndReturningToGameAlwaysEntersGamingActive`
  - `testMenuBarSelfActivationPreservesActiveGameWhileSettingsWindowEntersIdle` *(Review Focus #1)*
  - `testStartingGameOnEnglishABCUsesPreferredTypingInputSourceAndRestoresABCOnExit` *(Review Focus #2)*
  - `testToggleBackToGamingRemembersSessionTypingInputSource`
  - `testGameToGameSwitchPreservesOriginalPreGameInputSourceAndReentersGamingActive` *(Review Focus #5)*
  - `testDriftGuardRespectsAutoSwitchAndProtectTogglesAndThrottles300ms` *(Review Focus #4)*
  - `testSleepLockRestoresImmediatelyAndWakeReevaluatesForeground`
  - `testMasterOffAndUntrustedAccessibilityPauseAndRestore`
  - `testManualRestoreTrackedRestoresAndExitsToIdle`
  - `testAppWillTerminateRestoresSynchronously`

- [ ] **Step 2: Run test to verify it fails**
  - Run: `swift test --filter StateMachineTests`
  - Expected: FAIL with undefined types.

- [ ] **Step 3: Implement `StateMachine.swift`**
  - Implement every transition from Spec Section 5.1.
  - Enforce drift-guard cooldown `300ms` via `lastDriftCorrectionMs: Int64?`.
  - When `autoSwitchInputSource == false`, do not emit `.switchInputSource` or `.setDriftGuardEnabled(true)` (still suspend Symbolic HotKeys `60/61` if `protectInputSourceSwitch == true`).
  - When `config.showHUD == false`, suppress `.showHUD`.

- [ ] **Step 4: Run test to verify it passes**
  - Run: `swift test --filter StateMachineTests`
  - Expected: PASS.

- [ ] **Step 5: Commit**
  ```bash
  git add Sources/GameKeyGuardCore/Engine/StateMachine.swift Tests/GameKeyGuardCoreTests/StateMachineTests.swift
  git commit -m "feat: add core 4-state machine with full transition coverage"
  ```

---

### Task 6: macOS System Controllers (`SymbolicHotKeyController`, `TISRomanSwitchController`, `InputSourceController`, `RecoveryExecutor`)

**Files:**
- Create: `Sources/GameKeyGuardCore/System/SystemProtocols.swift`
- Create: `Sources/GameKeyGuardCore/System/SymbolicHotKeyController.swift`
- Create: `Sources/GameKeyGuardCore/System/TISRomanSwitchController.swift`
- Create: `Sources/GameKeyGuardCore/System/InputSourceController.swift`
- Create: `Sources/GameKeyGuardCore/System/RecoveryExecutor.swift`
- Create: `Tests/GameKeyGuardCoreTests/RecoveryAndSymbolicHotKeyTests.swift`

**Interfaces:**
- Consumes: `PresetRules`, `CustomShortcutRule`, `ModifierFlags`, `RecoverySnapshot`, `RecoverySnapshotStore` (Task 1).
- Produces:
  - `InputSourceInfo: Sendable, Equatable` (`id: String`, `localizedName: String`, `isASCIICapable: Bool`, `isSelectCapable: Bool`)
  - `protocol SymbolicHotKeyBackend: AnyObject`: `var isAvailable: Bool { get }`, `func isEnabled(_ id: Int) -> Bool`, `func setEnabled(_ id: Int, _ enabled: Bool) -> Bool`, `func getValue(_ id: Int) -> (keyCode: UInt16, modifiers: UInt32)?`
  - `protocol TISRomanSwitchBackend: AnyObject`: `func readState() -> Int`, `func writeState(_ value: Int) -> Bool`
  - `protocol InputSourceBackend: AnyObject`: `func availableKeyboardInputSources() -> [InputSourceInfo]`, `func currentInputSourceID() -> String?`, `func selectInputSource(id: String) -> Bool`
  - Live backends: `CoreGraphicsSymbolicHotKeyBackend` (`dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY)` + `dlsym`), `CFPreferencesTISRomanSwitchBackend`, `CarbonInputSourceBackend`.
  - `SymbolicHotKeyController`:
    - `static let inputSourceIDs = [60, 61]`
    - `static let missionControlAndSpaceIDs = [32, 33, 34, 36, 79, 81, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127]`
    - `static let spotlightIDs = [64, 65]`
    - `static let allCommonPresetIDs: [Int]` (union, sorted, deduplicated)
    - `var isDegraded: Bool { get }`
    - `private(set) var currentlyDisabledIDs: [Int]`
    - `init(backend: SymbolicHotKeyBackend = CoreGraphicsSymbolicHotKeyBackend())`
    - `func computeTargetIDs(presets: PresetRules, customRules: [CustomShortcutRule]) -> [Int]`
    - `func filterCurrentlyEnabled(ids: [Int]) -> [Int]`
    - `func suspend(ids: [Int]) -> [Int]` (disables only originally-enabled IDs; merges without dropping previously tracked IDs on repeat calls)
    - `func restore(ids: [Int])`
    - `func forceEnableCommonHotKeys()`
  - `TISRomanSwitchController`: `init(backend: TISRomanSwitchBackend = CFPreferencesTISRomanSwitchBackend())`, `func readState() -> Int`, `func suspendIfEnabled() -> Int?`, `func restoreIfNeeded(savedState: Int?)`
  - `InputSourceController`: `init(backend: InputSourceBackend = CarbonInputSourceBackend())`, `private(set) var isSelfSwitching: Bool`, `func availableKeyboardInputSources() -> [InputSourceInfo]`, `func currentInputSourceID() -> String?`, `func isASCIICapable(id: String) -> Bool`, `func displayName(for id: String) -> String`, `func resolveEnglishInputSourceID(preferred: String?) -> String?`, `func resolveTypingInputSourceID(preGameID: String?, sessionID: String?, preferred: String?) -> String?`, `func selectInputSource(id: String, retryCJKV: Bool, afterDelay: ((@escaping @Sendable () -> Void) -> Void)?) -> Bool`, `func consumeSelfSwitchSuppression() -> Bool`
  - `RecoveryReport: Sendable, Equatable` (`restoredHotKeyIDs: [Int]`, `restoredTISRomanSwitchState: Int?`, `restoredInputSourceID: String?`)
  - `RecoveryExecutor`: `init(hotKeyController: SymbolicHotKeyController, romanSwitchController: TISRomanSwitchController, inputSourceController: InputSourceController)`, `func recoverIfSnapshotExists(store: RecoverySnapshotStore) -> RecoveryReport?`

- [ ] **Step 1: Write failing tests in `Tests/GameKeyGuardCoreTests/RecoveryAndSymbolicHotKeyTests.swift`**
  - Using mock backends (never mutating host macOS settings):
    - `testSymbolicHotKeySuspendOnlyDisablesOriginallyEnabledIDsAndRestoresOnlyTracked`
    - `testSymbolicHotKeyRepeatedSuspendPreservesPriorTrackedIDs` *(Review Focus #5)*
    - `testSymbolicHotKeyDegradedModeWhenBackendUnavailable`
    - `testCustomPassThroughKeyMatchesDynamicSymbolicHotKeyValue`
    - `testForceEnableCommonHotKeysEnablesAllPresetIDs`
    - `testTISRomanSwitchOnlyMutatesWhenOriginallyOne`
    - `testInputSourceResolutionPrioritizesPreferredThenABCThenFirstASCII`
    - `testInputSourceTypingResolutionUsesPreGameNonASCIIThenSessionThenPreferred`
    - `testCJKVSelectRetriesOnceWhenFirstCallDidNotStick`
    - `testSelfSwitchSuppressionConsumesNotificationOnce` *(Review Focus #4)*
    - `testRecoveryExecutorRestoresAllFieldsAndDeletesSnapshot`

- [ ] **Step 2: Run test to verify it fails**
  - Run: `swift test --filter RecoveryAndSymbolicHotKeyTests`
  - Expected: FAIL with undefined types.

- [ ] **Step 3: Implement `SystemProtocols.swift`, `SymbolicHotKeyController.swift`, `TISRomanSwitchController.swift`, `InputSourceController.swift`, and `RecoveryExecutor.swift`**
  - `CoreGraphicsSymbolicHotKeyBackend` resolves `CGSSetSymbolicHotKeyEnabled`, `CGSIsSymbolicHotKeyEnabled`, `CGSGetSymbolicHotKeyValue` via `dlopen`/`dlsym`; marks `isAvailable = false` cleanly if any symbol is missing.
  - `CFPreferencesTISRomanSwitchBackend` writes `kCFPreferencesGlobalDomain` key `"TISRomanSwitchState"` and calls `CFPreferencesSynchronize` + posts `"AppleSelectedInputSourcesChangedNotification"` (never kills/restarts `TextInputMenuAgent`).
  - `CarbonInputSourceBackend` queries `TISCreateInputSourceList(nil, false)` filtered to `kTISCategoryKeyboardInputSource` and `isSelectCapable == true`.

- [ ] **Step 4: Run test to verify it passes**
  - Run: `swift test --filter RecoveryAndSymbolicHotKeyTests`
  - Expected: PASS.

- [ ] **Step 5: Commit**
  ```bash
  git add Sources/GameKeyGuardCore/System/ Tests/GameKeyGuardCoreTests/RecoveryAndSymbolicHotKeyTests.swift
  git commit -m "feat: add CGS symbolic hotkey, TIS roman switch, input source, and recovery controllers"
  ```

---

### Task 7: Companion Watchdog (`gamekeyguard-watchdog`) & `WatchdogLauncher`

**Files:**
- Modify: `Sources/GameKeyGuardWatchdog/main.swift`
- Create: `Sources/GameKeyGuardApp/System/WatchdogLauncher.swift`
- Create: `Tests/GameKeyGuardCoreTests/WatchdogIntegrationTests.swift`

**Interfaces:**
- Consumes: `RecoverySnapshotStore`, `RecoveryExecutor`, `SymbolicHotKeyController`, `TISRomanSwitchController`, `InputSourceController` (Tasks 1 & 6).
- Produces:
  - `gamekeyguard-watchdog` executable CLI:
    - Required: `--snapshot <path>`
    - Optional (test safety): `--dry-run-marker <path>` (writes the loaded `RecoverySnapshot` JSON to `<path>` and deletes the snapshot file WITHOUT mutating live host shortcuts/IME).
    - Behavior: blocks on `read(STDIN_FILENO, &buf, buf.count)` in a loop until EOF (`<= 0`, retrying on `EINTR`) — zero polling, zero CPU while parent lives. On EOF, if snapshot file exists, executes recovery (or dry-run marker write), deletes snapshot, and exits `0`.
  - `WatchdogLauncher`:
    - `init(snapshotURL: URL)`
    - `var isRunning: Bool { get }`
    - `func start(executableURL: URL? = nil)` (defaults to sibling `gamekeyguard-watchdog` next to `Bundle.main.executableURL`; ignores gracefully in unbundled dev runs if missing and logs diagnostic)
    - `func shutdown()` (closes write-end pipe handle cleanly)

- [ ] **Step 1: Write failing integration tests in `Tests/GameKeyGuardCoreTests/WatchdogIntegrationTests.swift`**
  - Locate built `gamekeyguard-watchdog` beside the test executable in `.build/debug/gamekeyguard-watchdog` (build product dependency).
  - `testCleanExitWithDeletedSnapshotDoesNotWriteMarker`: spawn watchdog with `--snapshot <tmp> --dry-run-marker <marker>`, do not write snapshot, close stdin pipe -> exits `0` within 2s, `marker` does not exist.
  - `testParentSIGKILLTriggersImmediateSnapshotRecoveryAndDeletesSnapshot`: write snapshot JSON, spawn watchdog via a tiny `/bin/sh -c 'sleep 30'`-style holder pipe or directly hold `Pipe` -> verify watchdog stays alive while pipe is open (`isRunning == true` after `200ms`), then close/kill parent holding write-end with `SIGKILL` -> watchdog exits `0` within 2s, `marker` exists with exact snapshot IDs `[60, 61]` and `savedTISRomanSwitchState == 1`, and snapshot file has been deleted.

- [ ] **Step 2: Run test to verify it fails**
  - Run: `swift test --filter WatchdogIntegrationTests`
  - Expected: FAIL (watchdog placeholder exits immediately without waiting on stdin or handling `--snapshot`).

- [ ] **Step 3: Implement `Sources/GameKeyGuardWatchdog/main.swift` and `Sources/GameKeyGuardApp/System/WatchdogLauncher.swift`**
  - Keep `main.swift` minimal, single-threaded, zero AppKit/UI initialization.
  - Ensure `WatchdogLauncher` retains `pipe.fileHandleForWriting` and closes `pipe.fileHandleForReading` in parent immediately after `process.run()` so EOF fires immediately when the parent exits or receives `SIGKILL`.

- [ ] **Step 4: Run tests**
  - Run: `swift build --product gamekeyguard-watchdog && swift test --filter WatchdogIntegrationTests`
  - Expected: PASS.

- [ ] **Step 5: Commit**
  ```bash
  git add Sources/GameKeyGuardWatchdog/main.swift Sources/GameKeyGuardApp/System/WatchdogLauncher.swift Tests/GameKeyGuardCoreTests/WatchdogIntegrationTests.swift
  git commit -m "feat: add pipe-monitored companion watchdog for crash and SIGKILL recovery"
  ```

---

### Task 8: macOS Runtime Bridges (`ProcessInspector`, `AccessibilityPermission`, `WorkspaceObserver`, `CGEventTapManager`)

**Files:**
- Create: `Sources/GameKeyGuardCore/System/ProcessInspector.swift`
- Create: `Sources/GameKeyGuardApp/System/AccessibilityPermission.swift`
- Create: `Sources/GameKeyGuardApp/System/WorkspaceObserver.swift`
- Create: `Sources/GameKeyGuardApp/System/CGEventTapManager.swift`
- Create: `Tests/GameKeyGuardCoreTests/ProcessInspectorTests.swift`

**Interfaces:**
- Consumes: `ProcessDescriptor` (Task 4); `EventDecisionEngine`, `EventDecisionSnapshot`, `RawInputEvent`, `EventAction`, `InputEventKind` (Task 3); `EventTapMode` (Task 5).
- Produces:
  - `ProcessInspector`:
    - `static func readArguments(pid: Int32) -> [String]` (Darwin `sysctl` `[CTL_KERN, KERN_PROCARGS2, pid]`)
    - `static func readWindowTitle(pid: Int32, timeoutSeconds: Float = 0.15) -> String?` (`AXUIElementCreateApplication`, `AXUIElementSetMessagingTimeout`, `kAXFocusedWindowAttribute` / `kAXWindowsAttribute` -> `kAXTitleAttribute`; zero `CGWindowListCopyWindowInfo`)
    - `static func inspect(pid: Int32, bundleIdentifier: String?, localizedName: String, executablePath: String?, bundlePath: String?, categoryType: String?, includeWindowTitle: Bool) -> ProcessDescriptor`
  - `ExternalAppTracker: Sendable`:
    - `private(set) var lastExternalApp: ProcessDescriptor?`
    - `init(ownPID: Int32, ownBundleID: String?)`
    - `mutating func recordActivation(_ descriptor: ProcessDescriptor) -> (isSelf: Bool, effectiveExternal: ProcessDescriptor?)` *(ignores self PID/bundleID so clicking menu bar popover preserves the game)*
  - `AccessibilityPermission`:
    - `static func isTrusted(prompt: Bool = false) -> Bool`
    - `static func openSystemSettings()`
  - `WorkspaceObserver`:
    - `init(ownPID: Int32, ownBundleID: String?)`
    - Callbacks: `onForegroundChanged`, `onWillSleepOrLock`, `onDidWake`
    - `var lastExternalApp: ProcessDescriptor? { get }`
    - `func start()`, `func stop()`, `func notifySettingsWindowFocused(_ focused: Bool)`
  - `CGEventTapManager`:
    - `var onToggleMode: (@Sendable () -> Void)?`
    - `var onRuleTriggered: (@Sendable (String) -> Void)?`
    - `var onTapCreationFailed: (@Sendable () -> Void)?`
    - `func start() -> Bool`, `func stop()`
    - `func updateSnapshot(_ snapshot: EventDecisionSnapshot)`
    - `func setMode(_ mode: EventTapMode)`

- [ ] **Step 1: Write failing tests in `Tests/GameKeyGuardCoreTests/ProcessInspectorTests.swift`**
  - `testReadArgumentsReturnsCurrentProcessArgs`: `ProcessInspector.readArguments(pid: ProcessInfo.processInfo.processIdentifier)` returns non-empty array whose first entry is non-empty.
  - `testReadArgumentsForInvalidPIDReturnsEmpty`
  - `testExternalAppTrackerIgnoresSelfAndPreservesLastExternalGame` *(Review Focus #1)*: record Minecraft (`pid: 500`), then record self (`ownPID: 100`, `ownBundleID: "com.hotxiang.GameKeyGuard"`) -> returns `isSelf: true`, `lastExternalApp` remains Minecraft (`pid: 500`).

- [ ] **Step 2: Run test to verify it fails**
  - Run: `swift test --filter ProcessInspectorTests`
  - Expected: FAIL with undefined types.

- [ ] **Step 3: Implement `ProcessInspector.swift`, `AccessibilityPermission.swift`, `WorkspaceObserver.swift`, and `CGEventTapManager.swift`**
  - `CGEventTapManager` creates a dedicated `Thread` with `CFRunLoop`, attaches `CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, ...)` for `keyDown`, `keyUp`, `flagsChanged`, `leftMouseDown`, `leftMouseUp`, `leftMouseDragged`, `rightMouseDown`, `otherMouseDown`.
  - Protect `(EventDecisionSnapshot, EventDecisionEngine)` with `OSAllocatedUnfairLock` so the callback is `O(1)` with zero heap allocations for AppKit/TIS/disk IO.
  - On `tapDisabledByTimeout` / `tapDisabledByUserInput`, call `CGEvent.tapEnable(tap: tap, enable: true)` immediately if mode != `.disabled`.
  - Dispatch `onToggleMode` / `onRuleTriggered` asynchronously onto `DispatchQueue.main`.
  - Note: on `.modifyFlags(let newFlags)`, update `event.flags = CGEventFlags(rawValue: newFlags)` and return `Unmanaged.passUnretained(event)`. On `.swallow`, return `nil`.

- [ ] **Step 4: Run tests and build**
  - Run: `swift test --filter ProcessInspectorTests && swift build`
  - Expected: PASS, zero errors.

- [ ] **Step 5: Commit**
  ```bash
  git add Sources/GameKeyGuardCore/System/ProcessInspector.swift Sources/GameKeyGuardApp/System/ Tests/GameKeyGuardCoreTests/ProcessInspectorTests.swift
  git commit -m "feat: add ProcessInspector, AccessibilityPermission, WorkspaceObserver, and CGEventTapManager"
  ```

---

### Task 9: App Coordinator, Menu Bar Popover, Non-Activating HUD, Shortcut Recorder & 4-Tab Settings Window

**Files:**
- Modify: `Sources/GameKeyGuardApp/App/GameKeyGuardApp.swift`
- Create: `Sources/GameKeyGuardApp/App/AppController.swift`
- Create: `Sources/GameKeyGuardApp/UI/MenuBarPopoverView.swift`
- Create: `Sources/GameKeyGuardApp/UI/HUDPanelController.swift`
- Create: `Sources/GameKeyGuardApp/UI/ShortcutRecorderView.swift`
- Create: `Sources/GameKeyGuardApp/UI/SettingsView.swift`

**Interfaces:**
- Consumes: All modules from Tasks 1–8.
- Produces: Complete functional macOS menu bar app `GameKeyGuard` matching Spec Section 5.6 wireframes.

- [ ] **Step 1: Implement `AppController.swift` (`@MainActor`, `@Observable`)**
  - Startup sequence in exact order:
    1. Load `AppConfig` via `ConfigStore.defaultURL`.
    2. Run `RecoveryExecutor.recoverIfSnapshotExists(store: snapshotStore)` and log diagnostic entry if a previous crash snapshot was recovered.
    3. Start `WatchdogLauncher(snapshotURL: snapshotStore.fileURL)`.
    4. Install `SIGTERM` / `SIGINT` `DispatchSourceSignal` handlers and `NSApplication.willTerminateNotification` observer calling synchronous `restoreAllSynchronouslyAndStopWatchdog()`.
    5. Subscribe to `kTISNotifySelectedKeyboardInputSourceChanged` via `DistributedNotificationCenter` -> check `inputSourceController.consumeSelfSwitchSuppression()` before sending `.inputSourceChangedExternally` to `StateMachine`.
    6. Wire `WorkspaceObserver`, `CGEventTapManager`, and `HUDPanelController`; poll Accessibility trust status gently (and on app focus / Settings button click).
  - Atomic snapshot ordering inside `executeSideEffects(_:)`:
    - For `.suspendSystemProtections`: compute target IDs -> filter originally-enabled IDs -> check `romanSwitchController.readState() == 1` -> **write `recovery-snapshot.json` atomically FIRST** (merging with any active snapshot IDs so rapid transitions never lose IDs — **Review Focus #5**) -> suspend Symbolic HotKeys -> suspend `TISRomanSwitchState` if `1`.
    - For `.restoreTrackedSystemProtections`: restore Symbolic HotKeys -> restore `TISRomanSwitchState` -> restore `preGameInputSourceID` -> delete `recovery-snapshot.json`.
  - Expose UI actions and read-only properties: `lastExternalApp: ProcessDescriptor?`, `lastExternalClassification: ClassificationResult?`, `toggleMaster()`, `addLastExternalAppToAllowlist()`, `addLastExternalAppToDenylist()`, `removeRule(id:from:)`, `restoreTrackedNow()`, `forceReenableCommonShortcuts()`, `updateSafeToggleKey(_:)`, `addOrUpdateCustomRule(_:)`, `deleteCustomRule(id:)`, `updateLaunchAtLogin(_:)` (using `SMAppService.mainApp`), `refreshAccessibilityTrust(prompt:)`.

- [ ] **Step 2: Implement `HUDPanelController.swift`**
  - Non-activating transparent `NSPanel` (`.nonactivatingPanel`, `.borderless`, `isOpaque = false`, `backgroundColor = .clear`, `ignoresMouseEvents = true`, `hasShadow = false`, `level = .statusBar`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`).
  - Top-center position below menu bar on the active screen (`NSScreen.main`), fade in `0.15s`, hold `1.2s`, fade out `0.25s`, never calls `makeKeyAndOrderFront`.

- [ ] **Step 3: Implement `MenuBarPopoverView.swift`, `ShortcutRecorderView.swift`, and `SettingsView.swift`**
  - `MenuBarPopoverView`: matches spec Section 5.6 wireframe (state pill, master toggle, `lastExternalApp` name + match reason + one-click add/exclude, active protection summary lines, `偏好设置…` `⌘,`, `恢复本次暂停的系统快捷键`, `退出 GameKeyGuard` `⌘Q`).
  - `ShortcutRecorderView`: click-to-record button installing `NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged])`; supports recording single-modifier tap (for `SafeToggleKey`) or modifier+key combo (for `SafeToggleKey` and `CustomShortcutRule`); `Esc` cancels recording; surfaces conflict warnings via `ShortcutConflictChecker`.
  - `SettingsView`: 4 native tabs:
    - `通用`: master switch, launch-at-login (`SMAppService`), Accessibility status & guide button, `SafeToggleKey` recorder, independent `进入游戏自动切换英文输入法` toggle, English & preferred typing input source pickers, HUD toggle.
    - `快捷键防护`: all preset switches from Spec Section 5.3 + custom shortcut rules list with add/edit/delete/enable/mode (`彻底屏蔽` / `仅防系统触发、放行主键`) and conflict validation.
    - `游戏识别`: 4 heuristic switches, manual allowlist & denylist management, one-click add from `lastExternalApp` using `GameProcessClassifier.buildSuggestedRule`.
    - `状态与诊断`: current `AppState`, Symbolic HotKeys active/degraded banner, live disabled hotkey IDs & `TISRomanSwitchState` status, `恢复本次暂停的系统快捷键` button, confirmation-gated `强制重新开启常见系统快捷键…` disaster-recovery button, and last 200 redacted diagnostic log entries with copy/clear.

- [ ] **Step 4: Wire `GameKeyGuardApp.swift`**
  - `@main struct GameKeyGuardApp: App` using `MenuBarExtra` (`.window` style) with 3-state SF Symbol icon (`shield`, `shield.fill`, `keyboard`) + `Settings` scene notifying `AppController` when Settings window gains/loses focus (**Review Focus #1**).
  - Ensure `NSApp.setActivationPolicy(.accessory)` if launched outside `.app` bundle during dev runs.

- [ ] **Step 5: Build and run full test suite**
  - Run: `swift build && swift test`
  - Expected: PASS with zero compile errors and all unit/integration tests passing.

- [ ] **Step 6: Commit**
  ```bash
  git add Sources/GameKeyGuardApp/
  git commit -m "feat: add AppController, menu bar popover, HUD panel, shortcut recorder, and 4-tab settings UI"
  ```

---

### Task 10: `.app` Bundle Packaging Script, Signing, `README.md`, and End-to-End Verification

**Files:**
- Create: `scripts/bundle-app.sh` (chmod `+x`)
- Create: `README.md`

**Interfaces:**
- Consumes: SwiftPM release products `GameKeyGuard` and `gamekeyguard-watchdog`.
- Produces: runnable, verified, signed `build/GameKeyGuard.app` with `Contents/MacOS/GameKeyGuard` and `Contents/MacOS/gamekeyguard-watchdog`.

- [ ] **Step 1: Write `scripts/bundle-app.sh`**
  - `set -euo pipefail`.
  - Runs `swift build -c release --product GameKeyGuard && swift build -c release --product gamekeyguard-watchdog`.
  - Assembles `build/GameKeyGuard.app/Contents/{MacOS,Resources}/` copying both executables (`chmod +x`).
  - Writes `build/GameKeyGuard.app/Contents/Info.plist` with:
    - `CFBundleIdentifier = com.hotxiang.GameKeyGuard`
    - `CFBundleName = GameKeyGuard`
    - `CFBundleExecutable = GameKeyGuard`
    - `CFBundlePackageType = APPL`
    - `CFBundleShortVersionString = 0.1.0`
    - `CFBundleVersion = 1`
    - `LSMinimumSystemVersion = 14.0`
    - `LSUIElement = true`
    - `NSHighResolutionCapable = true`
  - Signing: uses `$CODESIGN_IDENTITY` if set, else auto-detects first valid `Apple Development` identity in keychain, else falls back to ad-hoc `-` with fixed identifier (`com.hotxiang.GameKeyGuard` / `com.hotxiang.GameKeyGuard.watchdog`) and prints a reminder that ad-hoc rebuilds may require re-checking Accessibility permission.
  - Signs `gamekeyguard-watchdog` first, then `GameKeyGuard.app`.

- [ ] **Step 2: Write `README.md`**
  - Brief Chinese README covering pain points solved, features, requirements (macOS 14+, Accessibility only — no Screen Recording), build & package instructions (`./scripts/bundle-app.sh`), first-launch permission setup, ad-hoc signing TCC note, and crash recovery (`gamekeyguard-watchdog` + emergency restore).

- [ ] **Step 3: Run full end-to-end verification**
  ```bash
  chmod +x scripts/bundle-app.sh && \
  swift test && \
  ./scripts/bundle-app.sh && \
  plutil -lint build/GameKeyGuard.app/Contents/Info.plist && \
  codesign --verify --deep --strict build/GameKeyGuard.app && \
  test -x build/GameKeyGuard.app/Contents/MacOS/GameKeyGuard && \
  test -x build/GameKeyGuard.app/Contents/MacOS/gamekeyguard-watchdog
  ```
  - Expected: every check exits `0`, `plutil` reports `OK`, all tests pass, and both executables exist inside `build/GameKeyGuard.app/Contents/MacOS/`.

- [ ] **Step 4: Commit and push**
  ```bash
  git add scripts/bundle-app.sh README.md
  git commit -m "chore: add app bundle packaging script and README"
  git push origin main
  ```
