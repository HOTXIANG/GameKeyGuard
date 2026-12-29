import Foundation

public enum InputEventKind: Sendable, Equatable {
    case keyDown(keyCode: UInt16, modifiers: ModifierFlags, isRepeat: Bool)
    case keyUp(keyCode: UInt16, modifiers: ModifierFlags)
    case flagsChanged(keyCode: UInt16, rawFlags: UInt64, modifiers: ModifierFlags)
    case mouseButtonDown
    case mouseButtonUp
    case mouseDragged
}

public struct SafeToggleDetector: Sendable {
    private static let allDeviceModifierMask: UInt64 =
        KeyConstants.deviceLeftControl
        | KeyConstants.deviceRightControl
        | KeyConstants.deviceLeftShift
        | KeyConstants.deviceRightShift
        | KeyConstants.deviceLeftCommand
        | KeyConstants.deviceRightCommand
        | KeyConstants.deviceLeftOption
        | KeyConstants.deviceRightOption

    private var pendingKeyCode: UInt16?
    private var pendingDownMs: Int64?

    public init() {}

    public mutating func reset() {
        pendingKeyCode = nil
        pendingDownMs = nil
    }

    public mutating func process(
        _ event: InputEventKind,
        nowMs: Int64,
        toggleKey: SafeToggleKey
    ) -> Bool {
        switch toggleKey {
        case .keyCombo(let targetKeyCode, let targetModifiers):
            reset()
            guard case .keyDown(let keyCode, let modifiers, let isRepeat) = event else {
                return false
            }
            return !isRepeat && keyCode == targetKeyCode && modifiers == targetModifiers

        case .modifierTap(let targetKeyCode, let maxDurationMs):
            if let existing = pendingKeyCode, existing != targetKeyCode {
                reset()
            }
            return processModifierTap(
                event,
                nowMs: nowMs,
                targetKeyCode: targetKeyCode,
                maxDurationMs: maxDurationMs
            )
        }
    }

    public static func modifierMask(forModifierKeyCode keyCode: UInt16) -> ModifierFlags? {
        switch keyCode {
        case 54, 55:
            return .command
        case 61, 58:
            return .option
        case 60, 56:
            return .shift
        case 62, 59:
            return .control
        default:
            return nil
        }
    }

    static func deviceFlagMask(forModifierKeyCode keyCode: UInt16) -> UInt64? {
        switch keyCode {
        case 54:
            return KeyConstants.deviceRightCommand
        case 55:
            return KeyConstants.deviceLeftCommand
        case 61:
            return KeyConstants.deviceRightOption
        case 58:
            return KeyConstants.deviceLeftOption
        case 60:
            return KeyConstants.deviceRightShift
        case 56:
            return KeyConstants.deviceLeftShift
        case 62:
            return KeyConstants.deviceRightControl
        case 59:
            return KeyConstants.deviceLeftControl
        default:
            return nil
        }
    }

    private static func familyDeviceMask(for mask: ModifierFlags) -> UInt64 {
        switch mask {
        case .command:
            return KeyConstants.deviceLeftCommand | KeyConstants.deviceRightCommand
        case .option:
            return KeyConstants.deviceLeftOption | KeyConstants.deviceRightOption
        case .shift:
            return KeyConstants.deviceLeftShift | KeyConstants.deviceRightShift
        case .control:
            return KeyConstants.deviceLeftControl | KeyConstants.deviceRightControl
        default:
            return 0
        }
    }

    private static func isModifierKeyDown(
        keyCode: UInt16,
        rawFlags: UInt64,
        modifiers: ModifierFlags
    ) -> Bool? {
        guard let mask = modifierMask(forModifierKeyCode: keyCode),
              let deviceBit = deviceFlagMask(forModifierKeyCode: keyCode) else {
            return nil
        }
        let familyBits = familyDeviceMask(for: mask)
        if (rawFlags & familyBits) != 0 {
            return (rawFlags & deviceBit) != 0
        }
        return modifiers.contains(mask)
    }

    private mutating func processModifierTap(
        _ event: InputEventKind,
        nowMs: Int64,
        targetKeyCode: UInt16,
        maxDurationMs: Int
    ) -> Bool {
        guard let targetMask = Self.modifierMask(forModifierKeyCode: targetKeyCode),
              let targetDeviceBit = Self.deviceFlagMask(forModifierKeyCode: targetKeyCode) else {
            reset()
            return false
        }

        switch event {
        case .flagsChanged(let keyCode, let rawFlags, let modifiers):
            if keyCode == targetKeyCode {
                let isDown = Self.isModifierKeyDown(
                    keyCode: keyCode,
                    rawFlags: rawFlags,
                    modifiers: modifiers
                ) ?? false

                if isDown {
                    let otherDeviceBits = rawFlags & (Self.allDeviceModifierMask & ~targetDeviceBit)
                    let otherModifiers = modifiers.subtracting(targetMask)
                    if otherDeviceBits != 0 || !otherModifiers.isEmpty {
                        reset()
                    } else if pendingDownMs == nil {
                        pendingKeyCode = targetKeyCode
                        pendingDownMs = nowMs
                    }
                    return false
                } else {
                    guard let downMs = pendingDownMs, pendingKeyCode == targetKeyCode else {
                        return false
                    }
                    reset()
                    guard maxDurationMs >= 0, nowMs >= downMs else {
                        return false
                    }
                    return (nowMs - downMs) <= Int64(maxDurationMs)
                }
            } else {
                if pendingDownMs != nil {
                    let otherIsDown = Self.isModifierKeyDown(
                        keyCode: keyCode,
                        rawFlags: rawFlags,
                        modifiers: modifiers
                    ) ?? true
                    if otherIsDown {
                        reset()
                    }
                }
                return false
            }

        case .keyDown, .mouseButtonDown:
            reset()
            return false

        case .keyUp, .mouseButtonUp, .mouseDragged:
            return false
        }
    }
}
