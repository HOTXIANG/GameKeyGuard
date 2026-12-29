import Foundation

public enum AppState: String, Codable, Sendable, Equatable {
    case paused
    case idle
    case gamingActive
    case typingInGame
}

public struct ModifierFlags: OptionSet, Codable, Sendable, Hashable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let command = ModifierFlags(rawValue: 1 << 0)
    public static let control = ModifierFlags(rawValue: 1 << 1)
    public static let option = ModifierFlags(rawValue: 1 << 2)
    public static let shift = ModifierFlags(rawValue: 1 << 3)

    private static let cgMaskShift: UInt64 = 0x20000
    private static let cgMaskControl: UInt64 = 0x40000
    private static let cgMaskOption: UInt64 = 0x80000
    private static let cgMaskCommand: UInt64 = 0x100000

    public init(cgEventFlags: UInt64) {
        var flags: ModifierFlags = []
        if (cgEventFlags & Self.cgMaskCommand) != 0 {
            flags.insert(.command)
        }
        if (cgEventFlags & Self.cgMaskControl) != 0 {
            flags.insert(.control)
        }
        if (cgEventFlags & Self.cgMaskOption) != 0 {
            flags.insert(.option)
        }
        if (cgEventFlags & Self.cgMaskShift) != 0 {
            flags.insert(.shift)
        }
        self = flags
    }

    public var cgEventFlags: UInt64 {
        var result: UInt64 = 0
        if contains(.command) {
            result |= Self.cgMaskCommand
        }
        if contains(.control) {
            result |= Self.cgMaskControl
        }
        if contains(.option) {
            result |= Self.cgMaskOption
        }
        if contains(.shift) {
            result |= Self.cgMaskShift
        }
        return result
    }

    public var displaySymbols: String {
        var symbols = ""
        if contains(.control) {
            symbols.append("⌃")
        }
        if contains(.option) {
            symbols.append("⌥")
        }
        if contains(.shift) {
            symbols.append("⇧")
        }
        if contains(.command) {
            symbols.append("⌘")
        }
        return symbols
    }
}

public enum SafeToggleKey: Codable, Sendable, Equatable {
    case modifierTap(keyCode: UInt16, maxDurationMs: Int = 400)
    case keyCombo(keyCode: UInt16, modifiers: ModifierFlags)

    public static let defaultRightCommand: SafeToggleKey = .modifierTap(keyCode: 54, maxDurationMs: 400)
}

public enum CustomRuleMode: String, Codable, Sendable, Equatable {
    case swallow
    case passThroughKey
}

public struct CustomShortcutRule: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var keyCode: UInt16
    public var modifiers: ModifierFlags
    public var mode: CustomRuleMode
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        keyCode: UInt16,
        modifiers: ModifierFlags,
        mode: CustomRuleMode,
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.mode = mode
        self.enabled = enabled
    }
}

public struct PresetRules: Codable, Sendable, Equatable {
    public var fixCtrlLeftClick: Bool
    public var protectInputSourceSwitch: Bool
    public var protectMissionControlAndSpaces: Bool
    public var protectSpotlight: Bool
    public var blockCmdQ: Bool
    public var blockCmdH: Bool
    public var blockCmdW: Bool
    public var blockCmdM: Bool
    public var blockCmdTab: Bool

    public init(
        fixCtrlLeftClick: Bool = true,
        protectInputSourceSwitch: Bool = true,
        protectMissionControlAndSpaces: Bool = true,
        protectSpotlight: Bool = true,
        blockCmdQ: Bool = true,
        blockCmdH: Bool = true,
        blockCmdW: Bool = true,
        blockCmdM: Bool = true,
        blockCmdTab: Bool = false
    ) {
        self.fixCtrlLeftClick = fixCtrlLeftClick
        self.protectInputSourceSwitch = protectInputSourceSwitch
        self.protectMissionControlAndSpaces = protectMissionControlAndSpaces
        self.protectSpotlight = protectSpotlight
        self.blockCmdQ = blockCmdQ
        self.blockCmdH = blockCmdH
        self.blockCmdW = blockCmdW
        self.blockCmdM = blockCmdM
        self.blockCmdTab = blockCmdTab
    }
}

public struct HeuristicSettings: Codable, Sendable, Equatable {
    public var matchAppStoreGameCategory: Bool
    public var matchKnownGamePaths: Bool
    public var matchMinecraftJava: Bool
    public var matchKnownGameBundleIDs: Bool

    public init(
        matchAppStoreGameCategory: Bool = true,
        matchKnownGamePaths: Bool = true,
        matchMinecraftJava: Bool = true,
        matchKnownGameBundleIDs: Bool = true
    ) {
        self.matchAppStoreGameCategory = matchAppStoreGameCategory
        self.matchKnownGamePaths = matchKnownGamePaths
        self.matchMinecraftJava = matchMinecraftJava
        self.matchKnownGameBundleIDs = matchKnownGameBundleIDs
    }
}

public enum GameMatcher: Codable, Sendable, Equatable {
    case bundleIdentifier(String)
    case executablePath(String)
    case executableAndTokens(
        executablePath: String,
        argumentKeywords: [String],
        windowTitleKeywords: [String]
    )
}

public struct GameMatchRule: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var displayName: String
    public var matcher: GameMatcher

    public init(
        id: UUID = UUID(),
        displayName: String,
        matcher: GameMatcher
    ) {
        self.id = id
        self.displayName = displayName
        self.matcher = matcher
    }
}

public struct AppConfig: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var masterEnabled: Bool
    public var launchAtLogin: Bool
    public var showHUD: Bool
    public var autoSwitchInputSource: Bool
    public var englishInputSourceID: String?
    public var preferredTypingInputSourceID: String?
    public var safeToggleKey: SafeToggleKey
    public var presets: PresetRules
    public var customRules: [CustomShortcutRule]
    public var heuristics: HeuristicSettings
    public var allowlist: [GameMatchRule]
    public var denylist: [GameMatchRule]

    public static let `default` = AppConfig()

    public init(
        schemaVersion: Int = 1,
        masterEnabled: Bool = true,
        launchAtLogin: Bool = false,
        showHUD: Bool = true,
        autoSwitchInputSource: Bool = true,
        englishInputSourceID: String? = nil,
        preferredTypingInputSourceID: String? = nil,
        safeToggleKey: SafeToggleKey = .defaultRightCommand,
        presets: PresetRules = PresetRules(),
        customRules: [CustomShortcutRule] = [],
        heuristics: HeuristicSettings = HeuristicSettings(),
        allowlist: [GameMatchRule] = [],
        denylist: [GameMatchRule] = []
    ) {
        self.schemaVersion = schemaVersion
        self.masterEnabled = masterEnabled
        self.launchAtLogin = launchAtLogin
        self.showHUD = showHUD
        self.autoSwitchInputSource = autoSwitchInputSource
        self.englishInputSourceID = englishInputSourceID
        self.preferredTypingInputSourceID = preferredTypingInputSourceID
        self.safeToggleKey = safeToggleKey
        self.presets = presets
        self.customRules = customRules
        self.heuristics = heuristics
        self.allowlist = allowlist
        self.denylist = denylist
    }
}
