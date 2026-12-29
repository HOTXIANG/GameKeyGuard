import Foundation
import XCTest
@testable import GameKeyGuardCore

final class ConfigAndSnapshotTests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GameKeyGuardTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    func testAppConfigDefaultsMatchSpec() {
        let config = AppConfig.default
        XCTAssertEqual(config.schemaVersion, 1)
        XCTAssertTrue(config.masterEnabled)
        XCTAssertFalse(config.launchAtLogin)
        XCTAssertTrue(config.showHUD)
        XCTAssertTrue(config.autoSwitchInputSource)
        XCTAssertNil(config.englishInputSourceID)
        XCTAssertNil(config.preferredTypingInputSourceID)
        XCTAssertEqual(config.safeToggleKey, .modifierTap(keyCode: 54, maxDurationMs: 400))
        XCTAssertEqual(config.safeToggleKey, .defaultRightCommand)
        XCTAssertTrue(config.presets.fixCtrlLeftClick)
        XCTAssertTrue(config.presets.protectInputSourceSwitch)
        XCTAssertTrue(config.presets.protectMissionControlAndSpaces)
        XCTAssertTrue(config.presets.protectSpotlight)
        XCTAssertTrue(config.presets.blockCmdQ)
        XCTAssertTrue(config.presets.blockCmdH)
        XCTAssertTrue(config.presets.blockCmdW)
        XCTAssertTrue(config.presets.blockCmdM)
        XCTAssertFalse(config.presets.blockCmdTab)
        XCTAssertTrue(config.customRules.isEmpty)
        XCTAssertTrue(config.heuristics.matchAppStoreGameCategory)
        XCTAssertTrue(config.heuristics.matchKnownGamePaths)
        XCTAssertTrue(config.heuristics.matchMinecraftJava)
        XCTAssertTrue(config.heuristics.matchKnownGameBundleIDs)
        XCTAssertTrue(config.allowlist.isEmpty)
        XCTAssertTrue(config.denylist.isEmpty)
        XCTAssertEqual(
            [AppState.paused, .idle, .gamingActive, .typingInGame].map(\.rawValue),
            ["paused", "idle", "gamingActive", "typingInGame"]
        )
    }

    func testConfigStoreRoundTripAndCorruptFallback() throws {
        let tempDir = try makeTempDirectory()
        let configURL = tempDir.appendingPathComponent("nested/config.json")
        let store = ConfigStore(fileURL: configURL)

        XCTAssertEqual(store.load(), .default)

        let customRule = CustomShortcutRule(
            id: UUID(),
            name: "⌥Space",
            keyCode: 49,
            modifiers: [.option],
            mode: .passThroughKey,
            enabled: true
        )
        let allowRule = GameMatchRule(
            id: UUID(),
            displayName: "Minecraft",
            matcher: .executableAndTokens(
                executablePath: "/usr/bin/java",
                argumentKeywords: ["net.minecraft"],
                windowTitleKeywords: ["Minecraft"]
            )
        )
        let denyRule = GameMatchRule(
            id: UUID(),
            displayName: "Steam",
            matcher: .bundleIdentifier("com.valvesoftware.steam")
        )
        let customConfig = AppConfig(
            schemaVersion: 1,
            masterEnabled: false,
            launchAtLogin: true,
            showHUD: false,
            autoSwitchInputSource: false,
            englishInputSourceID: "com.apple.keylayout.ABC",
            preferredTypingInputSourceID: "com.apple.inputmethod.SCIM.ITABC",
            safeToggleKey: .keyCombo(keyCode: 100, modifiers: [.option, .shift]),
            presets: PresetRules(blockCmdQ: false, blockCmdTab: true),
            customRules: [customRule],
            heuristics: HeuristicSettings(matchMinecraftJava: false),
            allowlist: [allowRule],
            denylist: [denyRule]
        )

        try store.save(customConfig)
        XCTAssertEqual(store.load(), customConfig)

        try Data("{bad".utf8).write(to: configURL, options: .atomic)
        XCTAssertEqual(store.load(), .default)
    }

    func testRecoverySnapshotStoreAtomicLifecycle() throws {
        let tempDir = try makeTempDirectory()
        let snapshotURL = tempDir.appendingPathComponent("nested/recovery-snapshot.json")
        let store = RecoverySnapshotStore(fileURL: snapshotURL)

        XCTAssertNil(store.load())

        let snapshot = RecoverySnapshot(
            schemaVersion: 1,
            disabledHotKeyIDs: [60, 61],
            savedTISRomanSwitchState: 1,
            savedInputSourceID: "com.apple.inputmethod.SCIM.ITABC",
            updatedAt: Date(timeIntervalSince1970: 1_798_512_000.25)
        )
        try store.saveAtomically(snapshot)
        XCTAssertEqual(store.load(), snapshot)

        try Data("{corrupt".utf8).write(to: snapshotURL, options: .atomic)
        XCTAssertNil(store.load())

        try store.deleteIfExists()
        XCTAssertNil(store.load())
        XCTAssertNoThrow(try store.deleteIfExists())
    }

    func testModifierFlagsCGEventConversion() {
        let rawFlags = UInt64(0x100000 | 0x40000)
        let parsed = ModifierFlags(cgEventFlags: rawFlags)
        XCTAssertEqual(parsed, [.command, .control])
        XCTAssertEqual(parsed.cgEventFlags, rawFlags)
        XCTAssertEqual(parsed.displaySymbols, "⌃⌘")

        let all = ModifierFlags([.control, .option, .shift, .command])
        XCTAssertEqual(all.cgEventFlags, 0x40000 | 0x80000 | 0x20000 | 0x100000)
        XCTAssertEqual(all.displaySymbols, "⌃⌥⇧⌘")
        XCTAssertEqual(ModifierFlags(cgEventFlags: 0), [])
        XCTAssertEqual(ModifierFlags().displaySymbols, "")
    }

    func testDiagnosticLogBufferCapsAt200Entries() {
        var buffer = DiagnosticLogBuffer(capacity: 200)
        for i in 0..<250 {
            buffer.append(category: "test", message: "m\(i)")
        }
        let entries = buffer.entries()
        XCTAssertEqual(entries.count, 200)
        XCTAssertEqual(entries.first?.message, "m50")
        XCTAssertEqual(entries.last?.message, "m249")
        XCTAssertEqual(entries.first?.category, "test")

        buffer.clear()
        XCTAssertTrue(buffer.entries().isEmpty)
    }

    func testDefaultStoreURLsPointToApplicationSupportGameKeyGuard() {
        XCTAssertTrue(ConfigStore.defaultURL.path.hasSuffix("/Library/Application Support/GameKeyGuard/config.json"))
        XCTAssertTrue(RecoverySnapshotStore.defaultURL.path.hasSuffix("/Library/Application Support/GameKeyGuard/recovery-snapshot.json"))
    }
}
