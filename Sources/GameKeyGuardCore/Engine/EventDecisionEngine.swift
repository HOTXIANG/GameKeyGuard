import Foundation

public enum KeyConstants {
    public static let maskControl: UInt64 = 0x40000
    public static let deviceLeftControl: UInt64 = 0x0001
    public static let deviceRightControl: UInt64 = 0x2000

    static let maskShift: UInt64 = 0x20000
    static let deviceLeftShift: UInt64 = 0x0002
    static let deviceRightShift: UInt64 = 0x0004

    static let maskOption: UInt64 = 0x80000
    static let deviceLeftOption: UInt64 = 0x0020
    static let deviceRightOption: UInt64 = 0x0040

    static let maskCommand: UInt64 = 0x100000
    static let deviceLeftCommand: UInt64 = 0x0008
    static let deviceRightCommand: UInt64 = 0x0010

    public static let kVK_CapsLock: UInt16 = 57
    public static let kVK_Space: UInt16 = 49
    public static let kVK_Tab: UInt16 = 48
    public static let kVK_Q: UInt16 = 12
    public static let kVK_H: UInt16 = 4
    public static let kVK_W: UInt16 = 13
    public static let kVK_M: UInt16 = 46
    public static let kVK_RightCommand: UInt16 = 54
}

public struct EventDecisionSnapshot: Sendable, Equatable {
    public var appState: AppState
    public var presets: PresetRules
    public var customRules: [CustomShortcutRule]
    public var safeToggleKey: SafeToggleKey
    public var isSymbolicHotKeysDegraded: Bool

    public init(
        appState: AppState,
        presets: PresetRules,
        customRules: [CustomShortcutRule],
        safeToggleKey: SafeToggleKey,
        isSymbolicHotKeysDegraded: Bool
    ) {
        self.appState = appState
        self.presets = presets
        self.customRules = customRules
        self.safeToggleKey = safeToggleKey
        self.isSymbolicHotKeysDegraded = isSymbolicHotKeysDegraded
    }
}

public struct RawInputEvent: Sendable, Equatable {
    public var kind: InputEventKind
    public var rawFlags: UInt64
    public var timestampMs: Int64

    public init(kind: InputEventKind, rawFlags: UInt64, timestampMs: Int64) {
        self.kind = kind
        self.rawFlags = rawFlags
        self.timestampMs = timestampMs
    }
}

public enum EventAction: Sendable, Equatable {
    case passThrough
    case modifyFlags(UInt64)
    case swallow
    case triggerToggleMode(passThroughEvent: Bool)
}

public struct EventDecisionEngine: Sendable {
    private static let allControlMask: UInt64 =
        KeyConstants.maskControl
        | KeyConstants.deviceLeftControl
        | KeyConstants.deviceRightControl

    private var toggleDetector = SafeToggleDetector()
    private var swallowedKeyCodes: [UInt16: String] = [:]

    public init() {}

    public mutating func resetTransientState() {
        toggleDetector.reset()
        swallowedKeyCodes.removeAll()
    }

    public mutating func decide(
        _ event: RawInputEvent,
        snapshot: EventDecisionSnapshot
    ) -> (action: EventAction, matchedRuleName: String?) {
        switch snapshot.appState {
        case .idle, .paused:
            if !swallowedKeyCodes.isEmpty {
                swallowedKeyCodes.removeAll()
            }
            toggleDetector.reset()
            return (.passThrough, nil)

        case .typingInGame:
            if !swallowedKeyCodes.isEmpty {
                swallowedKeyCodes.removeAll()
            }
            if toggleDetector.process(
                event.kind,
                nowMs: event.timestampMs,
                toggleKey: snapshot.safeToggleKey
            ) {
                return toggleDecision(for: snapshot.safeToggleKey)
            }
            return (.passThrough, nil)

        case .gamingActive:
            if toggleDetector.process(
                event.kind,
                nowMs: event.timestampMs,
                toggleKey: snapshot.safeToggleKey
            ) {
                return toggleDecision(for: snapshot.safeToggleKey)
            }
            return decideGamingEvent(event, snapshot: snapshot)
        }
    }

    private mutating func toggleDecision(
        for toggleKey: SafeToggleKey
    ) -> (action: EventAction, matchedRuleName: String?) {
        resetTransientState()
        switch toggleKey {
        case .modifierTap:
            return (.triggerToggleMode(passThroughEvent: true), "SafeToggleKey")
        case .keyCombo:
            return (.triggerToggleMode(passThroughEvent: false), "SafeToggleKey")
        }
    }

    private mutating func decideGamingEvent(
        _ event: RawInputEvent,
        snapshot: EventDecisionSnapshot
    ) -> (action: EventAction, matchedRuleName: String?) {
        switch event.kind {
        case .mouseButtonDown, .mouseButtonUp, .mouseDragged:
            guard snapshot.presets.fixCtrlLeftClick,
                  (event.rawFlags & Self.allControlMask) != 0 else {
                return (.passThrough, nil)
            }
            return (.modifyFlags(event.rawFlags & ~Self.allControlMask), "Ctrl+LeftClick")

        case .flagsChanged:
            return (.passThrough, nil)

        case .keyUp(let keyCode, _):
            if keyCode == KeyConstants.kVK_CapsLock {
                return (.passThrough, nil)
            }
            if let ruleName = swallowedKeyCodes.removeValue(forKey: keyCode) {
                return (.swallow, ruleName)
            }
            return (.passThrough, nil)

        case .keyDown(let keyCode, let modifiers, let isRepeat):
            if keyCode == KeyConstants.kVK_CapsLock {
                return (.passThrough, nil)
            }

            if isRepeat, let ruleName = swallowedKeyCodes[keyCode] {
                return (.swallow, ruleName)
            }

            if let presetRuleName = matchedWindowSwallowPreset(
                keyCode: keyCode,
                modifiers: modifiers,
                presets: snapshot.presets
            ) {
                swallowedKeyCodes[keyCode] = presetRuleName
                return (.swallow, presetRuleName)
            }

            if let swallowRule = snapshot.customRules.first(where: {
                $0.enabled && $0.mode == .swallow && $0.keyCode == keyCode && $0.modifiers == modifiers
            }) {
                swallowedKeyCodes[keyCode] = swallowRule.name
                return (.swallow, swallowRule.name)
            }

            if let passThroughRule = snapshot.customRules.first(where: {
                $0.enabled && $0.mode == .passThroughKey && $0.keyCode == keyCode && $0.modifiers == modifiers
            }) {
                let stripped = event.rawFlags & ~Self.cgFlagsWithDeviceBits(for: passThroughRule.modifiers)
                if stripped != event.rawFlags {
                    return (.modifyFlags(stripped), passThroughRule.name)
                }
                return (.passThrough, passThroughRule.name)
            }

            if snapshot.isSymbolicHotKeysDegraded,
               snapshot.presets.protectInputSourceSwitch,
               keyCode == KeyConstants.kVK_Space {
                if modifiers == [.control] {
                    let stripped = event.rawFlags & ~Self.allControlMask
                    if stripped != event.rawFlags {
                        return (.modifyFlags(stripped), "Degraded:Ctrl+Space")
                    }
                } else if modifiers == [.control, .option] {
                    let mask = Self.cgFlagsWithDeviceBits(for: [.control, .option])
                    let stripped = event.rawFlags & ~mask
                    if stripped != event.rawFlags {
                        return (.modifyFlags(stripped), "Degraded:Ctrl+Opt+Space")
                    }
                }
            }

            return (.passThrough, nil)
        }
    }

    private func matchedWindowSwallowPreset(
        keyCode: UInt16,
        modifiers: ModifierFlags,
        presets: PresetRules
    ) -> String? {
        guard modifiers == [.command] else {
            return nil
        }
        switch keyCode {
        case KeyConstants.kVK_Q where presets.blockCmdQ:
            return "Cmd+Q"
        case KeyConstants.kVK_H where presets.blockCmdH:
            return "Cmd+H"
        case KeyConstants.kVK_W where presets.blockCmdW:
            return "Cmd+W"
        case KeyConstants.kVK_M where presets.blockCmdM:
            return "Cmd+M"
        case KeyConstants.kVK_Tab where presets.blockCmdTab:
            return "Cmd+Tab"
        default:
            return nil
        }
    }

    private static func cgFlagsWithDeviceBits(for modifiers: ModifierFlags) -> UInt64 {
        var mask: UInt64 = 0
        if modifiers.contains(.control) {
            mask |= allControlMask
        }
        if modifiers.contains(.option) {
            mask |= KeyConstants.maskOption | KeyConstants.deviceLeftOption | KeyConstants.deviceRightOption
        }
        if modifiers.contains(.shift) {
            mask |= KeyConstants.maskShift | KeyConstants.deviceLeftShift | KeyConstants.deviceRightShift
        }
        if modifiers.contains(.command) {
            mask |= KeyConstants.maskCommand | KeyConstants.deviceLeftCommand | KeyConstants.deviceRightCommand
        }
        return mask
    }
}
